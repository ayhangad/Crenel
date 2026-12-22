@preconcurrency import AVFoundation
import CoreAudio
import Foundation

struct AudioPipelineHeartbeat: Equatable, Sendable {
    let unchangedPollLimit: Int

    private(set) var lastFrameCount: UInt64?
    private(set) var unchangedPollCount = 0
    private(set) var isStalled = false

    init(unchangedPollLimit: Int = 30) {
        self.unchangedPollLimit = max(1, unchangedPollLimit)
    }

    mutating func observe(
        capturedFrameCount: UInt64,
        hasWriteError: Bool = false
    ) -> AudioSourceConnectionState? {
        if hasWriteError {
            guard !isStalled else { return nil }
            isStalled = true
            return .pipelineStalled
        }

        guard let lastFrameCount else {
            self.lastFrameCount = capturedFrameCount
            return nil
        }

        guard capturedFrameCount == lastFrameCount else {
            self.lastFrameCount = capturedFrameCount
            unchangedPollCount = 0
            guard isStalled else { return nil }
            isStalled = false
            return .pipelineRecovered
        }

        unchangedPollCount += 1
        guard unchangedPollCount >= unchangedPollLimit, !isStalled else { return nil }
        isStalled = true
        return .pipelineStalled
    }
}

protocol SystemTap: AnyObject {
    var currentLevel: Float { get }
    var capturedFrameCount: UInt64 { get }
    var firstSampleTime: TimeInterval { get }
    var lastSampleTime: TimeInterval { get }
    var hasWriteError: Bool { get }
    func prepare(outputURL: URL) throws
    func prepare(outputURL: URL, includedProcessObjectIDs: [NSNumber]) throws
    func start() throws
    func stop() throws
    func setCapturePaused(_ paused: Bool)
    func cancel()
    var sampleRate: Double { get }
    func setMonitoring(_ monitoring: Bool)
    func readMonitor(into samples: UnsafeMutablePointer<Float>, maximum: UInt) -> UInt
}

/// A tap without a monitor records just the same; the call's side has no live lines.
extension SystemTap {
    var sampleRate: Double { 0 }
    func setMonitoring(_ monitoring: Bool) {}
    func readMonitor(into samples: UnsafeMutablePointer<Float>, maximum: UInt) -> UInt { 0 }
}

extension CoreAudioTapRecorder: SystemTap {}

struct OutputRoute: Equatable {
    let device: AudioDeviceID
    let sampleRate: Double

    static func current() -> Self? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device: AudioDeviceID = 0
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr, device != 0 else { return nil }
        var rate: Double = 0
        size = UInt32(MemoryLayout.size(ofValue: rate))
        address.mSelector = kAudioDevicePropertyNominalSampleRate
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr,
              rate > 0, rate.isFinite else { return nil }
        return Self(device: device, sampleRate: rate)
    }
}

final class SystemAudioCaptureSource: AudioCaptureSource, RecordingInputControl, LiveAudioProviding {
    let frames = FramePulse()
    private let pauseLock = NSLock()
    private var paused = false
    private weak var pauseTarget: (any SystemTap)?

    func setPaused(_ paused: Bool) {
        pauseLock.withLock {
            self.paused = paused
            pauseTarget?.setCapturePaused(paused)
        }
    }
    let kind = AudioSourceKind.systemAudio
    var onLevelChange: (@Sendable (Float) -> Void)?
    var onConnectionStateChange: (@Sendable (AudioSourceConnectionState) -> Void)?

    private let levelQueue = DispatchQueue(label: "gad.Crenel.audio.system.level")
    private var levelTimer: DispatchSourceTimer?
    private var recorder: (any SystemTap)?
    private var outputURL: URL?
    private var activeURL: URL?
    private var segments: [CapturedAudioTrack] = []
    private let scope: SystemAudioCaptureScope
    private let makeTap: () -> any SystemTap
    private let readRoute: () -> OutputRoute?
    private let pollInterval: DispatchTimeInterval
    private var route: OutputRoute?
    private var ticks = 0
    private var attempts = 0
    private var retryTicks = 0
    private var heartbeat = AudioPipelineHeartbeat()

    /// Touched on `levelQueue` only.
    private var liveAudio: LiveAudioHandler?

    func setLiveAudio(_ handler: LiveAudioHandler?) {
        levelQueue.async { [self] in
            liveAudio = handler
            recorder?.setMonitoring(handler != nil)
        }
    }

    init(scope: SystemAudioCaptureScope, makeTap: @escaping () -> any SystemTap = { CoreAudioTapRecorder() },
         readRoute: @escaping () -> OutputRoute? = OutputRoute.current,
         pollInterval: DispatchTimeInterval = .milliseconds(100)) {
        self.pollInterval = pollInterval
        self.scope = scope
        self.makeTap = makeTap
        self.readRoute = readRoute
    }

    func prepare(outputURL: URL) async throws {
        try levelQueue.sync {
            segments.removeAll()
            attempts = 0
            retryTicks = 0
            ticks = 0
            heartbeat = AudioPipelineHeartbeat()
            self.outputURL = outputURL
            try prepareTap(at: outputURL)
        }
    }

