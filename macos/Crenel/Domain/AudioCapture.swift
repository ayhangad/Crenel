import Foundation

enum AudioSourceKind: String, Codable, CaseIterable, Sendable {
    case microphone
    case systemAudio
}

struct AudioSourceStatus: Equatable, Sendable {
    var health = InputHealth.idle
    var connectionState = AudioSourceConnectionState.preparing
    var level: Float = 0

    var isReady: Bool { connectionState.isReady }
}

enum AudioSourceConnectionState: Equatable, Sendable {
    case preparing
    case ready
    case recovered(deviceName: String)
    case disconnected(deviceName: String)
    case pipelineRecovered
    case pipelineReconnecting
    case writerFailed
    case pipelineStalled

    var isReady: Bool {
        switch self {
        case .ready, .recovered, .pipelineRecovered: true
        case .preparing, .disconnected, .pipelineReconnecting, .writerFailed, .pipelineStalled: false
        }
    }

    var message: String? {
        switch self {
        case .preparing, .ready:
            nil
        case .recovered(let deviceName):
            "Microphone changed. Recording continues with \(deviceName)."
        case .disconnected(let deviceName):
            "\(deviceName) disconnected. Reconnect the microphone or stop recording."
        case .pipelineRecovered:
            "Call audio is back."
        case .pipelineReconnecting:
            "Reconnecting call audio. There may be a gap in the recording."
        case .writerFailed:
            "Couldn’t save the call audio. Stopping to keep what’s recorded."
        case .pipelineStalled:
            "Call audio stopped. Stopping to keep what’s recorded."
        }
    }

    var needsAttention: Bool {
        switch self {
        case .recovered, .disconnected, .pipelineRecovered, .pipelineReconnecting, .writerFailed, .pipelineStalled: true
        case .preparing, .ready: false
        }
    }

    /// The user has to know or do something; a stream that reconnects by itself does not count.
    var needsUser: Bool {
        needsAttention && self != .pipelineReconnecting && self != .pipelineRecovered
    }
}

struct RecordingCaptureStatus: Equatable, Sendable {
    var isPaused = false
    var expectsMeet = false
    var muteTrackingClient: MeetingClientID?
    var microphone = AudioSourceStatus()
    var systemAudio = AudioSourceStatus()
    /// The recording runs without the call's side.
    var isMicrophoneOnly = false
    /// When the call's side joined, on the recording's clock; nil when it was there all along.
    var systemAudioJoinedAt: TimeInterval?

    var healthMessage: String? {
        guard !isPaused else { return "Paused. Nothing is being recorded." }
        if microphone.health == .missing && systemAudio.health == .missing { return "No sound from the microphone or the call." }
        if microphone.health == .missing { return "No sound from the microphone. Check which mic is selected." }
        if systemAudio.health == .missing { return "No sound from the call. Check the sound output." }
        if microphone.health == .checking || systemAudio.health == .checking { return "Checking the microphone and call audio…" }
        if microphone.health == .receiving && systemAudio.health == .receiving { return "Microphone and call audio are recording" }
        return nil
    }

    var muteWarning: String? {
        guard !isPaused, expectsMeet, muteTrackingClient == nil else { return nil }
        return "Muting in Meet won’t mute the recording. Use the mic button here."
    }

    var needsInputAttention: Bool {
        !isPaused && (microphone.health == .missing || systemAudio.health == .missing || muteWarning != nil)
    }

    var attentionMessage: String? {
        if microphone.health == .missing || systemAudio.health == .missing { return healthMessage }
        return muteWarning
    }

    static let idle = RecordingCaptureStatus()
}

struct CapturedAudioTrack: Codable, Equatable, Sendable {
    let source: AudioSourceKind
    let fileURL: URL
    let firstSampleTime: TimeInterval?
    let lastSampleTime: TimeInterval?

    init(
        source: AudioSourceKind,
        fileURL: URL,
        firstSampleTime: TimeInterval?,
        lastSampleTime: TimeInterval? = nil
    ) {
        self.source = source
        self.fileURL = fileURL
        self.firstSampleTime = firstSampleTime
        self.lastSampleTime = lastSampleTime
    }
}

struct RecordingCaptureResult: Codable, Equatable, Sendable {
    let session: RecordingSession
    let tracks: [CapturedAudioTrack]
}

enum RecordingCaptureError: LocalizedError, Equatable, Sendable {
    case alreadyRecording
    case microphonePermissionDenied
    case systemAudioPermissionDenied
    case noMicrophone
    case noDisplay
    case insufficientDiskSpace
    case diskSpaceBecameLow
    case meetingProcessUnavailable
    case sourceDidNotProduceAudio(AudioSourceKind)
    case sourceFailed(AudioSourceKind, String)

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            "A recording is already in progress."
        case .microphonePermissionDenied:
            "Microphone access is off. Turn it on in System Settings."
        case .systemAudioPermissionDenied:
            "System audio access is off. Turn on System Audio Recording in System Settings."
        case .noMicrophone:
            "No microphone available."
        case .noDisplay:
            "No display available to capture system audio."
        case .insufficientDiskSpace:
            "Not enough free disk space to record."
        case .diskSpaceBecameLow:
            "Disk space is critically low. Stopping to protect the recording."
        case .meetingProcessUnavailable:
            "Couldn’t safely verify the meeting audio process. Try again with the meeting app open."
        case .sourceDidNotProduceAudio(let source):
            "\(source.displayName) produced no audio."
        case .sourceFailed(let source, let message):
            "\(source.displayName) couldn’t start: \(message)"
        }
    }
}

extension AudioSourceKind {
    var displayName: String {
        switch self {
        case .microphone: "Microphone"
        case .systemAudio: "System audio"
        }
    }
}
