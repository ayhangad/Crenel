@preconcurrency import AVFoundation
import SwiftUI

enum TranscriptTextFormatter {
    static func plainText(_ transcript: Transcript) -> String {
        guard !transcript.segments.isEmpty else {
            return transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return transcript.segments.map { segment in
            let speaker = segment.speakerName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = speaker.flatMap { $0.isEmpty ? nil : $0 }
                ?? fallbackSpeakerName(segment.speakerID)
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(displayName) [\(timestamp(segment.startTime))]\n\(text)"
        }
        .joined(separator: "\n\n")
    }

    static func fallbackSpeakerName(_ speakerID: String) -> String {
        let suffix = speakerID
            .split(separator: "_")
            .last
            .flatMap { Int($0) }
            .map { String($0 + 1) }
        return "Speaker \(suffix ?? speakerID)"
    }

    static func timestamp(_ time: TimeInterval) -> String {
        let totalSeconds = max(0, Int(time.rounded(.down)))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

enum TranscriptPresentationPolicy {
    // SwiftUI's macOS text-selection bridge retains a native text view for each
    // selectable row. Keeping it enabled on hundreds of rows makes scrolling grow
    // progressively more expensive, even when the rows live in a LazyVStack.
    static let inlineSelectionSegmentLimit = 80

    static func allowsInlineTextSelection(segmentCount: Int) -> Bool {
        segmentCount <= inlineSelectionSegmentLimit
    }
}

struct MeetingDetailContent: Identifiable {
    let meeting: StoredMeeting
    let storedTranscription: StoredTranscription?
    let markdown: String?
    let audioURL: URL

    var id: UUID { meeting.id }

    /// What Copy summary copies: summary, decisions and tasks, never the transcript.
    var summaryText: String? {
        guard let stored = storedTranscription, stored.summaryFailure == nil else { return nil }
        return stored.summary.map(MeetingMarkdownFormatter.notes)
    }

    /// What Copy transcript copies; nil when nothing was said.
    var transcriptText: String? {
        let text = storedTranscription.map { TranscriptTextFormatter.plainText($0.transcript) } ?? ""
        return text.isEmpty ? nil : text
    }
}

@MainActor
final class MeetingAudioPlayer: ObservableObject {
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var playbackFailed = false
    @Published private(set) var rate: Float = 1

    let duration: TimeInterval
    private let player: AVPlayer
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?

    init(url: URL, duration: TimeInterval) {
        self.duration = max(duration, 0.1)
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentTime = min(max(time.seconds, 0), self.duration)
                if self.currentTime >= self.duration - 0.1 {
                    self.isPlaying = false
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = false
                self.currentTime = self.duration
            }
        }
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            if observed.status == .failed {
                Task { @MainActor [weak self] in
                    self?.playbackFailed = true
                    self?.isPlaying = false
                }
            }
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        statusObservation?.invalidate()
    }

    func pause() { player.pause(); isPlaying = false }

    func togglePlayback() {
        guard !playbackFailed else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if currentTime >= duration - 0.1 {
                seek(to: 0)
            }
            start()
        }
    }

    func play(from seconds: TimeInterval) {
        guard !playbackFailed else { return }
        seek(to: seconds)
        start()
    }

    func nextRate() {
        rate = PlaybackRate.next(after: rate)
        if isPlaying { player.rate = rate }
    }

    private func start() {
        player.play()
        player.rate = rate
        isPlaying = true
    }

    func seek(to seconds: TimeInterval) {
        let clamped = min(max(seconds, 0), duration)
        currentTime = clamped
        player.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }
}

// MARK: - Menu actions

/// What the band's "more" menu can do beyond copying.
struct MeetingDetailMenuActions {
    var onExportMarkdown: (String) -> Void
    var onRevealAudio: (URL) -> Void
    var onRetry: (StoredMeeting) -> Void
    var onDelete: (StoredMeeting) -> Void
    /// PDF and plain-text exports; built from the stored transcription.
    var onExport: (MeetingExportFormat) -> Void = { _ in }
}

/// The band and the body of a meeting detail are siblings, and only the body is handed
/// the export, retry and delete callbacks. The body leaves them here, keyed by meeting,
/// so a `MeetingDetailToolbar` built without `menuActions` can still offer them.
@MainActor
final class MeetingDetailActionRelay: ObservableObject {
    static let shared = MeetingDetailActionRelay()
    @Published private(set) var actions: [UUID: MeetingDetailMenuActions] = [:]