    private func prepareTap(at outputURL: URL) throws {
        let recorder = makeTap()
        do {
            switch scope {
            case .meetingProcesses:
                guard let objectIDs = scope.includedProcessObjectIDs, !objectIDs.isEmpty else {
                    throw RecordingCaptureError.meetingProcessUnavailable
                }
                try recorder.prepare(
                    outputURL: outputURL,
                    includedProcessObjectIDs: objectIDs.map(NSNumber.init(value:))
                )
            case .explicitManualGlobal:
                try recorder.prepare(outputURL: outputURL)
            }
        } catch let error as RecordingCaptureError {
            throw error
        } catch let error as NSError where error.domain == NSOSStatusErrorDomain
            && error.code == 1_718_449_215 { // kAudioFormatUnsupportedDataFormatError ('fmt?')
            throw RecordingCaptureError.sourceFailed(.systemAudio, "System audio output format isn’t supported.")
        } catch {
            throw RecordingCaptureError.systemAudioPermissionDenied
        }
        pauseLock.withLock {
            pauseTarget = recorder
            if paused { recorder.setCapturePaused(true) }
        }
        activeURL = outputURL
        self.recorder = recorder
        if liveAudio != nil { recorder.setMonitoring(true) }
    }

    func start() async throws {
        try levelQueue.sync {
            guard let recorder else {
                throw RecordingCaptureError.sourceFailed(.systemAudio, "System audio isn’t ready.")
            }
            do { try recorder.start() } catch { throw RecordingCaptureError.systemAudioPermissionDenied }
            route = readRoute()
            let timer = DispatchSource.makeTimerSource(queue: levelQueue)
            timer.schedule(deadline: .now(), repeating: pollInterval)
            timer.setEventHandler { [weak self] in self?.poll() }
            levelTimer = timer
            timer.resume()
        }
    }

    func stop() async throws -> CapturedAudioTrack {
        let (tracks, url) = try levelQueue.sync { () throws -> ([CapturedAudioTrack], URL) in
            stopLevelUpdates()
            guard let outputURL else { throw RecordingCaptureError.sourceDidNotProduceAudio(.systemAudio) }
            finishSegment()
            guard !segments.isEmpty else { throw RecordingCaptureError.sourceDidNotProduceAudio(.systemAudio) }
            return (segments, outputURL)
        }
        let track = try await AudioTrackMixer().joinSystemSegments(tracks, outputURL: url)
        for segment in tracks where segment.fileURL != url {
            try? FileManager.default.removeItem(at: segment.fileURL)
        }
        return track
    }

    func cancel() async {
        levelQueue.sync {
            stopLevelUpdates()
            recorder?.cancel()
            recorder = nil
            for segment in segments { try? FileManager.default.removeItem(at: segment.fileURL) }
            segments = []
        }
    }

    // All tap changes, including Stop during a reconnect, run on levelQueue.
    private func poll() {
        guard levelTimer != nil else { return }
        if retryTicks > 0 {
            retryTicks -= 1
            if retryTicks == 0 { reconnect() }
            return
        }
        guard let recorder else { return }
        onLevelChange?(recorder.currentLevel)
        forwardLiveAudio(from: recorder)
        if recorder.hasWriteError {
            stopLevelUpdates()
            onConnectionStateChange?(.writerFailed)
            return
        }
        ticks += 1
        if ticks.isMultiple(of: 10), let current = readRoute() {
            let changed = route != nil && route != current
            route = current
            if changed { reconnect(); return }
        }
        let frames = recorder.capturedFrameCount
        if frames > 0, frames != heartbeat.lastFrameCount { self.frames.mark() }
        if attempts > 0, frames > 0 {
            attempts = 0
            onConnectionStateChange?(.pipelineRecovered)
        }
        if heartbeat.observe(capturedFrameCount: frames) == .pipelineStalled { reconnect() }
    }

    private func forwardLiveAudio(from recorder: any SystemTap) {
        guard let liveAudio, recorder.sampleRate > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: recorder.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(recorder.sampleRate)),
              let samples = buffer.floatChannelData?[0] else { return }
        let count = recorder.readMonitor(into: samples, maximum: UInt(buffer.frameCapacity))
        guard count > 0 else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        liveAudio(.systemAudio, buffer)
    }

    private func reconnect() {
        guard let outputURL else { return }
        guard attempts < 2 else {
            stopLevelUpdates()
            onConnectionStateChange?(.pipelineStalled)
            return
        }
        if attempts == 0 { onConnectionStateChange?(.pipelineReconnecting) }
        attempts += 1
        finishSegment()
        heartbeat = AudioPipelineHeartbeat()
        let url = segments.isEmpty ? outputURL : outputURL.deletingLastPathComponent()
            .appending(path: "system-part-\(segments.count).m4a")
        do {
            try prepareTap(at: url)
            try recorder?.start()
            route = readRoute()
        } catch {
            recorder?.cancel()
            recorder = nil
            retryTicks = 10
        }
    }

    private func finishSegment() {
        guard let recorder, let activeURL else { return }
        // A disconnected device may reject AudioDeviceStop. The native recorder
        // still closes its file; the mixer validates it before replacing anything.
        try? recorder.stop()
        self.recorder = nil
        // A write error is reported while recording, but the segment is kept: one dropped
        // buffer must not throw away the whole call. The mixer validates the file before use.
        guard recorder.capturedFrameCount > 0 else {
            try? FileManager.default.removeItem(at: activeURL)
            return
        }
        segments.append(CapturedAudioTrack(source: .systemAudio, fileURL: activeURL,
            firstSampleTime: recorder.firstSampleTime >= 0 ? recorder.firstSampleTime : nil,
            lastSampleTime: recorder.lastSampleTime >= 0 ? recorder.lastSampleTime : nil))
    }

    private func stopLevelUpdates() {
        levelTimer?.cancel()
        levelTimer = nil
    }
}
