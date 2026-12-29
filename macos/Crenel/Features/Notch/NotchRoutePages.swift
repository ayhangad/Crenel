import SwiftUI

/// A page over the tabs: one event, the search, archived tasks. Back returns to the tab
/// it was opened from.
enum NotchRoute: Equatable {
    case search
    case event(Meeting)
    case archive
    /// One task to edit; `asksToDelete` opens it on the question.
    case task(UUID, fromArchive: Bool = false, asksToDelete: Bool = false)
    case deleteMeeting(StoredMeeting)

    var id: String {
        switch self {
        case .search: "search"
        case .event(let meeting): "event.\(meeting.id)"
        case .archive: "archive"
        case .task(let id, _, _): "task.\(id)"
        case .deleteMeeting(let meeting): "delete.\(meeting.id)"
        }
    }

}

struct NotchRoutePage: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions
    let route: NotchRoute
    let onOpenMeetingURL: (URL) -> Void
    let onStartRecording: () -> Void
    let onOpenStoredMeeting: (StoredMeeting) -> Void

    var body: some View {
        switch route {
        case .event(let meeting):
            NotchEventPage(event: meeting, isRecording: appState.meetingFlow.isRecording, onBack: back,
                           onJoin: { url in back(); onOpenMeetingURL(url) },
                           onRecord: { back(); onStartRecording() },
                           onOpenInCalendar: { actions.openInCalendar(meeting) },
                           onOpenStoredMeeting: { back(); onOpenStoredMeeting($0) })
        case .search:
            NotchSearchPage(onBack: back, onOpenMeeting: { back(); onOpenStoredMeeting($0) })
        case .archive:
            NotchArchivePage(onBack: back)
        case .task(let id, let fromArchive, let asksToDelete):
            NotchTaskPage(id: id, asksToDelete: asksToDelete) { appState.notchRoute = fromArchive ? .archive : nil }
        case .deleteMeeting(let meeting):
            NotchPage {
                NotchPageTitle(title: String(localized: "Delete meeting?"), onBack: back)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: meeting.title).hud(.body).lineLimit(1)
                    Text("Audio, transcript and notes move to the Trash.").hud(.meta)
                }
                NotchControls {
                    HudButton("Cancel", kind: .ghost, action: back)
                    HudButton("Delete", glyph: .trash, kind: .danger) { back(); actions.deleteMeeting(meeting) }
                }
            }
        }
    }

    private func back() { appState.notchRoute = nil }
}

/// The back arrow and the page's name.
struct NotchPageTitle<Trailing: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            HudIconButton(.chevronLeft, help: "Back", action: onBack).hudShortcut(.cancelAction).padding(.leading, -8)
            Text(verbatim: title).hud(.hero).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: 28)
    }
}

extension NotchPageTitle where Trailing == EmptyView {
    init(title: String, onBack: @escaping () -> Void) {
        self.init(title: title, onBack: onBack) { EmptyView() }
    }
}

// MARK: - Event

struct NotchEventPage: View {
    let event: Meeting
    var isRecording = false
    var now = Date()
    let onBack: () -> Void
    let onJoin: (URL) -> Void
    let onRecord: () -> Void
    let onOpenInCalendar: () -> Void
    var onOpenStoredMeeting: (StoredMeeting) -> Void = { _ in }
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions
    @State private var copied = false
    @State private var lastTime: MeetingPreparation?

    var body: some View {
        NotchPage {
            NotchPageTitle(title: event.title, onBack: onBack)
            VStack(alignment: .leading, spacing: 13) {
                fact(.clock, when)
                if let place { fact(event.meetingURL == nil ? .place : .video, place) }
                if event.responseStatus == .pending { fact(.bell, String(localized: "Waiting for your answer. Answer in Calendar.")) }
                if !event.attendees.isEmpty { fact(.people, event.attendees.prefix(6).joined(separator: ", ")) }
            }
            if let lastTime { left(by: lastTime).transition(.hudFade) }
            NotchControls {
                HStack(spacing: 2) {
                    HudButton("Calendar", glyph: .calendar, kind: .ghost, size: .small, action: onOpenInCalendar).help("Open in Calendar")
                    if let url = event.meetingURL {
                        HudButton(copied ? "Copied" : "Copy link", glyph: copied ? .check : .copy, kind: .ghost, size: .small) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(url.absoluteString, forType: .string)
                            copied = true
                        }
                    }
                }
                .padding(.leading, -10)
            } buttons: {
                if !isRecording { HudButton("Record", action: onRecord) }
                if let url = event.meetingURL {
                    HudButton("Join meeting", kind: .primary) { onJoin(url) }.hudShortcut(.defaultAction)
                }
            }
        }
        .hudMove(lastTime)
        .task(id: event.id) { lastTime = await actions.preparation(event) }
    }

    /// The last meeting of this series: what was decided and what is still open.
    @ViewBuilder private func left(by last: MeetingPreparation) -> some View {
        let open = MeetingPreparation.openTasks(from: last.previous, in: appState.tasks)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Last time").hud(.label, Hud.Ink.ink1).accessibilityAddTraits(.isHeader)
                Text(verbatim: DesktopFormat.dayGroup(last.previous.startedAt, now: now)).hud(.meta)
                Spacer(minLength: 0)
                HudButton("Open note", glyph: .transcript, kind: .ghost, size: .small) { onOpenStoredMeeting(last.previous) }
                    .padding(.trailing, -10)
            }
            ForEach(Array(last.decisions.enumerated()), id: \.offset) { _, decision in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "•").foregroundStyle(Hud.Ink.ink3).accessibilityHidden(true)
                    Text(verbatim: decision).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .hud(.read)
            }
            if !open.isEmpty {
                VStack(spacing: 0) {
                    ForEach(open) { task in
                        TaskRowView(task: task, now: now, compact: true, showSource: false).driveRule(task.id != open.last?.id)
                    }
                }
            }
        }
    }

    private func fact(_ glyph: HudGlyph, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Hud.Layout.rowPad) {
            HudIcon(glyph, size: 16)
            Text(verbatim: text).hud(.body).lineLimit(2).textSelection(.enabled)
        }
    }

    private var place: String? { event.venueWord }

    private var when: String {
        let calendar = Calendar.current
        let day = calendar.isDate(event.startDate, inSameDayAs: now) ? String(localized: "Today")
            : event.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide))
        if event.isAllDay { return String(localized: "\(day), all day") }
        return "\(day), \(HudFormat.clock(event.startDate)) – \(HudFormat.clock(event.endDate))"
    }
}

