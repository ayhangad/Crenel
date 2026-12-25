import SwiftUI

struct IssueReportButton: View {
    @EnvironmentObject private var appState: AppState
    @State private var showing = false
    @State private var copied = false
    @State private var report = ""

    var body: some View {
        HudButton("Preview…", size: .small) {
            report = IssueReport.text(permissions: appState.audioCapturePermissions,
                                      accessibility: appState.accessibilityPermissionGranted,
                                      status: appState.recordingCaptureStatus)
            copied = false
            showing = true
        }
        .sheet(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Report a problem").hudTrimmed(.title)
                Text("Only the information below is included. Copy it into your support message or choose where to share it. Nothing is sent automatically.")
                    .hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Text(verbatim: report).font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                .frame(height: 230).hudWell()
                HStack {
                    Button("Done") { showing = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    ShareLink(item: report) { Label("Share…", systemImage: "square.and.arrow.up") }
                    HudButton(copied ? "Copied" : "Copy report", glyph: .copy, kind: .primary, size: .small) {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(report, forType: .string)
                    }
                }
            }
            .padding(24).frame(width: 450).preferredColorScheme(.dark)
            .closesOnClickOutside { showing = false }
        }
    }
}

/// Shared by the notch and the desktop player.
struct RecordingTools: View {
    let meeting: StoredMeeting
    let actions: MeetingAnalysisActions
    let isProcessing: Bool
    let hasAudio: Bool
    var onChanged: () -> Void = {}
    let onSeek: (TimeInterval) -> Void
    /// The notch shows these as its own pages; nil opens a sheet or popover.
    var onOpen: ((MeetingBriefTool) -> Void)?
    /// The notch's editor page has just made a combined recording.
    var savedCombined = false

    @State private var editing = false
    @State private var showingIntervals = false
    @State private var merged = false

    var body: some View {
        HStack(spacing: 12) {
            HudButton("Edit recording", glyph: .edit, size: .small) {
                merged = false
                if let onOpen { onOpen(.edit) } else { editing = true }
            }
            .disabled(isProcessing)
            .help("Rename, link a calendar event or combine recordings")
            if merged || savedCombined {
                Text("New recording saved").hudTrimmed(.meta, Hud.Ink.ok)
            }
            Spacer(minLength: 0)
            if let intervals = meeting.intervals, !intervals.isEmpty {
                HudButton("Timeline (\(intervals.count))", glyph: .clock, size: .small) {
                    if let onOpen { onOpen(.timeline) } else { showingIntervals = true }
                }
                    .popover(isPresented: $showingIntervals) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Pauses and interruptions").hudTrimmed(.label)
                            RecordingIntervalList(intervals: intervals, hasAudio: hasAudio) { start in
                                showingIntervals = false
                                onSeek(start)
                            }
                        }.padding(18).frame(width: 370).preferredColorScheme(.dark)
                    }
            }
        }
        .sheet(isPresented: $editing) {
            RecordingEditor(meeting: meeting, actions: actions, hasAudio: hasAudio, onCancel: { editing = false }) { combined in
                merged = combined
                editing = false
                onChanged()
            }
        }
    }

    static func timeRange(_ interval: RecordingInterval) -> String {
        let start = TranscriptTextFormatter.timestamp(interval.start)
        let end = TranscriptTextFormatter.timestamp(ceil(interval.end))
        return "\(start) – \(end)"
    }
}

/// Pauses and interruptions; a click listens from just before one.
struct RecordingIntervalList: View {
    let intervals: [RecordingInterval]
    let hasAudio: Bool
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(intervals.indices, id: \.self) { index in
                let item = intervals[index]
                Button { onSeek(max(0, item.start - 1)) } label: {
                    HStack(spacing: Hud.Layout.rowPad) {
                        HudStatusShape(item.kind == .pause ? .off : .warn)
                        Text(verbatim: item.kind.label).hud(.label, Hud.Ink.ink1)
                        Spacer()
                        Text(verbatim: RecordingTools.timeRange(item)).hud(.meta).monospacedDigit()
                    }
                    .frame(height: 34)
                }
                .buttonStyle(DriveRowStyle())
                .disabled(!hasAudio)
            }
            Text(hasAudio ? "Select a range to listen from just before it." : "Audio is no longer available.")
                .hud(.meta).padding(.top, 6)
        }
    }
}

/// A sheet on the desktop, a page of the meeting in the notch.
struct RecordingEditor: View {
    let meeting: StoredMeeting
    let actions: MeetingAnalysisActions
    let hasAudio: Bool
    let onCancel: () -> Void
    let saved: (Bool) -> Void
    @Environment(\.hudRelief) private var inNotch
    @State private var title: String
    @State private var day: Date
    @State private var event: Meeting?
    @State private var choices: [Meeting]?
    @State private var loading = true
    @State private var candidates: [StoredMeeting] = []
    @State private var selected = Set<UUID>()
    @State private var saving = false
    @State private var failure: String?
    @State private var confirm = false
    @FocusState private var focused: Bool

    init(meeting: StoredMeeting, actions: MeetingAnalysisActions, hasAudio: Bool, onCancel: @escaping () -> Void, saved: @escaping (Bool) -> Void) {
        self.meeting = meeting
        self.actions = actions
        self.hasAudio = hasAudio
        self.onCancel = onCancel
        self.saved = saved
        _title = State(initialValue: meeting.title)
        _day = State(initialValue: meeting.sourceMeeting?.startDate ?? meeting.startedAt)
        _event = State(initialValue: meeting.sourceMeeting)
    }

