import Foundation

@MainActor
final class RecordingCoordinator {
    typealias SystemAudioFactory = (SystemAudioCaptureScope) -> any AudioCaptureSource
    typealias MicrophoneFactory = (String?) -> any AudioCaptureSource
    typealias AvailableCapacityProvider = (URL) -> Int64?

    var onStatusChange: ((RecordingCaptureStatus) -> Void)?
    var onSourceConnectionChange: ((AudioSourceKind, AudioSourceConnectionState) -> Void)?
    var onMicrophoneGateChange: ((MeetingMicrophoneGate) -> Void)?
    var onSafetyInterruption: ((RecordingCaptureError) -> Void)?

    private let microphoneFactory: MicrophoneFactory
    private let systemAudioFactory: SystemAudioFactory
    private let fileManager: FileManager
    private let minimumFreeDiskSpace: Int64
    private let storageRoot: URL?
    private let mixer: any AudioTrackMixing
    private let availableCapacityProvider: AvailableCapacityProvider
    private let storageSafetyCheckInterval: Duration

    private var microphone: (any AudioCaptureSource)?
    private var systemAudio: (any AudioCaptureSource)?
    private var session: RecordingSession?
    private var sessionDirectory: URL?
    private var systemAudioScope: SystemAudioCaptureScope?
    private var meetBinding: (session: UUID, pid: Int32, context: Int?)?
    private var acceptsMeet: Bool = false
    var hasScopedZoomRecording: Bool {
        if case .meetingProcesses = systemAudioScope { return session != nil }
        return false
    }
    private var dictationHeld = false
    private var microphoneGate: MeetingMicrophoneGate?
    private var status = RecordingCaptureStatus.idle
    private var timeline = RecordingTimeline()
    private var healthTask: Task<Void, Never>?
    private var healthStart: TimeInterval = 0
    /// Later than `healthStart` when system audio joined a running recording.
    private var systemHealthStart: TimeInterval = 0
    private var isJoiningSystemAudio = false
    private var liveAudio: LiveAudioHandler?
    private var recordingStart: TimeInterval = 0
    private var storageSafetyTask: Task<Void, Never>?

    init(
        microphoneFactory: @escaping MicrophoneFactory = { MicrophoneCaptureSource(selectedDeviceID: $0) },
        systemAudioFactory: @escaping SystemAudioFactory = { SystemAudioCaptureSource(scope: $0) },
        fileManager: FileManager = .default,
        minimumFreeDiskSpace: Int64 = 500 * 1_024 * 1_024,
        storageRoot: URL? = nil,
        mixer: (any AudioTrackMixing)? = nil,
        availableCapacityProvider: AvailableCapacityProvider? = nil,
        storageSafetyCheckInterval: Duration = .seconds(30)
    ) {
        self.microphoneFactory = microphoneFactory
        self.systemAudioFactory = systemAudioFactory
        self.fileManager = fileManager
        self.minimumFreeDiskSpace = minimumFreeDiskSpace
        self.storageRoot = storageRoot
        self.mixer = mixer ?? AudioTrackMixer()
        self.availableCapacityProvider = availableCapacityProvider ?? { url in
            try? url.resourceValues(
                forKeys: [.volumeAvailableCapacityForImportantUsageKey]
            ).volumeAvailableCapacityForImportantUsage
        }
        self.storageSafetyCheckInterval = storageSafetyCheckInterval
    }

