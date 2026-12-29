import SwiftUI

/// Meetings: the list on the window floor, the selected meeting on a sheet one layer up.
struct DesktopMeetingsPage: View {
    let actions: DesktopActions
    @Binding var selection: UUID?
    @Binding var meetingSection: MeetingSection
    @Binding var moment: DesktopMoment?
    @ObservedObject var index: DesktopMeetingIndex
    @ObservedObject var questions: MeetingQuestionModel
    let openSettings: (SettingsCategory) -> Void
    var openSource: (MeetingAnswer.Source) -> Void = { _ in }
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var crenelActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var filter = DesktopMeetingFilter.all
    @FocusState private var searchFocused: Bool
    @State private var detail: MeetingDetailContent?
    @State private var loadError = false
    @State private var revision = 0
    @State private var hoveredRow: AnyHashable?
    @Namespace private var listSpace

    private var filtered: [StoredMeeting] {
        DesktopMeetingSearch.filter(appState.storedMeetings, query: query, transcripts: index.entries.mapValues(\.haystack))
            .filter { filter.matches($0, actionCount: index.entries[$0.id]?.actionCount ?? 0) }
    }
    private var selected: StoredMeeting? { appState.storedMeetings.first { $0.id == selection } }
    private var processing: Bool { appState.processingJobs.contains { $0.meetingID == selection && $0.state != .failed } }
    private var requestID: String { "\(selection?.uuidString ?? "")|\(selected?.title ?? "")|\(processing)|\(selected?.processingStatus.rawValue ?? "")|\(revision)" }
    private var isEmpty: Bool { appState.storedMeetings.isEmpty }

    @State private var showUpcoming = false

    /// There are notes or transcripts to answer from.
    private var canAsk: Bool { appState.storedMeetings.contains { $0.processingStatus == .completed } }

    /// The typed text goes as a question; the list goes back to every meeting.
    private func ask() {
        questions.draft = query
        questions.send(actions.ask)
        query = ""
    }

    var body: some View {
        DesktopClock { now in
            ZStack { if selected != nil {
                sheet
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        if detail?.id != selection {
                            HudIconButton(.chevronLeft, help: "Back to meetings") { selection = nil }.padding(24)
                        }
                    }
                    .transition(.hudPage)
            } else {
                DrivePage {
                    DesktopToolbar(title: "Meetings") {
                        if !appState.meetingFlow.isRecording {
                            HudButton("Record", lamp: .red, action: actions.startRecording)
                                .disabled(appState.requiresTerminationConfirmation)
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                DesktopSearchField(text: $query, prompt: canAsk ? "Search or ask your meetings" : "Search notes and transcripts",
                                                   focus: $searchFocused)
                                    .background {
                                        Button("Search") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).opacity(0)
                                    }
                                if canAsk {
                                    HudButton("Ask", glyph: .ai, key: "⌘↩", action: ask)
                                        .keyboardShortcut(.return, modifiers: .command)
                                        .help("Sends the matching passages to your AI")
                                        .disabled(questions.isAsking || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                        }
                        DesktopMeetingAnswer(model: questions, ask: actions.ask, open: openSource, openSettings: { openSettings(.ai) })
                        HStack {
                            HudSegmented(items: [(DesktopMeetingFilter.all, "All"), (.needsAttention, "Needs attention"), (.withTasks, "With tasks")],
                                         selection: $filter)
                            Spacer()
                            HudButton("Coming up", glyph: .calendar, kind: .ghost) { showUpcoming.toggle() }
                                .popover(isPresented: $showUpcoming) {
                                    ScrollView {
                                        let upcoming = appState.upcomingMeetings.filter { $0.endDate > now }
                                        if upcoming.isEmpty { Text("No upcoming events.").hud(.meta) }
                                        ForEach(upcoming) { event in
                                            upcomingRow(event, now: now).onTapGesture { crenelActions.openInCalendar(event) }
                                        }
                                    }.padding(16).frame(width: 400, height: 320)
                                }
                        }
                    }
                    list(now: now)
                }
                .transition(.hudPage)
            } }
        }
        .task(id: requestID) { await loadSelection() }
        .onChange(of: appState.storedMeetings.map(\.id)) { _, ids in
            if let selection, !ids.contains(selection) { self.selection = nil; detail = nil }
        }
    }

