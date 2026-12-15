import OSLog
import Foundation

struct PrivacySafeDiagnostic: Equatable, Sendable {
    let errorType: String

    init(error: Error) {
        errorType = String(reflecting: type(of: error))
    }
}

enum AppLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "Crenel"
    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
    private static let flow = Logger(subsystem: subsystem, category: "meeting-flow")
    private static let lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
    private static let audio = Logger(subsystem: subsystem, category: "audio")
    private static let persistence = Logger(subsystem: subsystem, category: "persistence")
    private static let meetingSession = Logger(subsystem: subsystem, category: "meeting-session")
    private static let dictation = Logger(subsystem: subsystem, category: "dictation")

    /// Which dictation failure the user saw; never the dictated text.
    static func dictationFailed(_ failure: DictationFailure) {
        dictation.error("Dictation failed: \(String(describing: failure), privacy: .public)")
    }

    static func speechAssetsFailed(localeIdentifier: String, step: String, error: Error) {
        let nsError = error as NSError
        dictation.error("Speech model \(step, privacy: .public) failed for \(localeIdentifier, privacy: .public): \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
    }

    static func speechEngineUnavailable(localeIdentifier: String, details: String) {
        dictation.error("No speech engine for \(localeIdentifier, privacy: .public): \(details, privacy: .public)")
    }

    static func speechAssetsReady(localeIdentifier: String) {
        dictation.notice("Speech model ready for \(localeIdentifier, privacy: .public)")
    }

    static func transitioned(from: MeetingFlowState.Phase, to: MeetingFlowState.Phase) {
        flow.debug("Flow transition: \(from.rawValue, privacy: .public) -> \(to.rawValue, privacy: .public)")
    }

    static func rejected(eventName: String, phase: MeetingFlowState.Phase) {
        flow.notice("Rejected flow event \(eventName, privacy: .public) in \(phase.rawValue, privacy: .public)")
    }

    static func meetingSessionUpdated(_ snapshot: MeetingSessionDetectionSnapshot) {
        let diagnostic = meetingSessionDiagnostic(snapshot)
        meetingSession.notice("\(diagnostic.logLine, privacy: .public) processReadFailed=\(snapshot.processReadFailed)")
    }

    static func meetingSessionDiagnostic(
        _ snapshot: MeetingSessionDetectionSnapshot
    ) -> MeetingSessionDiagnostic {
        let session = snapshot.session
        let confidence: String
        switch session.confidence {
        case .unknown:
            confidence = "unknown"
        case .probable:
            confidence = "probable"
        case .confirmed:
            confidence = "confirmed"
        }
        return MeetingSessionDiagnostic(
            sessionID: session.id,
            state: session.state.rawValue,
            confidence: confidence,
            client: session.clientID?.rawValue ?? "none",
            microphone: snapshot.microphoneState.rawValue,
            evidenceKinds: session.evidence.map { $0.kind.rawValue }
        )
    }

    static func terminationRequiresConfirmation(phase: MeetingFlowState.Phase) {
        lifecycle.notice("Termination requested during \(phase.rawValue, privacy: .public)")
    }

    static func permissionOperationFailed(operation: String) {
        lifecycle.error("Permission operation [\(operation, privacy: .public)] failed")
    }

    static func audioCaptureFailed(source: String, error: Error) {
        let diagnostic = PrivacySafeDiagnostic(error: error)
        audio.error(
            "Audio capture failure [\(source, privacy: .public)] type=\(diagnostic.errorType, privacy: .public)"
        )
    }

    static func systemCaptureChanged(_ state: AudioSourceConnectionState) {
        let event: String
        switch state {
        case .pipelineReconnecting: event = "reconnecting"
        case .pipelineRecovered: event = "recovered"
        case .pipelineStalled: event = "stalled"
        case .writerFailed: event = "writerError"
        default: return
        }
        if !isRunningTests, let code = IssueReport.Event(rawValue: event) { IssueReport.note(code) }
        audio.notice("system-capture state=\(event, privacy: .public)")
    }

    enum StopReason: String {
        case user, confirmedByUser, zoomExit, systemSleep, sessionInactive, lowDisk
        case audioStalled, writerError, discard, quit
    }

    static func recordingStopped(_ reason: StopReason, startedAt: Date,
                                 detection: MeetingSessionDetectionSnapshot?) {
        let seconds = max(0, Int(Date().timeIntervalSince(startedAt)))
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let client = detection?.session.clientID?.rawValue ?? "none"
        let active = detection?.audioProcess?.hasActiveIO == true
        let readable = detection?.client?.callControlsPresent == true
        let readFailed = detection?.processReadFailed == true
        if !isRunningTests { IssueReport.stopped(reason) }
        audio.notice("recording-stop reason=\(reason.rawValue, privacy: .public) elapsed=\(seconds) version=\(version, privacy: .public) client=\(client, privacy: .public) io=\(active) controlsReadable=\(readable) processReadFailed=\(readFailed)")
    }

    static func recordingOperationFailed(operation: String, error: Error) {
        if !isRunningTests {
            switch operation {
            case "start": IssueReport.note(.startFailed)
            case "stop-and-save": IssueReport.note(.saveFailed)
            case "screenshot": IssueReport.note(.screenshotFailed)
            default: break
            }
        }
        let diagnostic = PrivacySafeDiagnostic(error: error)
        audio.error(
            "Recording operation [\(operation, privacy: .public)] failed type=\(diagnostic.errorType, privacy: .public)"
        )
    }

    static func updateFailed(_ error: Error) {
        let diagnostic = PrivacySafeDiagnostic(error: error)
        persistence.error("Update failure type=\(diagnostic.errorType, privacy: .public)")
    }

    static func persistenceFailed(operation: String, error: Error) {
        let diagnostic = PrivacySafeDiagnostic(error: error)
        persistence.error(
            "Persistence failure [\(operation, privacy: .public)] type=\(diagnostic.errorType, privacy: .public)"
        )
    }

    static func persistenceFailed(operation: String, failureCount: Int) {
        persistence.error(
            "Persistence failure [\(operation, privacy: .public)] count=\(failureCount, privacy: .public)"
        )
    }
}