    /// `includesSystemAudio: false` records the microphone alone. The recording keeps the
    /// scope it was started for, and `joinSystemAudio()` adds the call's side later.
    func start(
        meeting: Meeting?,
        microphoneDeviceID: String? = nil,
        systemAudioScope: SystemAudioCaptureScope,
        detection: MeetingSessionDetectionSnapshot? = nil,
        includesSystemAudio: Bool = true
    ) async throws -> RecordingSession {
        guard session == nil else { throw RecordingCaptureError.alreadyRecording }

        let startedAt = Date()
        recordingStart = ProcessInfo.processInfo.systemUptime
        let microphoneGate = MeetingMicrophoneGate(recordingStartedAt: startedAt, dictationHeld: dictationHeld)
        var session = RecordingSession(
            meetingID: meeting?.id,
            sourceMeeting: meeting,
            startedAt: startedAt,
            microphoneGateEvents: microphoneGate.events
        )
        let directory = try makeSessionDirectory(sessionID: session.id)
        do {
            try verifyDiskSpace(at: directory)
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }

        let microphone = microphoneFactory(microphoneDeviceID)
        let systemAudio = includesSystemAudio ? systemAudioFactory(systemAudioScope) : nil
        bindUpdates(microphone, sessionID: session.id)
        if let systemAudio { bindUpdates(systemAudio, sessionID: session.id) }

        self.session = session
        sessionDirectory = directory
        self.microphone = microphone
        self.systemAudio = systemAudio
        self.systemAudioScope = systemAudioScope
        self.microphoneGate = microphoneGate
        acceptsMeet = systemAudioScope == .explicitManualGlobal && (
            (detection?.session.clientID == .googleMeetChrome &&
                detection?.client?.meetingWindowPresent == true) ||
            meeting?.meetingURL?.host?.lowercased() == "meet.google.com"
        )
        // Chrome with no Accessibility permission can still be a Meet call.
        status.expectsMeet = acceptsMeet || detection?.session.clientID == .googleMeetChrome
        // Apply an already-muted call before the first PCM buffer can reach the writer.
        if let detection { updateMicrophoneGate(from: detection, at: startedAt) }
        if self.microphoneGate == microphoneGate { publishMicrophoneGate(microphoneGate) }

        do {
            try await microphone.prepare(outputURL: directory.appending(path: "microphone.m4a"))
            try Task.checkCancellation()
            if let systemAudio {
                try await systemAudio.prepare(outputURL: directory.appending(path: "system-audio.m4a"))
                try Task.checkCancellation()
            }

            try await microphone.start()
            updateReady(.microphone, isReady: true)
            if let systemAudio {
                try await systemAudio.start()
                updateReady(.systemAudio, isReady: true)
            } else {
                timeline.set(.systemAudio, interrupted: true, at: 0)
                status.isMicrophoneOnly = true
                onStatusChange?(status)
            }

            session.microphoneGateEvents = self.microphoneGate?.events ?? []
            self.session = session
            try persist(session, to: directory.appending(path: "session.json"))
            startStorageSafetyMonitoring()
            monitorInputs()
            return session
        } catch {
            await cancel()
            throw error
        }
    }

    /// Adds the call's side to a recording that started with the microphone alone. The
    /// recording goes on untouched when this fails.
    func joinSystemAudio() async throws {
        guard let session, let scope = systemAudioScope, let directory = sessionDirectory,
              systemAudio == nil, healthTask != nil, !isJoiningSystemAudio else { return }
        isJoiningSystemAudio = true
        defer { isJoiningSystemAudio = false }
        let source = systemAudioFactory(scope)
        bindUpdates(source, sessionID: session.id)
        // A paused recording takes in nothing, not even while the tap starts.
        if status.isPaused { (source as? RecordingInputControl)?.setPaused(true) }
        do {
            try await source.prepare(outputURL: directory.appending(path: "system-audio.m4a"))
            try await source.start()
        } catch {
            await source.cancel()
            throw error
        }
        // The recording may have stopped while macOS was starting the tap.
        guard self.session?.id == session.id, healthTask != nil, systemAudio == nil else {
            await source.cancel()
            return
        }
        systemAudio = source
        (source as? RecordingInputControl)?.setPaused(status.isPaused)
        systemHealthStart = ProcessInfo.processInfo.systemUptime
        let offset = elapsed
        timeline.set(.systemAudio, interrupted: false, at: offset)
        status.isMicrophoneOnly = false
        status.systemAudioJoinedAt = offset
        updateReady(.systemAudio, isReady: true)
    }

    /// Records from another microphone from now on. The track keeps its one file.
    func switchMicrophone(to deviceID: String?) async -> Bool {
        guard session != nil, let source = microphone as? any MicrophoneSwitching else { return false }
        return await source.switchDevice(to: deviceID)
    }

    /// Hands a copy of both sources to a listener, now and for a source that joins later.
    func setLiveAudio(_ handler: LiveAudioHandler?) {
        liveAudio = handler
        for source in [microphone, systemAudio] { (source as? any LiveAudioProviding)?.setLiveAudio(handler) }
    }