    private func list(now: Date) -> some View {
        let groups = Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.startedAt) }
            .sorted { $0.key > $1.key }
        return LazyVStack(alignment: .leading, spacing: 0) {
            if groups.isEmpty { Text(isEmpty ? "No recordings yet. Start a recording above." : "No matching meetings.").hud(.meta) }
            ForEach(Array(groups.enumerated()), id: \.element.key) { offset, group in
                Text(DesktopFormat.dayGroup(group.key, now: now)).font(.system(size: 17, weight: .semibold))
                    .padding(.top, offset == 0 ? 0 : 22).padding(.bottom, 6)
                let rows = group.value.sorted { $0.startedAt > $1.startedAt }
                ForEach(rows) { meeting in
                    meetingRow(meeting).driveRule(meeting.id != rows.last?.id)
                }
            }
        }
        .focusable()
        .onKeyPress(.downArrow) { moveSelection(by: 1) }
        .onKeyPress(.upArrow) { moveSelection(by: -1) }
    }

    private func upcomingRow(_ meeting: Meeting, now: Date) -> some View {
        HStack(alignment: .top, spacing: Hud.Row.gap) {
            DesktopTimeColumn(DesktopFormat.clock(meeting.startDate))
            VStack(alignment: .leading, spacing: Hud.Layout.pair) {
                Text(verbatim: meeting.title).hudTrimmed(.body).truncationMode(.tail)
                Text(verbatim: upcomingMeta(meeting, now: now)).hudTrimmed(.meta)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .hudRow(.icon)
        .contentShape(Rectangle())
        .hudGlide(AnyHashable("upcoming-\(meeting.id)"), hovered: $hoveredRow, in: listSpace)
        .contextMenu {
            if let url = meeting.meetingURL {
                Button("Join meeting") { actions.openMeetingURL(url) }
                Button("Copy link") { actions.copyText(url.absoluteString) }
            }
            Button("Open in Calendar") { crenelActions.openInCalendar(meeting) }
        }
        .accessibilityElement(children: .combine)
    }

    private func upcomingMeta(_ meeting: Meeting, now: Date) -> String {
        let venue = DesktopFormat.venue(meeting)
        if Calendar.current.isDate(meeting.startDate, inSameDayAs: now) {
            let when = meeting.startDate > now ? "in \(NotchAgendaFormatter.durationText(meeting.startDate.timeIntervalSince(now)))" : "now"
            return [venue, when].compactMap { $0 }.joined(separator: " · ")
        }
        return [DesktopFormat.weekday(meeting.startDate), venue].compactMap { $0 }.joined(separator: " · ")
    }

    private func meetingRow(_ meeting: StoredMeeting) -> some View {
        let state = DesktopMeetingState.resolve(meeting, jobs: appState.processingJobs)
        let overview = index.entries[meeting.id]?.overview ?? ""
        return Button { selection = meeting.id } label: {
            HStack(spacing: 14) {
                HudIcon(state == .failed ? .warning : .people, size: 16, solid: state == .failed)
                    .foregroundStyle(state == .failed ? Hud.Ink.signal : Hud.Ink.ink2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(meeting.title).hud(.title)
                    Text(state == .ready && !overview.isEmpty ? overview : rowMeta(meeting, state: state)).hud(.meta, Hud.Ink.ink2)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if state == .processing { HudBusy() }
                Text(DesktopFormat.length(meeting.duration)).hud(.meta).monospacedDigit()
            }.lineLimit(1).frame(height: 66)
        }.buttonStyle(DriveRowStyle())
        .contextMenu {
            if meeting.processingStatus == .failed {
                Button("Retry processing") { actions.retryProcessing(meeting) }
            }
            Button("Delete meeting…", role: .destructive) { actions.deleteMeeting(meeting) }
        }
    }

    /// Second line: what the meeting left you and who was there, or the state it is in.
    private func rowMeta(_ meeting: StoredMeeting, state: DesktopMeetingState) -> String {
        switch state {
        case .processing: return "Processing"
        case .failed: return "Transcription failed"
        case .transcriptOnly: return "Transcript only"
        case .notTranscribed: return "Not transcribed"
        case .ready:
            var parts: [String] = []
            let entry = index.entries[meeting.id]
            if let entry, entry.actionCount > 0 { parts.append(entry.actionCount == 1 ? "1 task" : "\(entry.actionCount) tasks") }
            if let speakers = entry?.speakers, !speakers.isEmpty {
                parts.append(speakers.prefix(3).joined(separator: ", "))
            } else if let people = meeting.sourceMeeting.flatMap({ MeetingPeopleFormatter.count($0.attendees) }) {
                // No voices told apart: the calendar's head count ("5 people").
                parts.append(people)
            }
            if parts.isEmpty, let source = meeting.sourceMeeting, let venue = DesktopFormat.venue(source) { parts.append(venue) }
            return parts.isEmpty ? "Notes ready" : parts.joined(separator: " · ")
        }
    }

    private func moveSelection(by offset: Int) -> KeyPress.Result {
        let ids = filtered.sorted { $0.startedAt > $1.startedAt }.map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let next: Int
        if let selection, let index = ids.firstIndex(of: selection) {
            next = min(max(index + offset, 0), ids.count - 1)
        } else {
            next = offset > 0 ? 0 : ids.count - 1
        }
        withAnimation(reduceMotion ? nil : Hud.Motion.touch) { selection = ids[next] }
        return .handled
    }

    // MARK: Sheet

    @ViewBuilder private var sheet: some View {
        if let detail, detail.id == selection {
            DesktopMeetingDetail(content: detail, actions: actions, isProcessing: processing,
                                 importedActionIDs: Set(appState.tasks.filter { $0.sourceMeetingID == detail.id }.compactMap(\.sourceActionID)),
                                 openSettings: openSettings,
                                 onChanged: { index.invalidate(detail.id); revision += 1 }, onBack: { selection = nil }, section: $meetingSection,
                                 moment: $moment)
                .id(detail.id)
        } else if let selected {
            if loadError {
                VStack(spacing: Hud.Layout.block) {
                    HudStatusWell(.err)
                    VStack(spacing: Hud.Layout.pair) {
                        Text("Couldn’t open this meeting").hudTrimmed(.body, Hud.Ink.ink1)
                        Text("Its files couldn’t be read. The audio is still on disk.").hudTrimmed(.meta)
                    }
                    HStack(spacing: 8) {
                        HudButton("Show in Finder", glyph: .archive) { actions.revealMeetingAudio(selected) }
                        HudButton("Try again", key: "↩", kind: .primary) { revision += 1 }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .multilineTextAlignment(.center)
            } else {
                HStack(spacing: 8) {
                    HudSpinner()
                    Text("Opening meeting…").hud(.meta)
                }
            }
        }
    }

    private func loadSelection() async {
        guard let meeting = selected else { detail = nil; return }
        loadError = false
        do {
            let loaded = try await actions.loadMeeting(meeting)
            guard !Task.isCancelled, selection == meeting.id else { return }
            detail = loaded
            appState.noteOpened(meeting.id)
            index.update(loaded)
        } catch { if !Task.isCancelled, selection == meeting.id { loadError = true; detail = nil } }
    }
}
