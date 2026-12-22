import SwiftUI

struct DesktopTasksPage: View {
    let actions: DesktopActions
    let openSettings: (SettingsCategory) -> Void
    @EnvironmentObject private var appState: AppState

    var body: some View {
        DesktopClock { now in
            DrivePage {
                DriveTaskList(mode: .desktop, now: now)
                HStack {
                    let synced = appState.taskStorageStatus.isReminders
                    HudButton(synced ? "Synced with Reminders" : "On this Mac", glyph: synced ? .check : .archive, kind: .ghost) {
                        openSettings(.tasks)
                    }
                    .padding(.leading, -12)
                    if synced {
                        HudIconButton(.link, help: "Open in Reminders", action: actions.openReminders)
                    }
                }
            }
        }
    }
}