    func register(_ actions: MeetingDetailMenuActions, for id: UUID) { self.actions[id] = actions }
    func unregister(_ id: UUID) { actions[id] = nil }
}

// MARK: - Band

/// The detail's head: back, title, play and the "more" menu; under them the Summary and
/// Transcript tabs, with a Copy that names the tab it copies.
///
///     MeetingDetailToolbar(content: detail, onBack: close, onCopyText: copy)
///     MeetingDetailToolbar(content: detail, onBack: close, onCopyText: copy, menuActions: actions)
struct MeetingDetailToolbar: View {
    let content: MeetingDetailContent
    let onBack: () -> Void
    let onCopyText: (String) -> Void
    /// Export, reveal, retry and delete for the "more" menu. When nil, the ones the
    /// visible `MeetingDetailView` registered are used.
    var menuActions: MeetingDetailMenuActions?
    /// The word beside the back arrow: where it leads.
    var backTitle: LocalizedStringKey = "Meetings"
    /// The page shown under the band; nil hides the controls that change it.
    private var brief: Binding<MeetingBriefState>?
    private var section: MeetingSection { brief?.wrappedValue.section ?? .notes }
    private var isChatting: Bool { brief?.wrappedValue.isChatting ?? false }
    private var showsTabs: Bool { brief?.wrappedValue.showsTabs(content) ?? false }

    @ObservedObject private var relay = MeetingDetailActionRelay.shared
    @State private var copied = false
    @State private var copyRevision = 0

    init(
        content: MeetingDetailContent,
        onBack: @escaping () -> Void,
        onCopyText: @escaping (String) -> Void,
        menuActions: MeetingDetailMenuActions? = nil,
        backTitle: LocalizedStringKey = "Meetings",
        brief: Binding<MeetingBriefState>? = nil
    ) {
        self.content = content
        self.onBack = onBack
        self.onCopyText = onCopyText
        self.menuActions = menuActions
        self.backTitle = backTitle
        self.brief = brief
    }

    private var tool: MeetingBriefTool? { brief?.wrappedValue.tool }

    private var title: String {
        if let tool { return tool.title }
        return isChatting ? String(localized: "Chat") : section == .details ? section.title : content.meeting.title
    }

    private var meta: String {
        guard !isChatting, tool == nil, section != .details else { return content.meeting.title }
        return DesktopFormat.dayGroup(content.meeting.startedAt, now: Date()) + " · " + HudFormat.stamp(content.meeting.duration)
    }

    private var hasAudio: Bool { FileManager.default.fileExists(atPath: content.audioURL.path) }

    var body: some View {
        VStack(spacing: 0) {
            head.frame(height: 53)
            if showsTabs, let brief {
                Group {
                    if brief.wrappedValue.find != nil, section == .transcript {
                        TranscriptFindField(find: brief.find).padding(.trailing, -6)
                    } else {
                        tabs(brief)
                    }
                }
                .frame(height: Self.tabsHeight, alignment: .top).transition(.hudFade)
            }
        }
        .driveRule()
        .hudMove(showsTabs)
        .animation(Hud.Motion.touch, value: copied)
        .task(id: copyRevision) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            copied = false
        }
    }

    /// The tab row with the space under it.
    static let tabsHeight: CGFloat = 42