// MARK: - Search

/// Pages, meetings and tasks in one list. ↑↓ moves, ↩ opens, esc goes back.
struct NotchSearchPage: View {
    @EnvironmentObject private var appState: AppState
    let onBack: () -> Void
    let onOpenMeeting: (StoredMeeting) -> Void
    @State var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    private struct Result: Identifiable {
        let id: String
        let group: String
        let glyph: HudGlyph
        let title: String
        let run: () -> Void
    }

    var body: some View {
        let results = results
        NotchPage {
            NotchPageTitle(title: String(localized: "Search Crenel"), onBack: onBack)
            HStack(spacing: 10) {
                HudIcon(.search, size: 16).foregroundStyle(Hud.Ink.ink2)
                TextField("", text: $query, prompt: Text("Meetings, tasks, pages…").foregroundStyle(Hud.Ink.ink3))
                    .textFieldStyle(.plain).hud(.body).focused($focused)
                    .onSubmit { results.indices.contains(selected) ? results[selected].run() : () }
                    .onKeyPress(.downArrow) { move(1, in: results.count) }
                    .onKeyPress(.upArrow) { move(-1, in: results.count) }
                    .accessibilityLabel("Search Crenel")
                if !query.isEmpty { HudIconButton(.close, small: true, help: "Clear search") { query = "" } }
            }
            .hudField(isFocused: focused)
            VStack(spacing: 0) {
                ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                    if index == 0 || results[index - 1].group != result.group {
                        Text(verbatim: result.group).hud(.section).accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.top, index == 0 ? 0 : 14).padding(.bottom, 6)
                    }
                    Button(action: result.run) {
                        HStack(spacing: 10) {
                            HudIcon(result.glyph, size: 16).foregroundStyle(Hud.Ink.ink2)
                            Text(verbatim: result.title).hud(.body).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(NotchLineStyle(isChosen: index == selected))
                }
                if results.isEmpty { Text("No results").hud(.meta).frame(maxWidth: .infinity).padding(.vertical, 18) }
            }
        }
        .onAppear { focused = true }
        .onChange(of: query) { selected = 0 }
    }

    private func move(_ step: Int, in count: Int) -> KeyPress.Result {
        guard count > 0 else { return .ignored }
        selected = (selected + step + count) % count
        return .handled
    }

    private var results: [Result] {
        let text = query.trimmingCharacters(in: .whitespaces)
        func matches(_ title: String) -> Bool { text.isEmpty || title.localizedStandardContains(text) }
        let pages: [Result] = AppState.PanelTab.allCases.filter { matches($0.bandTitle) }.map { tab in
            Result(id: "page.\(tab.rawValue)", group: String(localized: "Pages"), glyph: tab == .meetings ? .gauge : tab == .recordings ? .people : .queue, title: tab.bandTitle) {
                appState.notchRoute = nil
                appState.selectedTab = tab
            }
        }
        let meetings = DesktopMeetingSearch.filter(appState.storedMeetings, query: text).prefix(6).map { meeting in
            Result(id: "meeting.\(meeting.id)", group: String(localized: "Meetings"), glyph: .transcript, title: meeting.title) { onOpenMeeting(meeting) }
        }
        let tasks = appState.tasks.filter { !$0.isArchived && $0.status != .completed && matches($0.title) }.prefix(5).map { task in
            Result(id: "task.\(task.id)", group: String(localized: "Tasks"), glyph: .queue, title: task.title) {
                appState.selectedTab = .tasks
                appState.notchRoute = .task(task.id)
            }
        }
        return pages + meetings + tasks
    }
}

// MARK: - Task

struct NotchTaskPage: View {
    @EnvironmentObject private var appState: AppState
    let id: UUID
    var asksToDelete = false
    let onBack: () -> Void

    var body: some View {
        if let task = appState.tasks.first(where: { $0.id == id }) {
            NotchPage {
                TaskEditCard(task: task, now: Date(),
                             sourceMeetingTitle: appState.storedMeetings.first { $0.id == task.sourceMeetingID }?.title,
                             asksToDelete: asksToDelete, onClose: onBack)
            }
        } else {
            Color.clear.frame(height: 1).onAppear(perform: onBack)
        }
    }
}

// MARK: - Archive

struct NotchArchivePage: View {
    @EnvironmentObject private var appState: AppState
    let onBack: () -> Void
    var now = Date()

    var body: some View {
        NotchPage {
            DriveTaskList(mode: .compact, now: now, onLeaveHistory: onBack, history: true)
        }
    }
}
