import Foundation

protocol AudioCaptureSource: AnyObject {
    var kind: AudioSourceKind { get }
    var onLevelChange: (@Sendable (Float) -> Void)? { get set }
    var onConnectionStateChange: (@Sendable (AudioSourceConnectionState) -> Void)? { get set }

    func prepare(outputURL: URL) async throws
    func start() async throws
    func stop() async throws -> CapturedAudioTrack
    func cancel() async
}

protocol MeetingMicrophoneGateUpdating: AnyObject {
    func updateMicrophoneGate(_ gate: MeetingMicrophoneGate)
}

/// A zero-amplitude buffer is still a live input. Levels cannot establish liveness.
final class FramePulse: @unchecked Sendable {
    private let lock = NSLock()
    private var timestamp: TimeInterval?
    var last: TimeInterval? { lock.withLock { timestamp } }
    func mark() { lock.withLock { timestamp = ProcessInfo.processInfo.systemUptime } }
}

protocol RecordingInputControl: AnyObject {
    var frames: FramePulse { get }
    func setPaused(_ paused: Bool)
}

/// A microphone source that can change device without closing its file.
protocol MicrophoneSwitching: AnyObject {
    func switchDevice(to deviceID: String?) async -> Bool
}