    private var head: some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                HudIconButton(.chevronLeft, help: "Back to meetings", action: onBack)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).hud(.hero).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Text(verbatim: meta).hud(.meta).lineLimit(1)
                }
            }
            .padding(.leading, -8)

            Spacer(minLength: 8)

            // With the tabs on screen their Copy button says it.
            if copied, !showsTabs { NotchWord(.good, String(localized: "Copied")).transition(.hudFade) }
            if !isChatting, tool == nil {
                if let brief, hasAudio {
                    let playing = brief.wrappedValue.isPlaying
                    HudIconButton(playing ? .pause : .play, small: true, help: playing ? "Pause" : "Play audio") {
                        brief.wrappedValue.isPlaying.toggle()
                    }
                }
                MeetingDetailMoreMenu(content: content, onCopyText: copy, actions: menuActions ?? relay.actions[content.id],
                                      onShowDetails: section == .details ? nil : brief.map { brief in
                                          { brief.wrappedValue.section = .details }
                                      })
                // The dots end on the page's edge, not the button's box.
                .padding(.trailing, -(6 + Hud.Layout.glyphInset))
            }
        }
    }

    private func tabs(_ brief: Binding<MeetingBriefState>) -> some View {
        HStack(spacing: 8) {
            HudSegmented(items: [(MeetingSection.notes, String(localized: "Summary")), (.transcript, String(localized: "Transcript"))],
                         selection: brief.section) { tab in
                HudIcon(tab == .notes ? .queue : .transcript, size: 14)
                    .foregroundStyle(tab == section ? Hud.Ink.ink1 : Hud.Ink.ink3)
            }
            Spacer(minLength: 8)
            if section == .transcript, content.storedTranscription?.transcript.segments.isEmpty == false {
                HudIconButton(.search, small: true, help: "Find in transcript") { brief.wrappedValue.find = TranscriptFind() }
                    .hudShortcut("f", modifiers: .command)
            }
            if let text = section == .transcript ? content.transcriptText : content.summaryText {
                HudButton(copied ? "Copied" : section == .transcript ? "Copy transcript" : "Copy summary",
                          glyph: copied ? .check : .copy, kind: .ghost, size: .small) { copy(text) }
                    .padding(.trailing, -8)
            }
        }
    }

    private func copy(_ text: String) {
        onCopyText(text)
        copied = true
        copyRevision += 1
    }
}

/// The "more" menu. Every entry names what it acts on: Copy summary · Copy transcript —
/// the whole note as a file — the recording — Delete meeting.
///
///     MeetingDetailMoreMenu(content: detail, onCopyText: copy, actions: actions)
struct MeetingDetailMoreMenu: View {
    let content: MeetingDetailContent
    let onCopyText: (String) -> Void
    let actions: MeetingDetailMenuActions?
    var framed = false
    /// Recording details: speakers, audio, screenshots.
    var onShowDetails: (() -> Void)?

    var body: some View {
        Menu {
            if let summary = content.summaryText { Button("Copy summary") { onCopyText(summary) } }
            if let transcript = content.transcriptText { Button("Copy transcript") { onCopyText(transcript) } }
            if let actions, content.markdown != nil || content.storedTranscription != nil {
                Section(content.summaryText == nil ? "Transcript" : "Summary and transcript") {
                    if let markdown = content.markdown {
                        Button("Save as Markdown") { actions.onExportMarkdown(markdown) }
                    }
                    if content.storedTranscription != nil {
                        Button("Save as PDF") { actions.onExport(.pdf) }
                        Button("Save as plain text") { actions.onExport(.plainText) }
                    }
                }
            }
            Section("Recording") {
                if let onShowDetails { Button("Details", action: onShowDetails) }
                if let actions {
                    Button("Show audio in Finder") { actions.onRevealAudio(content.audioURL) }
                    if content.meeting.processingStatus != .processing {
                        Button("Retry processing") { actions.onRetry(content.meeting) }
                    }
                }
            }
            if let actions {
                Divider()
                Button("Delete meeting", role: .destructive) { actions.onDelete(content.meeting) }
            }
        } label: {
            HudIcon(.more, size: framed ? 14 : 16)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(HudButtonStyle(kind: framed ? .iconFramed : .icon, size: framed ? .small : .regular))
        .fixedSize()
        .help("Export and actions")
        .accessibilityLabel("Export and actions")
    }
}

/// A task on a meeting that takes the page while it lasts.
enum MeetingBriefTool: Equatable {
    case edit, timeline, speaker
    case screenshot(URL)

    var id: String {
        switch self {
        case .edit: "edit"
        case .timeline: "timeline"
        case .speaker: "speaker"
        case .screenshot(let url): "screenshot.\(url.lastPathComponent)"
        }
    }

    var title: String {
        switch self {
        case .edit: String(localized: "Edit recording")
        case .timeline: String(localized: "Pauses and interruptions")
        case .speaker: String(localized: "Rename speaker")
        case .screenshot: String(localized: "Screenshot")
        }
    }
}

/// Which page of a meeting the notch shows. The band and the page share it.
struct MeetingBriefState: Equatable {
    var section = MeetingSection.notes
    var isPlaying = false
    var isChatting = false
    var tool: MeetingBriefTool?
    /// Looking for words in the transcript; nil when the field is closed.
    var find: TranscriptFind?

