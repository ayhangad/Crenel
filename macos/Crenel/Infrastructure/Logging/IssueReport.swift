import Darwin
import Foundation

/// Only fixed event codes enter this short local history. Never include raw logs,
/// exception messages, paths, serial numbers, timestamps or meeting identifiers.
enum IssueReport {
    enum Event: String {
        case started, paused, resumed, startFailed, saveFailed, screenshotFailed
        case reconnecting, recovered, stalled, writerError
        case missingMic, missingSystem, permissionDenied, joinFailed, joinOpened
    }

    static let historyKey = "recordingDiagnostics.v1"
    private static let lock = NSLock()

    static func note(_ event: Event, defaults: UserDefaults = .standard) {
        append(event.rawValue, defaults: defaults)
    }

    static func stopped(_ reason: AppLogger.StopReason, defaults: UserDefaults = .standard) {
        append("stop/" + reason.rawValue, defaults: defaults)
    }

    private static func append(_ code: String, defaults: UserDefaults) {
        lock.withLock {
            let prior = defaults.stringArray(forKey: historyKey) ?? []
            defaults.set(Array(prior.suffix(11)) + [code], forKey: historyKey)
        }
    }

    static func text(permissions: AudioCapturePermissionSnapshot, accessibility: Bool,
                     status: RecordingCaptureStatus, defaults: UserDefaults = .standard) -> String {
        let codeList = (defaults.stringArray(forKey: historyKey) ?? []).suffix(12).filter { code in
            Event(rawValue: code) != nil ||
                (code.hasPrefix("stop/") && AppLogger.StopReason(rawValue: String(code.dropFirst(5))) != nil)
        }
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return """
        Crenel \(version) (\(build))
        macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        CPU \(chip)
        Mic permission \(permissions.microphone.rawValue)
        System audio permission \(permissions.systemAudio.rawValue)
        Accessibility \(accessibility ? "allowed" : "off")
        Mic frames \(status.microphone.health.rawValue)
        System frames \(status.systemAudio.health.rawValue)
        Mute tracking \(status.muteTrackingClient?.rawValue ?? "inactive")
        Recent events
        \(codeList.isEmpty ? "None" : codeList.joined(separator: " → "))
        """
    }

    private static var chip: String {
        var value = [CChar](repeating: 0, count: 256)
        var size = value.count
        guard sysctlbyname("machdep.cpu.brand_string", &value, &size, nil, 0) == 0,
              size > 0, size <= value.count, value[size - 1] == 0 else { return "unknown" }
        return String(cString: value)
    }
}
