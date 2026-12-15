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

    @State private var editing = false
    @State private var showingIntervals = false
    @State private var merged = false

    var body: some View {
        HStack(spacing: 12) {
            HudButton("Edit recording", glyph: .edit, size: .small) {
                merged = false
                editing = true
            }
            .disabled(isProcessing)
            .help("Rename, link a calendar event or combine recordings")
            if merged {
                Text("New recording saved").hudTrimmed(.meta, Hud.Ink.ok)
            }
            Spacer(minLength: 0)
            if let intervals = meeting.intervals, !intervals.isEmpty {
                HudButton("Timeline (\(intervals.count))", glyph: .clock, size: .small) { showingIntervals = true }
                    .popover(isPresented: $showingIntervals) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Pauses and interruptions").hudTrimmed(.label)
                            ScrollView {
                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(intervals.indices, id: \.self) { i in
                                        let item = intervals[i]
                                        Button {
                                            showingIntervals = false
                                            onSeek(max(0, item.start - 1))
                                        } label: {
                                            HStack {
                                                HudStatusShape(item.kind == .pause ? .off : .warn)
                                                Text(verbatim: item.kind.label).hud(.meta, Hud.Ink.ink1)
                                                Spacer()
                                                Text(verbatim: Self.timeRange(item)).monospacedDigit()
                                            }.contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!hasAudio)
                                    }
                                }
                            }
                            .frame(height: min(240, CGFloat(intervals.count) * 34))
                            Text(hasAudio ? "Select a range to listen from just before it." : "Audio is no longer available.")
                                .hud(.meta, Hud.Ink.ink2)
                        }.padding(18).frame(width: 370).preferredColorScheme(.dark)
                    }
            }
        }
        .sheet(isPresented: $editing) {
            RecordingEditor(meeting: meeting, actions: actions, hasAudio: hasAudio) { combined in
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

private struct RecordingEditor: View {
    let meeting: StoredMeeting
    let actions: MeetingAnalysisActions
    let hasAudio: Bool
    let saved: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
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

    init(meeting: StoredMeeting, actions: MeetingAnalysisActions, hasAudio: Bool, saved: @escaping (Bool) -> Void) {
        self.meeting = meeting
        self.actions = actions
        self.hasAudio = hasAudio
        self.saved = saved
        _title = State(initialValue: meeting.title)
        _day = State(initialValue: meeting.sourceMeeting?.startDate ?? meeting.startedAt)
        _event = State(initialValue: meeting.sourceMeeting)
    }

    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 180
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit recording").hudTrimmed(.title)
            TextField("Recording title", text: $title).textFieldStyle(.plain)
                .focused($focused).hudField(isFocused: focused).accessibilityLabel("Recording title")
            calendar
            if hasAudio { recordings }
            if let failure {
                Text(verbatim: failure).hud(.meta, Hud.Ink.signal).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if saving { HudSpinner() }
                HudButton(selected.isEmpty ? "Save changes" : "Combine \(selected.count + 1) recordings…",
                          kind: .primary, size: .small) {
                    if selected.isEmpty { save() } else { confirm = true }
                }.disabled(!valid).keyboardShortcut(.defaultAction)
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .frame(width: 425)
        .padding(24)
        .preferredColorScheme(.dark)
        .task {
            if hasAudio { candidates = await actions.availableAudio().filter { $0.id != meeting.id } }
        }
        .alert("Create a combined recording?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Combine and transcribe") { save() }
        } message: {
            Text("Audio and screenshots are joined in time order, without the wait between recordings. Originals stay unchanged. Crenel will use your transcription, notes and audio deletion settings. Cloud providers may receive the audio or text.")
        }
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Calendar event").hudTrimmed(.label)
                Spacer()
                DatePicker("Event date", selection: $day, displayedComponents: .date).labelsHidden()
            }
            HStack {
                Menu {
                    Button("No linked event") { event = nil }
                    ForEach(choices ?? []) { item in
                        Button {
                            if title == event?.title || title == FileMeetingRepository.defaultTitle {
                                title = item.title
                            }
                            event = item
                        } label: {
                            Text(verbatim: "\(item.startDate.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))  \(item.title)")
                        }
                    }
                } label: {
                    Text(verbatim: event?.title ?? "No linked event").lineLimit(1)
                }
                if loading { HudSpinner() }
                if event != nil {
                    Button("Unlink") { event = nil }.buttonStyle(.link)
                }
            }
            if let event {
                Text(verbatim: event.startDate.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale))).hud(.meta)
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
                                    Text(verbatim: item.startedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale))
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