    /// Summary and Transcript sit side by side; details, chat and tools are pages over them.
    func showsTabs(_ content: MeetingDetailContent) -> Bool {
        content.storedTranscription != nil && !isChatting && tool == nil && section != .details
    }
}

/// A meeting in the notch: what it came to, what was decided and what is left to do.
/// Speakers and audio have their own pages.
struct MeetingBrief: View {
    let summary: MeetingSummary
    let linkedTasks: [TaskItem]
    var importedIDs: Set<UUID> = []
    var isRewriting = false
    /// Plays the moment an item comes from; nil without audio.
    var onPlay: ((TimeInterval) -> Void)?
    let onAdd: (ActionItem) async -> Void
    @State private var adding = Set<UUID>()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isRewriting {
                NotchWord(.busy, String(localized: "Writing new notes…")).padding(.bottom, 10)
            }
            let overview = summary.overview.trimmingCharacters(in: .whitespacesAndNewlines)
            Text(verbatim: overview.isEmpty
                 ? String(localized: "The transcript doesn’t have enough content to summarize.") : overview)
                .hud(.read, overview.isEmpty ? Hud.Ink.ink3 : Hud.Ink.ink1)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !summary.decisions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Decisions").hud(.label, Hud.Ink.ink1).accessibilityAddTraits(.isHeader)
                    ForEach(Array(summary.decisions.enumerated()), id: \.offset) { _, decision in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(verbatim: "•").foregroundStyle(Hud.Ink.ink3).accessibilityHidden(true)
                            Text(verbatim: decision).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        .hud(.read)
                    }
                }
                .padding(.top, 22)
            }
            if !summary.actionItems.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tasks").hud(.label, Hud.Ink.ink1).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                    ForEach(summary.actionItems) { item in
                        row(item).driveRule(item.id != summary.actionItems.last?.id)
                    }
                }
                .padding(.top, 22)
            }
        }
    }

    @ViewBuilder private func row(_ item: ActionItem) -> some View {
        if let task = linkedTasks.first(where: { $0.sourceActionID == item.id }) {
            TaskRowView(task: task, now: Date(), compact: true, showSource: false)
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.title).hud(.body).lineLimit(2)
                    source(item)
                }
                .padding(.vertical, 8)
                Spacer(minLength: 0)
                if importedIDs.contains(item.id) {
                    NotchWord(.good, String(localized: "In Tasks"))
                } else {
                    HudButton("Add to Tasks", glyph: .plus, kind: .ghost, size: .small) {
                        guard adding.insert(item.id).inserted else { return }
                        Task { await onAdd(item); adding.remove(item.id) }
                    }
                    .disabled(adding.contains(item.id)).padding(.trailing, -8)
                }
            }
            .frame(minHeight: 43)
        }
    }

    /// Who, by when, and the moment it was said. Nothing when the meeting named none.
    @ViewBuilder private func source(_ item: ActionItem) -> some View {
        let known = item.dueDate != nil || item.assignee?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let time = onPlay == nil ? nil : item.sourceTime
        if known || time != nil {
            HStack(spacing: 8) {
                if let time, let onPlay {
                    Button { onPlay(time) } label: {
                        HStack(spacing: 4) {
                            HudIcon(.play, size: 12)
                            Text(verbatim: TranscriptTextFormatter.timestamp(time)).monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Play from here")
                    .accessibilityLabel("Play from \(TranscriptTextFormatter.timestamp(time))")
                }
                if known { Text(verbatim: MeetingForYouSection.meta(item)).lineLimit(1) }
            }
            .hud(.meta)
        }
    }
}

/// The question at the foot of a meeting in the notch. Sending opens the chat with the
/// answer on its way.
struct MeetingQuestionField: View {
    let meetingID: UUID
    let model: AgentWorkspaceModel
    let onOpenChat: () -> Void
    @State private var question = ""
    @FocusState private var focused: Bool

    private var isEmpty: Bool { question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpenChat) { HudIcon(.agent, size: 16).foregroundStyle(Hud.Ink.signal).frame(width: 32, height: 32) }
                .buttonStyle(.plain).help("Open the chat").accessibilityLabel("Open the chat")
            TextField("", text: $question, prompt: Text("Ask about this meeting…").foregroundStyle(Hud.Ink.ink3))
                .textFieldStyle(.plain).hud(.body).focused($focused).onSubmit(send)
                .accessibilityLabel("Ask about this meeting")
            Button(action: send) {
                HudIcon(.arrowUp, size: 16).foregroundStyle(Color(hud: 0x131415)).frame(width: 32, height: 32)
                    .background(Color(hud: 0xF5F5F6), in: Circle())
            }
            .buttonStyle(.plain).help("Ask").accessibilityLabel("Ask")
        }
        .padding(.leading, 6).padding(.trailing, 4).frame(height: 40)
        .background(focused ? Hud.Ink.hover : Hud.Ink.field, in: Capsule())
    }

    private func send() {
        guard !isEmpty else { return focused = true }
        let text = question
        question = ""
        onOpenChat()
        Task {
            await model.prepareComposer(for: meetingID)
            guard let chat = model.currentChat(for: meetingID) else { return }
            model.drafts[chat.id] = text
            model.send(in: chat.id)
        }
    }
}

