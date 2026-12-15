import SwiftUI

/// Settings › Calendar › Notifications.
struct MeetingNotificationSettingsView: View {
    @ObservedObject var service: MeetingNotificationService

    var body: some View {
        SettingsGroup("Notifications") {
            MeetingNotificationRow(accessState: service.accessState, status: service.status) {
                Task { await service.requestAccess() }
            }
        }
        .task { await service.refreshStatus() }
    }
}

/// The notification row: the state as a lamp or a shape, and the one way to change it.
struct MeetingNotificationRow: View {
    let accessState: MeetingNotificationService.AccessState
    /// Fallback status text when `accessState` is `.checking` or `.unavailable`.
    let status: String
    let onAllow: () -> Void

    init(
        accessState: MeetingNotificationService.AccessState,
        status: String = "",
        onAllow: @escaping () -> Void
    ) {
        self.accessState = accessState
        self.status = status
        self.onAllow = onAllow
    }

    var body: some View {
        SettingsRow(glyph: .bell, title: "Meeting notifications",
                    detail: (accessState == .checking || accessState == .unavailable) && !status.isEmpty ? Text(verbatim: status) : nil) {
            switch accessState {
            case .authorized:
                HudStatusWord(.ok, "On")
                openButton
            case .denied:
                HudStatusWord(.off(), "Off")
                openButton
            case .notDetermined:
                HudStatusWord(.dim, "Not asked")
                HudButton("Allow", size: .small, action: onAllow)
                    .accessibilityLabel("Allow notifications")
            case .checking, .unavailable:
                openButton
                HudButton("Allow", size: .small, action: onAllow)
                    .accessibilityLabel("Allow notifications")
            }
        }
    }

    private var openButton: some View {
        HudButton("Open", glyph: .link, size: .small) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
        .accessibilityLabel("Notification settings")
    }
}
