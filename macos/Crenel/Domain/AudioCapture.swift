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
            "System audio stream restored."
        case .pipelineReconnecting:
            "Reconnecting system audio. There may be a gap in the recording."
        case .writerFailed:
            "Couldn’t write system audio. Stopping to protect the recording."
        case .pipelineStalled:
            "System audio stream dropped. Stopping to protect the recording."
        }
    }

    var needsAttention: Bool {
        switch self {
        case .recovered, .disconnected, .pipelineRecovered, .pipelineReconnecting, .writerFailed, .pipelineStalled: true
        case .preparing, .ready: false
        }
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
        guard !isPaused else { return isMicrophoneOnly ? "The mic is silent. The timeline keeps running." : "Both tracks are silent. The timeline keeps running." }
        if microphone.health == .missing && systemAudio.health == .missing { return "No audio arriving on either track." }
        if microphone.health == .missing { return "No mic data. Check the input device." }
        if systemAudio.health == .missing { return "No system audio data. Check the output device." }
        if microphone.health == .checking || systemAudio.health == .checking { return "Checking both audio streams…" }
        if microphone.health == .receiving && systemAudio.health == .receiving { return "Both audio streams connected" }
        return nil
    }

    var muteWarning: String? {
        guard !isPaused, expectsMeet, muteTrackingClient == nil else { return nil }
        return "Can’t read Meet mute. Use Crenel’s mic button for privacy."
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