// MARK: - Detail

/// The meeting detail inside the open notch (`tpl-detail` + `tpl-detail-body`): title and
/// meta, the player, talk time, then Summary · Decided · For you · Transcript — or one
/// line saying why there is no transcript yet.
struct MeetingDetailView: View {
    let content: MeetingDetailContent
    let onCopyText: (String) -> Void
    let onExportMarkdown: (String) -> Void
    let onExport: (MeetingExportFormat) -> Void
    let onRevealAudio: (URL) -> Void
    let onRetry: (StoredMeeting) -> Void
    let onDelete: (StoredMeeting) -> Void

    let analysisActions: MeetingAnalysisActions
    let isProcessing: Bool
    let importedActionIDs: Set<UUID>
    let linkedTasks: [TaskItem]
    /// Title and meta above the player. The desktop prints its own header.
    let showsHeader: Bool

    @State private var savedCombined = false
    @State private var editingSpeakerID: String?
    @State private var editingSpeakerName = ""
    @State private var analysisFailure: String?
    @State private var savingSpeaker = false
    @State private var hoveredSegment: AnyHashable?
    @Namespace private var segmentGlide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // StateObject ensures AVPlayer is created once per view identity, never on parent redraws.
    @Environment(\.crenelActions) private var controls
    private var externalState: Binding<MeetingBriefState>?
    @State private var localState = MeetingBriefState()
    private var state: Binding<MeetingBriefState> { externalState ?? $localState }
    private var section: MeetingSection { state.wrappedValue.section }
    private var showChat: Bool { state.wrappedValue.isChatting }
    @State private var showPlayer = false
    @StateObject private var player: MeetingAudioPlayer
    @State private var hasAudio: Bool
    @Environment(\.notchScroller) private var scroller

    init(
        content: MeetingDetailContent,
        brief: Binding<MeetingBriefState>? = nil,
        onCopyText: @escaping (String) -> Void,
        onExportMarkdown: @escaping (String) -> Void,
        onExport: @escaping (MeetingExportFormat) -> Void = { _ in },
        onRevealAudio: @escaping (URL) -> Void,
        onRetry: @escaping (StoredMeeting) -> Void,
        onDelete: @escaping (StoredMeeting) -> Void,
        analysisActions: MeetingAnalysisActions = MeetingAnalysisActions(),
        isProcessing: Bool = false,
        importedActionIDs: Set<UUID> = [],
        linkedTasks: [TaskItem] = [],
        showsHeader: Bool = true,
        startAt: TimeInterval = 0
    ) {
        self.content = content
        self.onCopyText = onCopyText
        self.onExportMarkdown = onExportMarkdown
        self.onExport = onExport
        self.onRevealAudio = onRevealAudio
        self.onRetry = onRetry
        self.onDelete = onDelete
        self.analysisActions = analysisActions
        self.isProcessing = isProcessing
        self.importedActionIDs = importedActionIDs
        self.linkedTasks = linkedTasks
        self.showsHeader = showsHeader
        self.externalState = brief
        let audioURL = content.audioURL
        let duration = content.meeting.duration
        _player = StateObject(wrappedValue: {
            let player = MeetingAudioPlayer(url: audioURL, duration: duration)
            // Opens with the needle at a moment (an action item's source), without playing.
            if startAt > 0 { player.seek(to: startAt) }
            return player
        }())
        _hasAudio = State(initialValue: FileManager.default.fileExists(atPath: audioURL.path))
    }

