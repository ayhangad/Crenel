@preconcurrency import AVFoundation
import CoreMedia
import Foundation

final class MicrophoneCaptureSource: NSObject, AudioCaptureSource, MeetingMicrophoneGateUpdating, RecordingInputControl,
    MicrophoneSwitching, LiveAudioProviding {
    let frames = FramePulse()
    private var resumeAfter: TimeInterval = 0
    /// Guarded by `microphoneGateLock`.
    private var liveAudio: LiveAudioHandler?

    func setLiveAudio(_ handler: LiveAudioHandler?) {
        microphoneGateLock.withLock { liveAudio = handler }
    }

    func setPaused(_ paused: Bool) {
        microphoneGateLock.withLock {
            resumeAfter = paused ? .infinity : CMClockGetTime(CMClockGetHostTimeClock()).seconds
        }
    }
    let kind = AudioSourceKind.microphone
    var onLevelChange: (@Sendable (Float) -> Void)?
    var onConnectionStateChange: (@Sendable (AudioSourceConnectionState) -> Void)?

    private let captureQueue = DispatchQueue(label: "gad.Crenel.audio.microphone")
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    /// Read and written on `captureQueue` once the session is prepared.
    private var selectedDeviceID: String?
    private let notificationCenter: NotificationCenter
    private let microphoneGateLock = NSLock()
    private var microphoneGate: MeetingMicrophoneGate?
    private var writer: SampleBufferAudioWriter?
    private var outputURL: URL?
    private var currentInput: AVCaptureDeviceInput?
    private var activeDeviceID: String?
    private var isStopped = false
    private var observationTokens: [NSObjectProtocol] = []

    init(
        selectedDeviceID: String? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.selectedDeviceID = selectedDeviceID
        self.notificationCenter = notificationCenter
        super.init()
    }

    func prepare(outputURL: URL) async throws {
        let authorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let isAuthorized: Bool
        switch authorizationStatus {
        case .authorized:
            isAuthorized = true
        case .notDetermined:
            isAuthorized = await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            isAuthorized = false
        @unknown default:
            isAuthorized = false
        }

        guard isAuthorized else {
            throw RecordingCaptureError.microphonePermissionDenied
        }
        guard let device = resolvedDevice() else {
            throw RecordingCaptureError.noMicrophone
        }

        let input = try AVCaptureDeviceInput(device: device)
        try captureQueue.sync {
            isStopped = false
            session.beginConfiguration()
            defer { session.commitConfiguration() }

            guard session.canAddInput(input), session.canAddOutput(output) else {
                throw RecordingCaptureError.sourceFailed(.microphone, "Couldn’t create the audio session.")
            }

            session.addInput(input)
            session.addOutput(output)
            output.setSampleBufferDelegate(self, queue: captureQueue)
            currentInput = input
            activeDeviceID = device.uniqueID
            self.outputURL = outputURL
            writer = SampleBufferAudioWriter(outputURL: outputURL, source: kind)
            writer?.frames = frames
        }
        startObservingDeviceChanges()

        if let selectedDeviceID, selectedDeviceID != device.uniqueID {
            onConnectionStateChange?(.recovered(deviceName: device.localizedName))
        }
    }

    func start() async throws {
        await withCheckedContinuation { continuation in
            captureQueue.async { [session] in
                session.startRunning()
                continuation.resume()
            }
        }

        guard session.isRunning else {
            throw RecordingCaptureError.sourceFailed(.microphone, "Microphone stream didn’t start.")
        }
    }

    func stop() async throws -> CapturedAudioTrack {
        stopObservingDeviceChanges()
        let (writer, outputURL) = await stopSessionAndSnapshot()
        guard let writer, let outputURL else {
            throw RecordingCaptureError.sourceFailed(.microphone, "Recording isn’t ready.")
        }
        defer { reset() }
        let timeline = try await writer.finishWithTimeline()
        guard let firstSampleTime = timeline.firstSampleTime else {
            throw RecordingCaptureError.sourceDidNotProduceAudio(.microphone)
        }
        return CapturedAudioTrack(
            source: .microphone,
            fileURL: outputURL,
            firstSampleTime: firstSampleTime,
            lastSampleTime: timeline.lastSampleTime
        )
    }

    func cancel() async {
        stopObservingDeviceChanges()
        let (writer, _) = await stopSessionAndSnapshot()
        writer?.cancel()
        reset()
    }

    func updateMicrophoneGate(_ gate: MeetingMicrophoneGate) {
        microphoneGateLock.withLock {
            microphoneGate = gate
        }
    }

    private func stopSessionAndSnapshot() async -> (SampleBufferAudioWriter?, URL?) {
        await withCheckedContinuation { continuation in
            captureQueue.async { [self] in
                isStopped = true
                if session.isRunning {
                    session.stopRunning()
                }
                output.setSampleBufferDelegate(nil, queue: nil)
                continuation.resume(returning: (writer, outputURL))
            }
        }
    }

    private func reset() {
        captureQueue.sync {
            output.setSampleBufferDelegate(nil, queue: nil)
            currentInput = nil
            activeDeviceID = nil
            writer = nil
            outputURL = nil
        }
    }

    private func resolvedDevice(excluding excludedID: String? = nil) -> AVCaptureDevice? {
        let devices = availableDevices().filter { $0.uniqueID != excludedID }
        let descriptors = devices.map { device in
            MicrophoneDevice(
                id: device.uniqueID,
                name: device.localizedName,
                isSystemDefault: device.uniqueID == AVCaptureDevice.default(for: .audio)?.uniqueID
            )
        }
        guard let resolvedID = MicrophoneSelectionPolicy.resolvedDeviceID(
            selectedDeviceID: selectedDeviceID,
            devices: descriptors
        ) else { return nil }
        return devices.first { $0.uniqueID == resolvedID }
    }

    private func availableDevices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone],
            mediaType: .audio,
            position: .unspecified
        ).devices.filter(\.isConnected)
    }

    private func startObservingDeviceChanges() {
        guard observationTokens.isEmpty else { return }
        observationTokens = [
            notificationCenter.addObserver(
                forName: AVCaptureDevice.wasDisconnectedNotification,
                object: nil,
                queue: nil
            ) { [weak self] notification in
                guard let device = notification.object as? AVCaptureDevice,
                      device.hasMediaType(.audio) else { return }
                self?.handleDisconnectedDevice(id: device.uniqueID, name: device.localizedName)
            },
            notificationCenter.addObserver(
                forName: AVCaptureDevice.wasConnectedNotification,
                object: nil,
                queue: nil
            ) { [weak self] notification in
                guard let device = notification.object as? AVCaptureDevice,
                      device.hasMediaType(.audio) else { return }
                self?.handleConnectedDevice(id: device.uniqueID)
            }
        ]
    }

    private func stopObservingDeviceChanges() {
        observationTokens.forEach(notificationCenter.removeObserver)
        observationTokens.removeAll()
    }

    private func handleDisconnectedDevice(id: String, name: String) {
        captureQueue.async { [weak self] in
            guard let self, !self.isStopped, self.activeDeviceID == id else { return }
            if let replacement = self.resolvedDevice(excluding: id),
               self.replaceInput(with: replacement) {
                self.onConnectionStateChange?(.recovered(deviceName: replacement.localizedName))
            } else {
                self.removeCurrentInput()
                self.onConnectionStateChange?(.disconnected(deviceName: name))
            }
        }
    }

    func switchDevice(to deviceID: String?) async -> Bool {
        await withCheckedContinuation { continuation in
            captureQueue.async { [self] in
                let previous = selectedDeviceID
                selectedDeviceID = deviceID
                guard !isStopped, let device = resolvedDevice() else {
                    selectedDeviceID = previous
                    continuation.resume(returning: false)
                    return
                }
                let changed = device.uniqueID == activeDeviceID || replaceInput(with: device)
                if changed {
                    onConnectionStateChange?(.ready)
                } else {
                    selectedDeviceID = previous
                }
                continuation.resume(returning: changed)
            }
        }
    }

    private func handleConnectedDevice(id: String) {
        captureQueue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            let shouldReconnect = self.activeDeviceID == nil
                || (self.selectedDeviceID == id && self.activeDeviceID != id)
            guard shouldReconnect,
                  let replacement = self.resolvedDevice(),
                  self.replaceInput(with: replacement) else { return }
            self.onConnectionStateChange?(.recovered(deviceName: replacement.localizedName))
        }
    }

    private func replaceInput(with device: AVCaptureDevice) -> Bool {
        let previousInput = currentInput
        let replacement: AVCaptureDeviceInput
        do {
            replacement = try AVCaptureDeviceInput(device: device)
        } catch {
            return false
        }

        session.beginConfiguration()
        if let previousInput {
            session.removeInput(previousInput)
        }
        guard session.canAddInput(replacement) else {
            if let previousInput, session.canAddInput(previousInput) {
                session.addInput(previousInput)
            }
            session.commitConfiguration()
            return false
        }
        session.addInput(replacement)
        session.commitConfiguration()
        currentInput = replacement
        activeDeviceID = device.uniqueID
        return true
    }

    private func removeCurrentInput() {
        session.beginConfiguration()
        if let currentInput {
            session.removeInput(currentInput)
        }
        session.commitConfiguration()
        currentInput = nil
        activeDeviceID = nil
    }
}

extension MicrophoneCaptureSource: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let (gateState, liveAudio): (MeetingMicrophoneState, LiveAudioHandler?) = microphoneGateLock.withLock {
            guard resumeAfter == 0 || time > resumeAfter else { return (.closed, nil) }
            return (microphoneGate?.state ?? .closed, self.liveAudio)
        }
        writer?.append(sampleBuffer, microphoneGateState: gateState)
        // Muted, paused and dictated words never reach the live lines either.
        if gateState == .open, let liveAudio, let copy = Self.copy(sampleBuffer) {
            liveAudio(.microphone, copy)
        }
        onLevelChange?(gateState == .open ? AudioLevelMeter.normalizedLevel(from: sampleBuffer) : 0)
    }

    private static func copy(_ sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList
        )
        return status == noErr ? buffer : nil
    }
}
