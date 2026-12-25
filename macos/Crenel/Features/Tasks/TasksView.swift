import SwiftUI

struct TasksView: View {
    @Environment(\.hudVisibility) private var visibility
    var initiallyShowsHistory = false
    var initialInput = ""
    var initiallyEditingTaskID: UUID?

    var body: some View {
        TimelineView(HudPausableSchedule.everyMinute(paused: visibility?.isHidden == true)) { context in
            DriveTaskList(mode: .compact, now: context.date, initialInput: initialInput,
                          history: initiallyShowsHistory, editingID: initiallyEditingTaskID)
                .padding(.horizontal, 10)
        }
    }
}

/// Both surfaces use the same grouping and commands. Yesterday's completions remain
/// available in history, separate from items the user explicitly archived.
struct DriveTaskList: View {
    enum Mode { case today, desktop, compact }
    let mode: Mode
    let now: Date
    var initialInput = ""
    var viewTasks: () -> Void = {}
    /// The archive is its own page here; Back leaves it.
    var onLeaveHistory: (() -> Void)?
    @State var history = false
    @State var editingID: UUID?
    @State private var clearing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions

    var body: some View {
        let presentation = appState.taskPresentation(now: now)
        let today = presentation.sections.filter { $0.kind != .upcoming && $0.kind != .someday }.flatMap(\.tasks)
        let later = presentation.sections.filter { $0.kind == .upcoming || $0.kind == .someday }.flatMap(\.tasks)
        let finished = presentation.history.flatMap(\.tasks)
        VStack(alignment: .leading, spacing: mode == .compact ? 12 : 23) {
            if let editingID, let task = appState.tasks.first(where: { $0.id == editingID }) {
                TaskEditCard(task: task, now: now) { self.editingID = nil }
            } else if history {
                HStack(spacing: 8) {
                    HudIconButton(.chevronLeft, help: "Back to tasks") { onLeaveHistory.map { $0() } ?? (history = false) }
                        .hudShortcut(.cancelAction).padding(.leading, -8)
                    Text("Done and archived").hud(mode == .desktop ? .page : .hero)
                    Spacer()
                    if !finished.isEmpty {
                        HudButton("Clear history", kind: .ghost) { clearing = true }
                    }
                }
                if clearing, mode == .compact {
                    HudConfirm(question: String(localized: "Delete all archived and completed tasks?"),
                               detail: String(localized: "They are deleted from your task store for good."),
                               action: "Delete all") { clearing = false } onConfirm: {
                        clearing = false
                        actions.tasks.clearHistory()
                    }.transition(.hudFade)
                }
                let archived = finished.filter(\.isArchived)
                let prior = finished.filter { !$0.isArchived }
                if finished.isEmpty {
                    Text("Nothing here yet.").hud(.meta).frame(maxWidth: .infinity).padding(.vertical, mode == .compact ? 20 : 0)
                }
                if !prior.isEmpty { group("Done", prior) }
                if !archived.isEmpty { group("Archived", archived) }
            } else if mode == .today {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Tasks").font(.system(size: 17, weight: .semibold))
                        Spacer()
                        HudButton("View tasks", trailingGlyph: .chevronRight, kind: .ghost, action: viewTasks)
                            .padding(.trailing, -12)
                    }
                    if today.isEmpty { Text("All done for today.").hud(.meta) }
                    rows(today)
                }
            } else {
                if mode == .desktop { DesktopToolbar(title: "Tasks") { archive } }
                TaskQuickAddField(knownTitles: appState.tasks.map(\.title), initialText: initialInput, onSubmit: actions.tasks.add)
                if mode == .compact {
                    HStack {
                        Text("Tasks").hud(.label, Hud.Ink.ink2)
                        Spacer()
                        archive
                    }
                    rows(today + later)
                } else {
                    if !today.isEmpty { group("Today", today) }
                    if !later.isEmpty { group("Later", later) }
                }
                if today.isEmpty && later.isEmpty {
                    Text("No tasks yet.").hud(.meta)
                        .frame(maxWidth: mode == .compact ? .infinity : nil).padding(.vertical, mode == .compact ? 14 : 0)
                }
                if mode == .compact { storage }
            }
        }
        .hudMove(clearing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Delete all archived and previously completed tasks?", isPresented: Binding(get: { clearing && mode != .compact }, set: { clearing = $0 })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete all", role: .destructive, action: actions.tasks.clearHistory)
        } message: { Text("This permanently deletes these tasks from your task store.") }
    }

    /// Where tasks live, when that isn't Reminders.
    @ViewBuilder private var storage: some View {
        switch appState.taskStorageStatus {
        case .reminders:
            EmptyView()
        default:
            HStack(spacing: 10) {
                Text("Stored on this Mac").hud(.meta)
                if case .localNotConnected = appState.taskStorageStatus {
                    HudButton("Connect Reminders", kind: .ghost, size: .small, action: actions.permissions.connectReminders)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var archive: some View {
        HudButton("Done and archived", glyph: .archive, kind: .ghost) {
            if mode == .compact { appState.notchRoute = .archive } else { history = true }
        }
        .padding(.trailing, -12)
    }

    private func group(_ title: LocalizedStringKey, _ items: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 17, weight: .semibold)).padding(.bottom, 6)
            rows(items)
        }
    }

    private func rows(_ items: [TaskItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { task in
                TaskRowView(task: task, now: now, compact: mode == .compact)
                    .driveRule(task.id != items.last?.id)
                    .transition(.hudFade)
            }
        }
        // Rows move to their new place; a new one fades in at its own.
        .animation(reduceMotion ? nil : Hud.Motion.move, value: items.map(\.id))
    }
}