    var body: some View {
        // Rows stay direct children of the scroll view's LazyVStack: a nested stack
        // would turn the whole transcript into one eager child.
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            // The player stays on screen while the transcript moves under it.
            Section {
                if let tool = state.wrappedValue.tool {
                    toolPage(tool).padding(.horizontal, Hud.Layout.rowPad).padding(.top, 6)
                } else if showChat, let model = controls.meetingChat {
                    DriveChat(model: model, meeting: content.meeting)
                        .frame(height: 365).clipShape(.rect(cornerRadius: 14))
                } else {
                    if !hasAudio {
                        HStack(spacing: 10) {
                            HudIcon(.waveform, size: 14).foregroundStyle(Hud.Ink.ink3)
                            Text(content.storedTranscription == nil ? "The audio file is missing" : "Audio deleted after the transcript was saved")
                                .hudTrimmed(.meta, Hud.Ink.ink3)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Hud.Layout.rowPad)
                        .padding(.vertical, 8)
                    }

                    if section == .details {
                        MeetingDetailHeader(meeting: content.meeting, transcript: content.storedTranscription?.transcript)
                            .padding(.top, 16)
                        RecordingTools(meeting: content.meeting, actions: analysisActions, isProcessing: isProcessing,
                                   hasAudio: hasAudio,
                                   onSeek: play, onOpen: { savedCombined = false; state.wrappedValue.tool = $0 }, savedCombined: savedCombined)
                        .padding(.horizontal, Hud.Layout.rowPad)
                        .padding(.top, Hud.Layout.block)

                        screenshots(content.meeting.screenshots ?? [])
                    }
                    if let stored = content.storedTranscription {
                        let transcript = stored.transcript
                        if section == .details && !transcript.segments.isEmpty {
                            MeetingTalkTimeBar(talk: MeetingTalkTime(transcript: transcript), isDisabled: isProcessing || savingSpeaker) { speaker in
                                editingSpeakerID = speaker.id
                                editingSpeakerName = speaker.storedName ?? ""
                                analysisFailure = nil
                                state.wrappedValue.tool = .speaker
                            }
                            .padding(.top, Hud.Layout.block)
                        }

                        if let analysisFailure, editingSpeakerID == nil {
                            HStack(spacing: 12) {
                                HudStatusShape(.err).frame(width: 13)
                                Text(analysisFailure).hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, Hud.Layout.rowPad)
                            .padding(.top, Hud.Layout.block)
                            .transition(.hudFade)
                        }

                        if section == .notes {
                            notes(stored)
                        } else if section == .transcript {
                            if transcript.segments.isEmpty {
                                screenshots(content.meeting.screenshots ?? [])
                                Text(transcript.text)
                                    .hud(.read)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .hudTrim(.read)
                                    .padding(.horizontal, Hud.Layout.rowPad)
                            } else {
                                let selectable = TranscriptPresentationPolicy.allowsInlineTextSelection(segmentCount: transcript.segments.count)
                                let placed = MeetingMarkdownFormatter.placement(of: content.meeting.screenshots ?? [], in: transcript.segments)
                                ForEach(Array(transcript.segments.enumerated()), id: \.element.id) { index, segment in
                                    MeetingTranscriptRow(
                                        segment: segment,
                                        mark: TranscriptLineMark(id: segment.id, spoken: spokenLine, find: state.wrappedValue.find),
                                        allowsInlineTextSelection: selectable,
                                        onPlay: { play(segment.startTime) },
                                        onCopy: { onCopyText(segment.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                                    )
                                    .equatable()
                                    .hudGlide(segment.id, hovered: $hoveredSegment, in: segmentGlide)
                                    if let shots = placed[index] { screenshots(shots) }
                                }
                            }
                        }
                    } else {
                        MeetingTranscriptStateConsole(state: MeetingTranscriptState(content.meeting.processingStatus), hasAudio: hasAudio) {
                            onRetry(content.meeting)
                        }
                        .padding(.top, Hud.Layout.section)
                    }
                }
            } header: {
                if hasAudio, showPlayer, !showChat, state.wrappedValue.tool == nil {
                    MeetingPlayerView(player: player, audioURL: content.audioURL)
                        .padding(.bottom, 8)
                        .background(Hud.Ink.canvas)
                }
            }
        }
        .scrollTargetLayout()
        .onAppear {
            scroller?.lines = segments.map(\.id)
            MeetingDetailActionRelay.shared.register(menuActions, for: content.id)
        }
        .onDisappear {
            player.pause()
            scroller?.spoken = nil
            MeetingDetailActionRelay.shared.unregister(content.id)
        }
        .onChange(of: segments.map(\.id)) { _, lines in scroller?.lines = lines }
        .onChange(of: spokenLine) { old, new in
            scroller?.spoken = player.isPlaying ? new : nil
            guard showsTranscript, let new, let scroller, TranscriptFollow.moves(from: old, visible: scroller.visible) else { return }
            show(new)
        }
        .onChange(of: state.wrappedValue.find?.query) { _, query in
            guard query != nil else { return }
            state.wrappedValue.find?.update(in: segments, from: scroller?.top)
        }
        .onChange(of: state.wrappedValue.find?.current) { _, line in if let line { show(line) } }
        .onChange(of: showsTranscript) { _, shows in if !shows { state.wrappedValue.find = nil } }
        // The band's play button and the player keep each other's state.
        .onChange(of: state.wrappedValue.isPlaying) { _, playing in
            guard hasAudio, playing != player.isPlaying else { return }
            if playing { showPlayer = true }
            player.togglePlayback()
        }
        .onChange(of: player.isPlaying) { _, playing in
            state.wrappedValue.isPlaying = playing
            scroller?.spoken = playing ? spokenLine : nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .desktopDidClose)) { _ in player.pause() }
        .hudMove(showPlayer)
        .hudMove(hasAudio)
        .onChange(of: state.wrappedValue.tool) { _, tool in
            if tool != .speaker { editingSpeakerID = nil }
        }
    }

