import SwiftUI

struct TaskRowView: View {
    let task: TaskItem
    let now: Date
    var compact = false
    var showSource = true
    @Environment(\.crenelActions) private var actions
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing = false
    @State private var deleting = false
    @State private var picking = false
    @State private var reason = ""
    @FocusState private var reasonFocused: Bool
    /// In the notch everything opens inside it: editing is a page, the status a line under
    /// the row. The desktop window has sheets and popovers.
    @Environment(\.hudRelief) private var inNotch

    var body: some View {
        VStack(spacing: 0) {
            row
            if inNotch, picking { statusLine.transition(.hudFade) }
        }
        .modifier(DriveSlab())
        .contextMenu {
            Button("Edit task", systemImage: "pencil") { edit() }
            if task.isArchived {
                Button("Restore", systemImage: "arrow.uturn.left") { actions.tasks.restore(task) }
            } else {
                Button("Archive", systemImage: "archivebox") { actions.tasks.archive(task) }
                if !task.isCompleted {
                    Button("Move to Today") { actions.tasks.reschedule(task, Calendar.current.startOfDay(for: now), false) }
                    Button("Postpone to tomorrow") { actions.tasks.postponeToTomorrow(task) }
                }
            }
            Divider()
            Button("Delete task", systemImage: "trash", role: .destructive) {
                if inNotch { edit(asksToDelete: true) } else { deleting = true }
            }
        }
        .alert("Delete “\(task.title)” permanently?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { actions.tasks.delete(task) }
        }
        .sheet(isPresented: $editing) {
            TaskEditCard(task: task, now: now, sourceMeetingTitle: appState.storedMeetings.first { $0.id == task.sourceMeetingID }?.title) {
                editing = false
            }
        }
    }

    private func edit(asksToDelete: Bool = false) {
        guard inNotch else { editing = true; return }
        appState.notchRoute = .task(task.id, fromArchive: appState.notchRoute == .archive, asksToDelete: asksToDelete)
    }

    private var row: some View {
        HStack(spacing: Hud.Layout.rowPad) {
            if task.isArchived {
                mark
            } else {
                Button {
                    reason = task.blockedReason ?? ""
                    withAnimation(reduceMotion || !inNotch ? nil : Hud.Motion.move) { picking.toggle() }
                } label: { mark }
                    .buttonStyle(TaskMarkStyle(isOpen: picking))
                    .accessibilityLabel("Change status, \(task.status.title)")
                    .popover(isPresented: Binding(get: { picking && !inNotch }, set: { picking = $0 })) { statusMenu }
            }
            Button { edit() } label: {
                HStack(spacing: 8) {
                    Text(task.title).strikethrough(task.isCompleted).lineLimit(1)
                        .foregroundStyle(task.isCompleted ? Hud.Ink.ink3 : Hud.Ink.ink1)
                    if let reason = task.blockedReason { Text(reason).hud(.meta).lineLimit(1) }
                    Spacer(minLength: 0)
                }.frame(height: compact ? 42 : 46).contentShape(Rectangle())
            }.buttonStyle(.plain).help(task.title)
            if let source = task.sourceMeetingID, showSource {
                HudIconButton(.transcript, small: true, help: "Open source meeting") { actions.tasks.openSourceMeeting(source) }
            }
            if task.recurrence != nil { HudIcon(.repeats, size: 14) }
            if task.priority != .none { Text(task.priority.shortText).foregroundStyle(task.priority == .high ? Hud.Ink.signal : Hud.Ink.ink2) }
            if let due = task.dueDate {
                Text(TaskRowFormat.due(for: task, now: now)?.text ?? "Today").monospacedDigit()
                    .foregroundStyle(due < now && !task.isCompleted && (task.dueHasTime || !Calendar.current.isDate(due, inSameDayAs: now)) ? Hud.Ink.live : Hud.Ink.ink3)
            }
        }
        .font(.system(size: compact ? 13 : 14)).foregroundStyle(Hud.Ink.ink2)
    }

