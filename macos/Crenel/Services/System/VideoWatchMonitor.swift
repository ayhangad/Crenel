import AppKit
import IOKit.pwr_mgt

/// An app keeping the display awake. Players and browsers hold one exactly while a video
/// plays on screen and let go when it is paused, so no permission is needed to know.
struct DisplayHold: Equatable, Sendable {
    var processID: pid_t
    var processName: String
    var name: String

    static func current() -> [DisplayHold] {
        // The totals cost a fraction of the full list, and are zero nearly always.
        var totals: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&totals) == kIOReturnSuccess,
              let totals = totals?.takeRetainedValue() as? [String: Int],
              totals[kIOPMAssertionTypePreventUserIdleDisplaySleep, default: 0] > 0 else { return [] }
        var list: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&list) == kIOReturnSuccess,
              let list = list?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let types = [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep]
        return list.flatMap { pid, holds in
            holds.compactMap { hold in
                guard let type = hold[kIOPMAssertionTypeKey] as? String, types.contains(type),
                      (hold[kIOPMAssertionLevelKey] as? Int ?? 0) > 0 else { return nil }
                return DisplayHold(processID: pid.int32Value, processName: hold["Process Name"] as? String ?? "",
                                   name: hold[kIOPMAssertionNameKey] as? String ?? "")
            }
        }
    }
}

enum VideoWatchPolicy {
    /// Calls keep the display awake too, and are not something being watched.
    private static let callApps: Set<String> = [
        "us.zoom.xos", "com.apple.FaceTime", "com.apple.mobilephone", "com.microsoft.teams", "com.microsoft.teams2"
    ]
    /// Screen sharing, calls, and pages or apps that merely keep the display on.
    private static let otherReasons = ["capturing", "blink wake lock", "idletimer", "conference", "webrtc"]

    /// A video counts while its app is in front: one playing behind other work does not.
    static func isWatching(_ holds: [DisplayHold], frontmost: pid_t?, bundleID: String?) -> Bool {
        guard let frontmost, !callApps.contains(bundleID ?? "") else { return false }
        return holds.contains { hold in
            let isFrontmost = hold.processID == frontmost
                // Safari's video may be held by WebKit's own process.
                || (bundleID?.hasPrefix("com.apple.Safari") == true && hold.processName.hasPrefix("com.apple.WebKit"))
            let name = hold.name.lowercased()
            return isFrontmost && name != "electron" && !otherReasons.contains { name.contains($0) }
        }
    }
}

/// Seeking, buffering and the gap before the next video must not make the notch flicker.
struct VideoWatchSmoothing {
    static let entersAfter: TimeInterval = 2
    static let leavesAfter: TimeInterval = 4
    private(set) var isWatching = false
    private var changingSince: Date?

    mutating func update(_ sample: Bool, now: Date) {
        guard sample != isWatching else { return changingSince = nil }
        let since = changingSince ?? now
        changingSince = since
        guard now.timeIntervalSince(since) >= (sample ? Self.entersAfter : Self.leavesAfter) else { return }
        isWatching = sample
        changingSince = nil
    }
}

/// Says when a video is being watched in the app in front. macOS sends no notification for
/// it, so it looks every two seconds, and only while the setting is on.
@MainActor
final class VideoWatchMonitor {
    var onChange: ((Bool) -> Void)?
    private var polling: Task<Void, Never>?

    func setEnabled(_ isEnabled: Bool) {
        guard isEnabled != (polling != nil) else { return }
        polling?.cancel()
        polling = nil
        guard isEnabled else {
            onChange?(false)
            return
        }
        polling = Task { [weak self] in
            var smoothing = VideoWatchSmoothing()
            while !Task.isCancelled {
                let app = NSWorkspace.shared.frontmostApplication
                let isOther = app?.processIdentifier != ProcessInfo.processInfo.processIdentifier
                let sample = isOther && VideoWatchPolicy.isWatching(DisplayHold.current(), frontmost: app?.processIdentifier,
                                                                    bundleID: app?.bundleIdentifier)
                let previous = smoothing.isWatching
                smoothing.update(sample, now: Date())
                if smoothing.isWatching != previous { self?.onChange?(smoothing.isWatching) }
                do { try await Task.sleep(for: .seconds(2), tolerance: .milliseconds(400)) } catch { return }
            }
        }
    }
}