    @ViewBuilder private func toolPage(_ tool: MeetingBriefTool) -> some View {
        switch tool {
        case .edit:
            RecordingEditor(meeting: content.meeting, actions: analysisActions, hasAudio: hasAudio,
                            onCancel: { state.wrappedValue.tool = nil }, saved: { savedCombined = $0; state.wrappedValue.tool = nil })
        case .timeline:
            RecordingIntervalList(intervals: content.meeting.intervals ?? [], hasAudio: hasAudio) { start in
                state.wrappedValue.tool = nil
                play(start)
            }
        case .speaker:
            MeetingRenameSpeakerSheet(
                name: $editingSpeakerName,
                isSaving: savingSpeaker,
                message: analysisFailure,
                isDisabled: isProcessing,
                quote: speakerQuote,
                suggestions: guests,
                onCancel: { state.wrappedValue.tool = nil },
                onSave: saveSpeakerName
            )
        case .screenshot(let url):
            NotchScreenshot(url: url)
        }
    }

    /// Who is being renamed: the name so far and the first thing they said.
    private var speakerQuote: SpeakerQuote? {
        editingSpeakerID.flatMap { SpeakerQuote(speakerID: $0, in: content.storedTranscription?.transcript) }
    }

    private var guests: [String] {
        guard let transcript = content.storedTranscription?.transcript else { return [] }
        let invited = content.meeting.sourceMeeting?.attendees ?? []
        return MeetingSpeakers.unusedGuests(MeetingSpeakers.list(in: transcript, invited: invited), invited: invited)
    }

    private var segments: [TranscriptSegment] { content.storedTranscription?.transcript.segments ?? [] }
    private var showsTranscript: Bool { section == .transcript && !showChat && state.wrappedValue.tool == nil }
    /// Where the audio stands, once it has been started.
    private var spokenLine: UUID? { showPlayer ? TranscriptFollow.line(at: player.currentTime, in: segments) : nil }

    private func show(_ line: UUID) {
        withAnimation(reduceMotion ? nil : Hud.Motion.move) { scroller?.scrollTo(line, .center) }
    }

    private func play(_ offset: TimeInterval) {
        guard hasAudio else { return }
        showPlayer = true
        player.play(from: offset)
    }

    private func screenshots(_ shots: [MeetingScreenshot]) -> some View {
        DriveScreenshots(shots: shots, meetingID: content.id, folder: content.audioURL.deletingLastPathComponent(),
                         onPreview: { state.wrappedValue.tool = .screenshot($0) }) {
            state.wrappedValue.isChatting = true
        }
    }

    private var menuActions: MeetingDetailMenuActions {
        MeetingDetailMenuActions(
            onExportMarkdown: onExportMarkdown,
            onRevealAudio: onRevealAudio,
            onRetry: onRetry,
            onDelete: onDelete,
            onExport: onExport
        )
    }

    // MARK: Notes

    /// The last notes section → "Transcript": 28 visible; For you rows carry their own 10.
    static func sectionGap(after stored: StoredTranscription) -> CGFloat {
        let endsWithRows = stored.summaryFailure == nil && stored.summary?.actionItems.isEmpty == false
        return endsWithRows ? HudRowKind.icon.sectionGap : Hud.Layout.section
    }

