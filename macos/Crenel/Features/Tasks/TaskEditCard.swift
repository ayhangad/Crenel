import SwiftUI

struct TaskEditCard: View {
    let task: TaskItem
    let creating: Bool
    let now: Date
    var sourceMeetingTitle: String?
    let onClose: () -> Void
    @Environment(\.crenelActions) private var actions
    @EnvironmentObject private var appState: AppState
    @State private var draft: TaskItem
    @State private var deleting: Bool
    /// Why a blocked task waits.
    @State private var reason: String
    /// In the notch the card is a page: everything is picked on it, nothing drops out of it.
    @Environment(\.hudRelief) private var inNotch
    @FocusState private var focused: Bool
    /// "Pick a date" was pressed: the date field stands under the days.
    @State private var picksDate = false

    init(task: TaskItem, now: Date, sourceMeetingTitle: String? = nil, creating: Bool = false,
         asksToDelete: Bool = false, onClose: @escaping () -> Void) {
        self.task = task
        self.creating = creating
        self.now = now
        self.sourceMeetingTitle = sourceMeetingTitle
        self.onClose = onClose
        _draft = State(initialValue: task)
        _deleting = State(initialValue: asksToDelete)
        _reason = State(initialValue: task.blockedReason ?? "")
    }

    var body: some View {
        if inNotch { page.hudMove(deleting).holdsNotchOpen(draft != task) } else { card.closesOnClickOutside(closeFromOutside) }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(creating ? "New task" : "Edit task").hud(.hero)
                Spacer()
                HudIconButton(.close, help: "Close", action: onClose)
            }.padding(.bottom, 6)
            TextField("What needs to get done?", text: $draft.title).textFieldStyle(.plain).hudField(height: 40)
            HStack {
                Text("When")
                Spacer()
                if draft.dueDate != nil {
                    DatePicker("Date", selection: dueDay, displayedComponents: .date).labelsHidden()
                }
                Menu(draft.dueDate == nil ? "No date" : "Change") {
                    Button("Today") { setDay(0) }
                    Button("Tomorrow") { setDay(1) }
                    Button("Friday") {
                        let friday = Calendar.current.nextDate(after: now, matching: DateComponents(weekday: 6), matchingPolicy: .nextTime)
                        draft.moveDue(to: friday)
                    }
                    Button("Weekend") { draft.moveDue(to: Calendar.current.nextWeekend(startingAfter: now)?.start) }
                    Button("Next week") { setDay(7) }
                    Button("No date") { draft.moveDue(to: nil) }
                }.fixedSize()
            }.padding(.bottom, 10).driveRule()
            HStack {
                Text("Time")
                Spacer()
                if draft.dueHasTime {
                    DatePicker("Time", selection: dueTime, displayedComponents: .hourAndMinute).labelsHidden()
                    HudIconButton(.close, small: true, help: "Remove time") { draft.moveDue(to: draft.dueDate, keepsTime: false) }
                } else {
                    HudButton("Add time", size: .small, action: addTime)
                }
            }.padding(.bottom, 10).driveRule()
            if !creating, !draft.isArchived {
                HStack {
                    Text("Status")
                    Spacer()
                    Picker("Status", selection: Binding(get: { draft.status }, set: { draft.setStatus($0) })) {
                        ForEach(TaskStatus.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 150, alignment: .trailing)
                }.padding(.bottom, 10).driveRule()
                if draft.status == .blocked { reasonField }
            }
            HStack {
                Text("Repeat")
                Spacer()
                Menu(draft.recurrence?.displayText ?? "Never") {
                    Button("Never") { draft.recurrence = nil }
                    ForEach([TaskRecurrence.daily, .weekdaysOnly, .weekly, .monthly, .yearly], id: \.self) { rule in
                        Button(rule.displayText) {
                            draft.recurrence = rule
                            if draft.dueDate == nil { setDay(0) }
                        }
                    }
                }.frame(width: 150, alignment: .trailing)
            }.padding(.bottom, 10).driveRule()
            HStack {
                Text("Priority")
                Spacer()
                Picker("Priority", selection: $draft.priority) {
                    ForEach(TaskPriority.allCases, id: \.self) { Text($0.shortText).tag($0) }
                }.labelsHidden().frame(width: 150, alignment: .trailing)
            }.padding(.bottom, 10).driveRule()
            TextField("Note", text: Binding(get: { draft.notes ?? "" }, set: { draft.notes = $0 }), axis: .vertical)
                .lineLimit(1...5).textFieldStyle(.plain).padding(12).background(Hud.Ink.field, in: .rect(cornerRadius: 10))
            if let id = task.sourceMeetingID {
                HudButton(sourceMeetingTitle.map { "From \($0)" } ?? "From a meeting", glyph: .transcript, kind: .ghost) {
                    onClose()
                    actions.tasks.openSourceMeeting(id)
                }
            }
            HStack(spacing: 4) {
                if !creating {
                    HudButton("Delete", glyph: .trash, kind: .ghost) { deleting = true }
                        .foregroundStyle(Hud.Ink.live)
                    HudButton(task.isArchived ? "Restore" : "Archive", glyph: task.isArchived ? .history : .archive, kind: .ghost) { save(archive: true) }
                        .disabled(!canSave)
                }
                Spacer(minLength: 0)
                HudButton("Cancel", kind: .ghost, action: onClose).keyboardShortcut(.cancelAction)
                HudButton(creating ? "Add task" : "Save", kind: .primary) { save(archive: false) }.keyboardShortcut(.defaultAction).disabled(!canSave)
            }.padding(.top, 10)
        }.padding(22).frame(width: 456).background(Hud.Layer.sheet)
        .alert("Delete “\(task.title)” permanently?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { actions.tasks.delete(task); onClose() }
        }
    }

    // MARK: Notch page

    private var page: some View {
        VStack(alignment: .leading, spacing: 14) {
            NotchPageTitle(title: creating ? String(localized: "New task") : String(localized: "Edit task"), onBack: onClose)
            TextField("What needs to get done?", text: $draft.title).textFieldStyle(.plain).hud(.body)
                .focused($focused).hudField(height: 40, isFocused: focused)
            VStack(alignment: .leading, spacing: 10) {
                choices("When", dates.map(\.title), chosen: chosenDate) { index in
                    if let date = dates[index].date {
                        picksDate = false
                        draft.moveDue(to: date())
                    } else {
                        picksDate = true
                        if draft.dueDate == nil { setDay(0) }
                    }
                }
                if draft.dueDate != nil {
                    // Fields, not the compact pickers: those open a popover over the notch.
                    HStack(spacing: 0) {
                        Text("Time").hud(.label, Hud.Ink.ink2).frame(width: 58, alignment: .leading)
                        if showsDateField {
                            DatePicker("Date", selection: dueDay, displayedComponents: .date).labelsHidden().datePickerStyle(.stepperField)
                                .padding(.leading, 10).padding(.trailing, 4)
                        }
                        if draft.dueHasTime {
                            DatePicker("Time", selection: dueTime, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField)
                                .padding(.leading, showsDateField ? 0 : 10)
                            HudIconButton(.close, small: true, help: "Remove time") { draft.moveDue(to: draft.dueDate, keepsTime: false) }
                        } else {
                            Button("Add time", action: addTime).buttonStyle(HudPillStyle(isOn: false))
                        }
                    }
                    .frame(minHeight: 26)
                }
                choices("Repeat", rules.map { $0?.displayText ?? String(localized: "Never") },
                        chosen: rules.firstIndex(of: draft.recurrence)) { index in
                    draft.recurrence = rules[index]
                    if rules[index] != nil, draft.dueDate == nil { setDay(0) }
                }
                choices("Priority", TaskPriority.allCases.map(\.shortText), chosen: TaskPriority.allCases.firstIndex(of: draft.priority)) {
                    draft.priority = TaskPriority.allCases[$0]
                }
                if !creating, !draft.isArchived {
                    choices("Status", TaskStatus.allCases.map(\.title), chosen: TaskStatus.allCases.firstIndex(of: draft.status)) {
                        draft.setStatus(TaskStatus.allCases[$0])
                    }
                    if draft.status == .blocked { reasonField.padding(.leading, 58) }
                }
            }
            TextField("Note", text: Binding(get: { draft.notes ?? "" }, set: { draft.notes = $0 }), axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.plain).hud(.label)
                .padding(.horizontal, Hud.Layout.rowPad).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Hud.Ink.field, in: .rect(cornerRadius: Hud.Layout.slabRadius))
            if let id = task.sourceMeetingID {
                HudButton(sourceMeetingTitle.map { "From \($0)" } ?? "From a meeting", glyph: .transcript, kind: .ghost) {
                    onClose()
                    actions.tasks.openSourceMeeting(id)
                }.padding(.leading, -12)
            }
            if deleting {
                HudConfirm(question: String(localized: "Delete this task permanently?"), action: "Delete") { deleting = false } onConfirm: {
                    actions.tasks.delete(task)
                    onClose()
                }.transition(.hudFade)
            } else {
                HStack(spacing: 0) {
                    if !creating {
                        HudButton("Delete", glyph: .trash, kind: .ghost) { deleting = true }.padding(.leading, -12)
                        HudButton(task.isArchived ? "Restore" : "Archive", glyph: task.isArchived ? .history : .archive, kind: .ghost) { save(archive: true) }
                            .disabled(!canSave)
                    }
                    Spacer(minLength: 0)
                    HudButton(creating ? "Add task" : "Save", kind: .primary) { save(archive: false) }
                        .hudShortcut(.defaultAction).disabled(!canSave)
                }
            }
        }
    }

    /// A name and its choices in one line, wrapping when they don't fit.
    private func choices(_ title: LocalizedStringKey, _ names: [String], chosen: Int?, choose: @escaping (Int) -> Void) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(title).hud(.label, Hud.Ink.ink2).frame(width: 58, height: 26, alignment: .leading)
            DesktopFlow(spacing: 2) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    Button(name) { choose(index) }.buttonStyle(HudPillStyle(isOn: index == chosen))
                        .accessibilityAddTraits(index == chosen ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The days on offer; the last one, "Pick a date", stands for every other day.
    private var dates: [(title: String, date: (() -> Date?)?)] {
        let calendar = Calendar.current
        func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) }
        return [
            (String(localized: "No date"), { nil }),
            (String(localized: "Today"), { day(0) }),
            (String(localized: "Tomorrow"), { day(1) }),
            (String(localized: "Friday"), { calendar.nextDate(after: now, matching: DateComponents(hour: 0, weekday: 6), matchingPolicy: .nextTime) }),
            (String(localized: "Weekend"), { calendar.nextWeekend(startingAfter: now)?.start }),
            (String(localized: "Next week"), { day(7) }),
            (String(localized: "Pick a date"), nil)
        ]
    }

    private var showsDateField: Bool { picksDate || offered(in: dates) == nil }
    private var chosenDate: Int? { picksDate ? dates.count - 1 : offered(in: dates) ?? dates.count - 1 }

    private func offered(in days: [(title: String, date: (() -> Date?)?)]) -> Int? {
        guard let due = draft.dueDate else { return days.firstIndex { $0.date != nil && $0.date?() == nil } }
        return days.firstIndex { day in day.date?().map { Calendar.current.isDate($0, inSameDayAs: due) } ?? false }
    }

    private var rules: [TaskRecurrence?] {
        let common: [TaskRecurrence?] = [nil, .daily, .weekdaysOnly, .weekly, .monthly, .yearly]
        return common.contains(draft.recurrence) ? common : [draft.recurrence] + common
    }

    private var reasonField: some View {
        TextField("Waiting on…", text: $reason).textFieldStyle(.plain).hud(.label).hudField()
    }

    // MARK: Changes

    private var canSave: Bool { TaskItem.normalizedTitle(draft.title) != nil }

    private func setDay(_ offset: Int) {
        draft.moveDue(to: Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: now)))
    }

    private var dueDay: Binding<Date> {
        Binding(get: { draft.dueDate ?? now }, set: { draft.moveDue(to: $0) })
    }

    private var dueTime: Binding<Date> {
        Binding(get: { draft.dueDate ?? now }, set: { draft.setDue($0, hasTime: true) })
    }

    /// The next full hour today; nine in the morning on any other day.
    private func addTime() {
        let calendar = Calendar.current
        let day = draft.dueDate ?? now
        let hour = calendar.isDate(day, inSameDayAs: now) ? min(23, calendar.component(.hour, from: now) + 1) : 9
        draft.setDue(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), hasTime: true)
    }

    /// A click beside the sheet keeps what was typed; Close drops it.
    private func closeFromOutside() {
        let changed = draft != task || reason != (task.blockedReason ?? "")
        if changed, canSave { save(archive: false) } else { onClose() }
    }

    private func save(archive: Bool) {
        guard let title = TaskItem.normalizedTitle(draft.title),
              var current = creating ? draft : appState.tasks.first(where: { $0.id == task.id }) else { return }
        current.title = title
        current.notes = draft.notes?.isEmpty == true ? nil : draft.notes
        current.setDue(draft.dueDate, hasTime: draft.dueHasTime)
        current.priority = draft.priority
        current.recurrence = draft.recurrence
        // Finishing goes the same way as the circle, so a repeating task moves on.
        let finishes = !creating && draft.isCompleted && !task.isCompleted
        if draft.isCompleted == task.isCompleted || !draft.isCompleted {
            current.setStatus(draft.status)
            current.setBlockedReason(reason)
        }
        if archive {
            if task.isArchived { actions.tasks.restore(current) } else { actions.tasks.archive(current) }
        } else {
            if finishes { actions.tasks.setStatus(current, .completed) } else { actions.tasks.save(current) }
        }
        onClose()
    }
}