    func stop() async throws -> RecordingCaptureResult {
        guard let session, let microphone, let directory = sessionDirectory else {
            throw RecordingCaptureError.sourceFailed(.microphone, "No recording in progress.")
        }
        let systemAudio = systemAudio
        stopStorageSafetyMonitoring()
        healthTask?.cancel()
        healthTask = nil
        let end = Date()
        let stopOffset = elapsed
        var intervals = timeline.finished(at: stopOffset)

        let tracks: [CapturedAudioTrack]
        do {
            async let microphoneTrack = Self.finishIfPresent(microphone)
            async let systemAudioTrack = Self.finishIfPresent(systemAudio)
            tracks = try await [microphoneTrack, systemAudioTrack].compactMap { $0 }
            guard !tracks.isEmpty else { throw RecordingCaptureError.sourceDidNotProduceAudio(.systemAudio) }
            if let only = tracks.first, tracks.count == 1 {
                let missing: RecordingInterval.Kind = only.source == .microphone ? .systemAudio : .microphone
                intervals.removeAll { $0.kind == missing }
                intervals.insert(.init(kind: missing, start: 0, end: stopOffset), at: 0)
            }
        } catch {
            reset()
            throw error
        }

        var completedSession = session
        completedSession.endedAt = end
        completedSession.intervals = intervals
        completedSession.microphoneGateEvents = microphoneGate?.events ?? []
        do {
            let destination = directory.appending(path: "recording.m4a")
            if let only = tracks.first, tracks.count == 1 {
                try fileManager.copyItem(at: only.fileURL, to: destination)
                completedSession.audioFileURL = destination
            } else {
                completedSession.audioFileURL = try await mixer.mix(tracks: tracks, outputURL: destination)
            }
        } catch {
            let recoveryResult = RecordingCaptureResult(session: completedSession, tracks: tracks)
            try? persist(recoveryResult, to: directory.appending(path: "capture.json"))
            reset()
            throw error
        }
        let result = RecordingCaptureResult(session: completedSession, tracks: tracks)
        defer { reset() }
        try persist(result, to: directory.appending(path: "capture.json"))
        return result
    }

    // An input that produced no frames must not discard its healthy sibling.
    // A failed write or invalid file still goes through the normal recovery path.
    private nonisolated static func finishIfPresent(_ source: (any AudioCaptureSource)?) async throws -> CapturedAudioTrack? {
        guard let source else { return nil }
        do { return try await source.stop() }
        catch RecordingCaptureError.sourceDidNotProduceAudio(let kind) where kind == source.kind { return nil }
    }

    var elapsed: TimeInterval { max(0, ProcessInfo.processInfo.systemUptime - recordingStart) }

    func togglePause() {
        guard let mic = microphone as? RecordingInputControl, session != nil, healthTask != nil else { return }
        let system = systemAudio as? RecordingInputControl
        guard systemAudio == nil || system != nil else { return }
        let pause = !status.isPaused
        mic.setPaused(pause)
        system?.setPaused(pause)
        status.isPaused = pause
        status.microphone.level = 0
        status.systemAudio.level = 0
        timeline.set(.pause, interrupted: pause, at: elapsed)
        onStatusChange?(status)
    }