    /// The four states side by side under the row; Blocked also asks what it waits on.
    private var statusLine: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(TaskStatus.allCases) { state in
                    Button {
                        if state != task.status { actions.tasks.setStatus(task, state) }
                        if state == .blocked { reasonFocused = true } else { close() }
                    } label: {
                        HStack(spacing: 6) {
                            HudStateMark(state: state, size: 14)
                            Text(state.title)
                        }
                    }
                    .buttonStyle(HudPillStyle(isOn: state == task.status))
                    .accessibilityAddTraits(state == task.status ? .isSelected : [])
                }
            }
            .padding(.leading, -10)
            if task.status == .blocked {
                HStack(spacing: 8) {
                    TextField("Waiting on…", text: $reason).textFieldStyle(.plain).hud(.label)
                        .focused($reasonFocused).onAppear { reasonFocused = true }.onSubmit(saveReason)
                        .hudField(isFocused: reasonFocused)
                    HudButton("Save", action: saveReason)
                }
            }
        }
        .hudMove(task.status)
        .padding(.leading, 16 + Hud.Layout.rowPad).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func close() {
        withAnimation(reduceMotion || !inNotch ? nil : Hud.Motion.move) { picking = false }
    }

    private var mark: some View {
        HudStateMark(state: task.status, size: 16)
            .keyframeAnimator(initialValue: 1.0, trigger: task.status) { mark, scale in
                mark.scaleEffect(scale)
            } keyframes: { _ in
                if reduceMotion { LinearKeyframe(1, duration: 0.01) } else {
                    MoveKeyframe(0.86)
                    SpringKeyframe(1, duration: 0.36, spring: Hud.Motion.spring)
                }
            }
            .frame(width: 28, height: 28)
            .padding(.horizontal, -6)
            .accessibilityLabel(task.status.title)
    }

    private var statusMenu: some View {
        VStack(spacing: 2) {
            ForEach(TaskStatus.allCases) { state in
                Button {
                    if state != task.status { actions.tasks.setStatus(task, state) }
                    if state == .blocked { reasonFocused = true } else { picking = false }
                } label: {
                    HStack {
                        HudStateMark(state: state)
                        Text(state.title)
                        Spacer()
                        if state == task.status { HudIcon(.check) }
                    }.padding(.horizontal, 10).frame(height: 34)
                }.buttonStyle(DriveRowStyle(selected: state == task.status, contained: true))
            }
            if task.status == .blocked {
                TextField("Waiting on…", text: $reason).textFieldStyle(.plain).hudField()
                    .focused($reasonFocused).onAppear { reasonFocused = true }
                    .onSubmit { saveReason() }
                HudButton("Save", kind: .primary, action: saveReason)
            }
        }.padding(8).frame(width: 210)
    }

    private func saveReason() {
        var updated = task
        updated.setBlockedReason(reason)
        actions.tasks.save(updated)
        close()
    }
}

/// The mark lights a round target around itself; the row's own slab lies under it.
private struct TaskMarkStyle: ButtonStyle {
    var isOpen = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isOpen: isOpen) }

    private struct Face: View {
        let configuration: Configuration
        let isOpen: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background {
                    Circle().fill(isOpen || hovering || configuration.isPressed ? Hud.Ink.selected : .clear).frame(width: 28, height: 28)
                }
                .contentShape(Circle().inset(by: -6))
                .onHover { hovering = $0 }
                .hudTouch(hovering: hovering, pressed: configuration.isPressed, gives: true)
        }
    }
}

enum TaskRowFormat {
    /// Time on the task in progress: minutes under 100, then hours and minutes.
    static func spent(since start: Date, now: Date) -> (digits: String, unit: String) {
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        if minutes < 100 { return ("\(minutes)", "min") }
        return ("\(minutes / 60):" + String(format: "%02d", minutes % 60), "h")
    }

    /// Compact due label for a row: only the clock for a timed task due today, nothing
    /// for a task simply due today, the weekday inside a week, then "Mon 23" / "4 Jan".
    static func due(for task: TaskItem, now: Date, calendar: Calendar = .current) -> (text: String, isClock: Bool)? {
        guard let due = task.dueDate else { return nil }
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        switch offset {
        case 0:
            return task.dueHasTime ? (HudFormat.clock(due), true) : nil
        case -1:
            return ("Yesterday", false)
        case 1...6:
            return (format(due, "EEE", calendar), false)
        case 7...27:
            return (format(due, "EEE d", calendar), false)
        default:
            let sameYear = calendar.component(.year, from: due) == calendar.component(.year, from: now)
            return (format(due, sameYear ? "d MMM" : "d MMM yyyy", calendar), false)
        }
    }

    /// Group title of a Finished day: "Today", "Yesterday", "Mon 16", "4 Jan".
    static func historyTitle(for day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day ?? 0
        if offset == 1 { return "Yesterday" }
        if (2...27).contains(offset) { return format(day, "EEE d", calendar) }
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        return format(day, sameYear ? "d MMM" : "d MMM yyyy", calendar)
    }

    private static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        HudFormat.cached(pattern, date: date, calendar: calendar)
    }
}

extension TaskStatus {
    /// The state's name in row actions and menus: To do · Doing · Blocked · Done.
    var shortTitle: String {
        switch self {
        case .open: "To do"
        case .inProgress: "Doing"
        case .blocked: "Blocked"
        case .completed: "Done"
        }
    }
}