    /// Summary, Decided and For you — or, without notes, the reason and the way out.
    @ViewBuilder
    private func notes(_ stored: StoredTranscription) -> some View {
        if let summary = stored.summary, stored.summaryFailure == nil {
            MeetingBrief(summary: summary, linkedTasks: linkedTasks, importedIDs: importedActionIDs,
                         isRewriting: isProcessing, onPlay: hasAudio ? { play($0) } : nil, onAdd: addToTasks)
                .padding(.horizontal, Hud.Layout.rowPad).padding(.top, 14)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                MeetingNotesMissingConsole(
                    failure: stored.summaryFailure,
                    onRewrite: { onRetry(content.meeting) },
                    isRewriting: isProcessing
                )
                .padding(.top, Hud.Layout.section)
                MeetingSummarySection(
                    overview: nil,
                    placeholder: MeetingNotesMissingConsole.remainder(stored.summaryFailure),
                    isRewriting: isProcessing
                )
                .padding(.top, Hud.Layout.section)
            }
        }
    }

    // MARK: Actions

    private func addToTasks(_ item: ActionItem) async {
        record(await analysisActions.importAction(content.id, item))
    }

    private func saveSpeakerName() {
        guard let speakerID = editingSpeakerID else { return }
        savingSpeaker = true
        Task {
            let result = await analysisActions.renameSpeaker(content.id, speakerID, editingSpeakerName)
            record(result)
            savingSpeaker = false
            if case .succeeded = result { state.wrappedValue.tool = nil }
        }
    }

    /// Success is visible where it happened (the lamp, the new name); only failures
    /// are spelled out.
    private func record(_ result: SettingsActionResult) {
        withAnimation(Hud.Motion.touch) {
            switch result {
            case .succeeded: analysisFailure = nil
            case .failed(let message): analysisFailure = message
            }
        }
    }
}

/// One screenshot across the page.
private struct NotchScreenshot: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if let image = image ?? AgentImageCache.cached(url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: Hud.Layout.slabRadius))
            } else {
                HudSpinner().frame(maxWidth: .infinity, minHeight: 200)
            }
            HudButton("Show in Finder", kind: .ghost) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .padding(.trailing, -12)
        }
        .task(id: url) { image = await AgentImageCache.thumbnail(url, maxPixels: 1_600) }
    }
}

#Preview("Meeting detail") {
    let meeting = StoredMeeting(
        id: UUID(),
        title: "Product sync / transcription",
        startedAt: Date().addingTimeInterval(-2_148),
        endedAt: Date(),
        sourceMeeting: nil,
        audioFileName: "preview.m4a",
        processingStatus: .completed
    )
    let transcript = Transcript(
        text: "",
        languageCode: "en",
        segments: [
            TranscriptSegment(
                speakerID: "speaker_0",
                speakerName: "Alex",
                startTime: 12,
                endTime: 29,
                text: "Let’s use the meeting detail inside the notch as the main results surface."
            ),
            TranscriptSegment(
                speakerID: "speaker_1",
                speakerName: "Deniz",
                startTime: 31,
                endTime: 48,
                text: "Keep the transcript and Markdown copy actions in the top row."
            )
        ]
    )
    let content = MeetingDetailContent(
        meeting: meeting,
        storedTranscription: StoredTranscription(
            transcript: transcript,
            summary: MeetingSummary(
                overview: "Meeting results are read inside the notch without opening a separate window.",
                decisions: ["The detail panel stays at the same width as every notch screen."],
                actionItems: [ActionItem(title: "Check the dark and light appearance matrix.")]
            )
        ),
        markdown: "# Product sync",
        audioURL: URL(fileURLWithPath: "/tmp/crenel-preview.m4a")
    )

    VStack(spacing: 8) {
        MeetingDetailToolbar(content: content, onBack: {}, onCopyText: { _ in })
        ScrollView {
            MeetingDetailView(
                content: content,
                onCopyText: { _ in },
                onExportMarkdown: { _ in },
                onRevealAudio: { _ in },
                onRetry: { _ in },
                onDelete: { _ in }
            )
        }
        .scrollIndicators(.hidden)
    }
    .padding(.horizontal, Hud.Notch.openInset)
    .padding(.bottom, Hud.Notch.openBottom)
    .frame(width: Hud.Notch.openWidth, height: 600)
    .background(Color.black)
    .environment(\.colorScheme, .dark)
}