    private func monitorInputs() {
        healthStart = ProcessInfo.processInfo.systemUptime
        systemHealthStart = healthStart
        checkInputs()
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.checkInputs()
            }
        }
    }

    private func checkInputs() {
        let now = ProcessInfo.processInfo.systemUptime
        for source in [microphone, systemAudio] {
            guard let source, let control = source as? RecordingInputControl else { continue }
            let isMic = source.kind == .microphone
            let last = control.frames.last
            let start = isMic ? healthStart : systemHealthStart
            let health = InputHealth.check(start: start, lastFrame: last, now: now)
            let old = isMic ? status.microphone.health : status.systemAudio.health
            guard health != old else { continue }
            if isMic { status.microphone.health = health } else { status.systemAudio.health = health }
            if health == .missing || health == .receiving {
                let offset = health == .missing ? (last ?? start) - recordingStart : (last ?? now) - recordingStart
                timeline.set(isMic ? .microphone : .systemAudio, interrupted: health == .missing, at: offset)
            }
            onStatusChange?(status)
        }
    }

    /// The running recording's folder and start, for screenshots; nil when not recording.
    var activeRecording: (directory: URL, startedAt: Date)? {
        guard let session, let sessionDirectory else { return nil }
        return (sessionDirectory, session.startedAt)
    }

    func cancel() async {
        stopStorageSafetyMonitoring()
        await microphone?.cancel()
        await systemAudio?.cancel()
        if let sessionDirectory {
            try? fileManager.removeItem(at: sessionDirectory)
        }
        reset()
    }

    func updateMicrophoneGate(
        from snapshot: MeetingSessionDetectionSnapshot,
        at timestamp: Date = Date()
    ) {
        guard var gate = microphoneGate else { return }
        if systemAudioScope == .explicitManualGlobal, snapshot.session.clientID == .googleMeetChrome,
           !status.expectsMeet {
            status.expectsMeet = true
            onStatusChange?(status)
        }
        var tracking: MeetingClientID?
        defer {
            if status.muteTrackingClient != tracking {
                status.muteTrackingClient = tracking
                onStatusChange?(status)
            }
        }
        // The system mix doesn't identify a call. Bind only to verified Meet controls
        // from the same browser and session. A different call must never reopen the mic.
        if systemAudioScope == .explicitManualGlobal {
            guard acceptsMeet, snapshot.session.state != .ended,
                  snapshot.session.clientID == .googleMeetChrome,
                  let client = snapshot.client, client.clientID == .googleMeetChrome,
                  client.availability == .available, client.meetingWindowPresent, client.callControlsPresent,
                  let process = snapshot.audioProcess, process.processID == client.processID,
                  process.processID == snapshot.session.processID else { return }
            // A title can establish that Meet is muted, but cannot establish
            // that a later unmute came from that same tab.
            if client.meetContext == nil, client.microphoneState != .closed { return }
            if let bound = meetBinding {
                guard bound.session == snapshot.session.id, bound.pid == process.processID,
                      bound.context == client.meetContext else { return }
            } else {
                meetBinding = (snapshot.session.id, process.processID, client.meetContext)
            }
        }

        if case .meetingProcesses(let objectIDs) = systemAudioScope,
           !objectIDs.contains(snapshot.audioProcess?.audioObjectID ?? 0) {
            if gate.meetingProcessChanged(at: timestamp) != nil {
                microphoneGate = gate
                publishMicrophoneGate(gate)
            }
            return
        }

        guard let client = snapshot.client,
              client.availability == .available else {
            if gate.adapterBecameUnavailable(at: timestamp) != nil {
                microphoneGate = gate
                publishMicrophoneGate(gate)
            }
            return
        }

        if client.callControlsPresent, client.meetingWindowPresent, client.microphoneState != .unknown {
            if client.clientID != .googleMeetChrome || client.meetContext != nil {
                tracking = client.clientID
            }
        }
        let confidence: DetectionConfidence = client.callControlsPresent
            ? .confirmed
            : .unknown
        if gate.observeClientState(
            client.microphoneState,
            confidence: confidence,
            at: timestamp
        ) != nil {
            microphoneGate = gate
            publishMicrophoneGate(gate)
        }
    }

    func setDictationHeld(_ held: Bool) {
        dictationHeld = held
        guard var gate = microphoneGate else { return }
        gate.setDictationHeld(held, at: Date())
        microphoneGate = gate
        publishMicrophoneGate(gate)
    }

    func setManualMicrophoneState(
        _ state: MeetingMicrophoneState,
        at timestamp: Date = Date()
    ) {
        guard var gate = microphoneGate else { return }
        gate.setManualState(state, at: timestamp)
        microphoneGate = gate
        publishMicrophoneGate(gate)
    }

    func failClosedForSystemInterruption(at timestamp: Date = Date()) {
        guard var gate = microphoneGate,
              gate.systemWasInterrupted(at: timestamp) != nil else { return }
        microphoneGate = gate
        publishMicrophoneGate(gate)
    }

    private func makeSessionDirectory(sessionID: UUID) throws -> URL {
        let applicationSupport = try storageRoot ?? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let temporaryRoot = applicationSupport
            .appending(path: AppStorageLayout.defaultFolderName, directoryHint: .isDirectory)
            .appending(path: "Temporary", directoryHint: .isDirectory)
        let directory = temporaryRoot.appending(path: sessionID.uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return directory
    }

    private func verifyDiskSpace(at url: URL) throws {
        if let capacity = availableCapacityProvider(url),
           capacity < minimumFreeDiskSpace {
            throw RecordingCaptureError.insufficientDiskSpace
        }
    }

    func currentStorageSafetyIssue() -> RecordingCaptureError? {
        guard let sessionDirectory else { return nil }
        do {
            try verifyDiskSpace(at: sessionDirectory)
            return nil
        } catch let error as RecordingCaptureError {
            return error == .insufficientDiskSpace ? .diskSpaceBecameLow : error
        } catch {
            return .diskSpaceBecameLow
        }
    }

    private func startStorageSafetyMonitoring() {
        stopStorageSafetyMonitoring()
        let interval = storageSafetyCheckInterval
        storageSafetyTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self,
                      let issue = self.currentStorageSafetyIssue() else { continue }
                self.onSafetyInterruption?(issue)
                return
            }
        }
    }

    private func stopStorageSafetyMonitoring() {
        storageSafetyTask?.cancel()
        storageSafetyTask = nil
    }

    private func bindUpdates(_ source: any AudioCaptureSource, sessionID: UUID) {
        let kind = source.kind
        if let liveAudio { (source as? any LiveAudioProviding)?.setLiveAudio(liveAudio) }
        source.onLevelChange = { [weak self] level in
            Task { @MainActor in
                guard self?.session?.id == sessionID else { return }
                self?.updateLevel(kind, level: level)
            }
        }
        source.onConnectionStateChange = { [weak self] connectionState in
            Task { @MainActor in
                guard self?.session?.id == sessionID else { return }
                self?.updateConnectionState(kind, connectionState: connectionState)
            }
        }
    }

    private func updateReady(_ source: AudioSourceKind, isReady: Bool) {
        switch source {
        case .microphone:
            if !status.microphone.connectionState.needsAttention {
                status.microphone.connectionState = isReady ? .ready : .preparing
            }
        case .systemAudio:
            if !status.systemAudio.connectionState.needsAttention {
                status.systemAudio.connectionState = isReady ? .ready : .preparing
            }
        }
        onStatusChange?(status)
    }

    private func updateConnectionState(
        _ source: AudioSourceKind,
        connectionState: AudioSourceConnectionState
    ) {
        let kind: RecordingInterval.Kind = source == .microphone ? .microphone : .systemAudio
        switch connectionState {
        case .disconnected, .pipelineReconnecting, .writerFailed, .pipelineStalled:
            let control = (source == .microphone ? microphone : systemAudio) as? RecordingInputControl
            let start = control?.frames.last.map { $0 - recordingStart } ?? elapsed
            timeline.set(kind, interrupted: true, at: start)
        case .pipelineRecovered, .recovered:
            timeline.set(kind, interrupted: false, at: elapsed)
        default: break
        }
        switch source {
        case .microphone: status.microphone.connectionState = connectionState
        case .systemAudio: status.systemAudio.connectionState = connectionState
        }
        onStatusChange?(status)
        onSourceConnectionChange?(source, connectionState)
    }

    private func updateLevel(_ source: AudioSourceKind, level: Float) {
        guard !status.isPaused else { return }
        switch source {
        case .microphone: status.microphone.level = level
        case .systemAudio: status.systemAudio.level = level
        }
        onStatusChange?(status)
    }

    private func persist<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    private func publishMicrophoneGate(_ gate: MeetingMicrophoneGate) {
        (microphone as? any MeetingMicrophoneGateUpdating)?.updateMicrophoneGate(gate)
        onMicrophoneGateChange?(gate)
    }

    private func reset() {
        healthTask?.cancel()
        healthTask = nil
        timeline = RecordingTimeline()
        stopStorageSafetyMonitoring()
        microphone = nil
        systemAudio = nil
        session = nil
        sessionDirectory = nil
        systemAudioScope = nil
        meetBinding = nil
        acceptsMeet = false
        microphoneGate = nil
        status = .idle
        onStatusChange?(status)
    }
}