    private var changed: Bool {
        !selected.isEmpty || title != meeting.title || event?.id != meeting.sourceMeeting?.id
    }

    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 180
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !inNotch { Text("Edit recording").hudTrimmed(.title) }
            TextField("Recording title", text: $title).textFieldStyle(.plain)
                .focused($focused).hudField(isFocused: focused).accessibilityLabel("Recording title")
            calendar
            if hasAudio { recordings }
            if let failure {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    HudStatusShape(.err)
                    Text(verbatim: failure).hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if confirm {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Create a combined recording?").hud(.label, Hud.Ink.ink1)
                    Text("Audio and screenshots are joined in time order, without the wait between recordings. Originals stay unchanged. Crenel will use your transcription, notes and audio deletion settings. Cloud providers may receive the audio or text.")
                        .hud(.meta).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        if saving { HudSpinner() }
                        HudButton("Back", key: "esc") { confirm = false }.hudShortcut(.cancelAction)
                        HudButton("Combine and transcribe", key: "↩", kind: .primary, action: save).hudShortcut(.defaultAction)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if saving { HudSpinner() }
                    HudButton("Cancel", key: "esc", action: onCancel).hudShortcut(.cancelAction)
                    HudButton(selected.isEmpty ? "Save" : "Combine \(selected.count + 1) recordings…", key: "↩", kind: .primary) {
                        if selected.isEmpty { save() } else { confirm = true }
                    }.disabled(!valid).hudShortcut(.defaultAction)
                }
            }
        }
        .hudMove(confirm)
        .hudMove(failure)
        .hudMove(choices?.count)
        .hudMove(candidates.count)
        .holdsNotchOpen(saving || changed)
        // Saving may join recordings, so a click beside the sheet never decides it.
        .closesOnClickOutside { if !saving, !changed { onCancel() } }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .frame(width: inNotch ? nil : 425)
        .padding(inNotch ? 0 : 24)
        .preferredColorScheme(.dark)
        .task {
            if hasAudio { candidates = await actions.availableAudio().filter { $0.id != meeting.id } }
        }
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Calendar event").hudTrimmed(.label)
                Spacer()
                // The compact style opens a calendar popover; the notch types the date instead.
                if inNotch {
                    DatePicker("Event date", selection: $day, displayedComponents: .date).labelsHidden().datePickerStyle(.stepperField)
                } else {
                    DatePicker("Event date", selection: $day, displayedComponents: .date).labelsHidden()
                }
            }
            if inNotch { eventChoices } else { HStack {
                Menu {
                    Button("No linked event") { event = nil }
                    ForEach(choices ?? []) { item in
                        Button { link(item) } label: { Text(verbatim: name(of: item)) }
                    }
                } label: {
                    Text(verbatim: event?.title ?? "No linked event").lineLimit(1)
                }
                if loading { HudSpinner() }
                if event != nil {
                    Button("Unlink") { event = nil }.buttonStyle(.link)
                }
            } }
            if let event {
                Text(verbatim: ClockText.dateAndTime(event.startDate)).hud(.meta)
            }
            if !loading && (choices ?? []).isEmpty {
                Text(choices == nil ? "Enable Calendar access in Settings to link an event." : "No events for this day.")
                    .hud(.meta)
            }
        }
        .task(id: day) {
            loading = true
            choices = nil
            let items = await actions.calendarEvents(day)
            guard !Task.isCancelled else { return }
            choices = items
            loading = false
        }
    }

    private func name(of item: Meeting) -> String {
        "\(ClockText.string(item.startDate))  \(item.title)"
    }

    private func link(_ item: Meeting) {
        if title == event?.title || title == FileMeetingRepository.defaultTitle { title = item.title }
        event = item
    }

    /// The day's events laid out on the page; the linked one stays when another day shows.
    private var eventChoices: some View {
        let day = choices ?? []
        let all = (event.map { linked in day.contains { $0.id == linked.id } ? [] : [linked] } ?? []) + day
        return DesktopFlow(spacing: 2) {
            Button("No linked event") { event = nil }.buttonStyle(HudPillStyle(isOn: event == nil))
            ForEach(all) { item in
                Button { link(item) } label: { Text(verbatim: name(of: item)).lineLimit(1) }
                    .buttonStyle(HudPillStyle(isOn: event?.id == item.id))
                    .accessibilityAddTraits(event?.id == item.id ? .isSelected : [])
            }
            if loading { HudSpinner() }
        }
        .padding(.leading, -10)
    }

    private var recordings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Combine with other recordings").hudTrimmed(.label)
            Text("Optional. Creates a new copy in chronological order.").hud(.meta)
            if candidates.isEmpty {
                Text("No other recordings with audio available.").hud(.meta, Hud.Ink.ink2)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(candidates) { item in
                            Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { checked in
                                if checked { selected.insert(item.id) } else { selected.remove(item.id) }
                            })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: item.title).lineLimit(1)
                                    Text(verbatim: ClockText.dateAndTime(item.startedAt)
                                         + " · " + TranscriptTextFormatter.timestamp(item.duration)).hud(.meta)
                                }
                            }.toggleStyle(.checkbox)
                        }
                    }.padding(10)
                }.frame(height: min(150, CGFloat(candidates.count) * 55 + 10)).hudWell()
            }
        }
    }

    private func save() {
        guard !saving, valid else { return }
        failure = nil
        saving = true
        Task {
            let result = await actions.saveRecording([meeting.id] + Array(selected), title, event)
            saving = false
            switch result {
            case .succeeded: saved(!selected.isEmpty)
            case .failed(let message): failure = message
            }
        }
    }
}
