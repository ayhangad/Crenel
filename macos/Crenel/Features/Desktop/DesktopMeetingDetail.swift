@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Playback

/// Plays a recording for the desktop sheet, with a speed control.
@MainActor
final class DesktopAudioPlayer: ObservableObject {
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var rate: Float = 1

    let duration: TimeInterval
    private let player: AVPlayer
    private var timeObserver: Any?

    init(url: URL, duration: TimeInterval) {
        self.duration = max(duration, 0.1)
        player = AVPlayer(url: url)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentTime = min(max(time.seconds, 0), self.duration)
                if self.currentTime >= self.duration - 0.1 { self.isPlaying = false }
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
    }

    func pause() { player.pause(); isPlaying = false }

    func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            if currentTime >= duration - 0.1 { seek(to: 0) }
            start()
        }
    }

    func play(from seconds: TimeInterval) {
        seek(to: seconds)
        start()
    }

    func seek(to seconds: TimeInterval) {
        let clamped = min(max(seconds, 0), duration)
        currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func nextRate() {
        rate = PlaybackRate.next(after: rate)
        if isPlaying { player.rate = rate }
    }

    var rateLabel: String { PlaybackRate.label(rate) }

    private func start() {
        player.play()
        player.rate = rate
        isPlaying = true
    }
}

/// The transcript lines on screen. A class, so scrolling never redraws the page.
private final class DesktopTranscriptLines {
    var visible: Set<UUID> = []
}

// MARK: - Waveform

/// Peak levels of an audio file, read off the main thread.
enum DesktopWaveform {
    enum Failure: Error { case noAudio, unreadable }

    @MainActor private static var cache: [URL: [Double]] = [:]

    /// 0…1 peaks for the whole file, or `nil` when the audio can't be read.
    @MainActor
    static func peaks(for url: URL, buckets: Int = 240) async -> [Double]? {
        if let cached = cache[url] { return cached }
        let task = Task.detached(priority: .utility) { try? await read(url, buckets: buckets) }
        let peaks = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard let peaks else { return nil }
        if cache.count >= 12 { cache.removeAll() }
        cache[url] = peaks
        return peaks
    }

    static func read(_ url: URL, buckets: Int) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Failure.noAudio }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, buckets > 0 else { throw Failure.unreadable }
        let sampleRate = 8_000.0
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failure.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw Failure.unreadable }

        let total = max(1, Int(duration * sampleRate))
        var peaks = [Int16](repeating: 0, count: buckets)
        var position = 0
        var scratch = [Int16]()
        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Int16>.size
            guard count > 0 else { continue }
            if scratch.count < count { scratch = [Int16](repeating: 0, count: count) }
            let status = scratch.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Int16>.size, destination: bytes.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            scratch.withUnsafeBufferPointer { samples in
                for offset in 0..<count {
                    let bucket = min(buckets - 1, (position + offset) * buckets / total)
                    let sample = samples[offset]
                    let magnitude = sample == .min ? Int16.max : abs(sample)
                    if magnitude > peaks[bucket] { peaks[bucket] = magnitude }
                }
            }
            position += count
        }
        guard reader.status == .completed, position > 0 else { throw Failure.unreadable }
        let loudest = Double(peaks.max() ?? 0)
        guard loudest > 0 else { return [Double](repeating: 0, count: buckets) }
        // Square root lifts quiet speech so the shape of the call stays readable.
        return peaks.map { (Double($0) / loudest).squareRoot() }
    }

    /// Fits the stored peaks to the number of bars that fit the well.
    static func resample(_ peaks: [Double], to count: Int) -> [Double] {
        guard count > 0, !peaks.isEmpty else { return [] }
        return (0..<count).map { index in
            let start = index * peaks.count / count
            let end = max(start + 1, (index + 1) * peaks.count / count)
            return peaks[start..<min(end, peaks.count)].max() ?? 0
        }
    }
}

// MARK: - Detail

/// The meeting sheet (`tpl-ddetail`): title and chips, the player well, notes on the
/// left, and a rail with what you owe, who talked and where it came from.
struct DesktopMeetingDetail: View {
    let content: MeetingDetailContent
    let actions: DesktopActions
    let isProcessing: Bool
    let importedActionIDs: Set<UUID>
    let openSettings: (SettingsCategory) -> Void
    /// The stored meeting changed (a speaker was renamed); the page reloads it.
    let onChanged: () -> Void

    let onBack: () -> Void
    @Environment(\.crenelActions) private var controls
    @Binding private var section: MeetingSection
    @Binding private var moment: DesktopMoment?
    /// Closed until it is asked for, then as it was left.
    @AppStorage("meetingChatOpen") private var showChat = false
    @State private var showPlayer = false
    @StateObject private var player: DesktopAudioPlayer
    @State private var copied = false
    @State private var editingSpeakerID: String?
    @State private var editingSpeakerName = ""
    @State private var confirmingRetranscription = false
    @State private var savingSpeaker = false
    @State private var message: String?
    @State private var messageFailed = false
    @State private var importing = Set<UUID>()
    @State private var hoveredSegment: AnyHashable?
    /// Looking for words in the transcript; nil when the field is closed.
    @State private var find: TranscriptFind?
    @State private var lines = DesktopTranscriptLines()
    @State private var hasAudio = true
    @State private var audioFileBytes: Int64?
    @FocusState private var speakerFieldFocused: Bool
    @Namespace private var transcriptSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState

    static let inlineSelectionLimit = 80

    init(content: MeetingDetailContent, actions: DesktopActions, isProcessing: Bool, importedActionIDs: Set<UUID>,
         openSettings: @escaping (SettingsCategory) -> Void, onChanged: @escaping () -> Void, onBack: @escaping () -> Void = {}, section: Binding<MeetingSection>,
         moment: Binding<DesktopMoment?> = .constant(nil)) {
        _section = section
        _moment = moment
        self.onBack = onBack
        self.content = content
        self.actions = actions
        self.isProcessing = isProcessing
        self.importedActionIDs = importedActionIDs
        self.openSettings = openSettings
        self.onChanged = onChanged
        _player = StateObject(wrappedValue: DesktopAudioPlayer(url: content.audioURL, duration: content.meeting.duration))
    }

    private var meeting: StoredMeeting { content.meeting }
    private var stored: StoredTranscription? { content.storedTranscription }
    private var summary: MeetingSummary? { stored?.summary }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                header
                HStack {
                    HudSegmented(items: MeetingSection.choices, selection: $section)
                    Spacer()
                    if section == .transcript, !segments.isEmpty {
                        if find != nil {
                            TranscriptFindField(find: $find).frame(width: 340).transition(.hudFade)
                        } else {
                            HudIconButton(.search, help: "Find in transcript") { find = TranscriptFind() }
                                .keyboardShortcut("f", modifiers: .command)
                        }
                    }
                    if hasAudio && !showPlayer {
                        HudButton("Play audio", glyph: .play, kind: .ghost) {
                            showPlayer = true
                            player.togglePlayback()
                        }
                        .padding(.trailing, -12)
                    } else if showPlayer && hasAudio {
                        HudIconButton(.close, help: "Close player") {
                            player.pause()
                            showPlayer = false
                        }
                    }
                }.padding(.bottom, 12).driveRule()
                if showPlayer && hasAudio {
                    DesktopPlayerWell(player: player, audioURL: content.audioURL,
                                      lane: stored.map { DesktopStats.lane($0.transcript, duration: meeting.duration) } ?? [])
                }
                ScrollViewReader { scroll in HudPages(id: section) { ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        switch section {
                        case .notes: notes
                        case .transcript:
                            if let stored { transcript(stored.transcript) } else { pendingRow }
                        case .details:
                            rail
                            RecordingTools(meeting: meeting, actions: actions.analysis, isProcessing: isProcessing,
                                           hasAudio: hasAudio, onChanged: onChanged, onSeek: play)
                            screenshots(meeting.screenshots ?? [])
                        }
                    }.padding(.vertical, 10).scrollTargetLayout()
                }.scrollIndicators(.never)
                .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.2) { ids in
                    if !ids.isEmpty { lines.visible = Set(ids) }
                } }
                .task(id: moment) { await showMoment(scroll) }
                .onChange(of: spokenLine) { old, new in
                    guard section == .transcript, let new, TranscriptFollow.moves(from: old, visible: lines.visible) else { return }
                    show(new, scroll)
                }
                .onChange(of: find?.query) { _, query in
                    guard query != nil else { return }
                    find?.update(in: segments, from: segments.first { lines.visible.contains($0.id) }?.id)
                }
                .onChange(of: find?.current) { _, line in if let line { show(line, scroll) } }
                .onChange(of: section) { _, section in if section != .transcript { find = nil } }
                }
            }
            .padding(.top, 20).padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showChat, stored != nil, let model = controls.meetingChat {
                Rectangle().fill(Hud.Layer.ring).frame(width: 1)
                DriveChat(model: model, meeting: meeting) { showChat = false }
                    .frame(width: 336)
                    .transition(.hudFade)
            }
        }
        .alert("Transcribe this meeting again?", isPresented: $confirmingRetranscription) {
            Button("Cancel", role: .cancel) {}
            Button("Transcribe again") { actions.retranscribe(meeting) }
        } message: {
            Text("Crenel will use the voice provider and language in Settings. The new transcript replaces the current transcript, speaker edits and notes.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .driveChatRequested)) { note in
            if note.object as? UUID == meeting.id { showChat = true }
        }
        .onDisappear { player.pause() }
        .onReceive(NotificationCenter.default.publisher(for: .desktopDidClose)) { _ in player.pause() }
        .sheet(isPresented: Binding(get: { editingSpeakerID != nil }, set: { if !$0 { editingSpeakerID = nil } })) { renameSheet }
        .task(id: content.audioURL) {
            let url = content.audioURL
            let result = await Task.detached(priority: .utility) { () -> (exists: Bool, bytes: Int64?) in
                let exists = FileManager.default.fileExists(atPath: url.path)
                guard exists else { return (false, nil) }
                let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64
                return (true, bytes)
            }.value
            guard !Task.isCancelled else { return }
            hasAudio = result.exists
            audioFileBytes = result.bytes
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
        .hudMove(message)
        .hudMove(showChat)
        .hudMove(showPlayer && hasAudio)
    }

    // MARK: Header

    private func play(_ offset: TimeInterval) {
        guard hasAudio else { return }
        showPlayer = true
        player.play(from: offset)
    }

    private var segments: [TranscriptSegment] { stored?.transcript.segments ?? [] }
    /// Where the audio stands, once it has been started.
    private var spokenLine: UUID? { showPlayer ? TranscriptFollow.line(at: player.currentTime, in: segments) : nil }

    private func show(_ line: UUID, _ scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : Hud.Motion.move) { scroll.scrollTo(line, anchor: .center) }
    }

    /// Scrolls to the line an answer came from and marks it.
    private func showMoment(_ scroll: ScrollViewProxy) async {
        guard let moment, moment.meetingID == meeting.id, section == .transcript, let segments = stored?.transcript.segments else { return }
        let line = segments.last { $0.startTime <= moment.time + 0.05 } ?? segments.first
        // The list lays its rows out first.
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled, let line else { return }
        withAnimation(reduceMotion ? nil : Hud.Motion.move) {
            scroll.scrollTo(line.id, anchor: .center)
            hoveredSegment = line.id
        }
        player.seek(to: moment.time)
        self.moment = nil
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HudIconButton(.chevronLeft, help: "Back to meetings", action: onBack)
                Text(meeting.title).font(.system(size: 21, weight: .semibold)).lineLimit(1).help(meeting.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !showChat, stored != nil {
                    HudIconButton(.agent, help: "Open meeting chat") { showChat = true }
                }
                HudIconButton(copied ? .check : .copy, help: section == .transcript ? "Copy transcript" : "Copy notes") {
                    let text = section == .transcript ? stored.map { TranscriptTextFormatter.plainText($0.transcript) } : notesText
                    if let text { actions.copyText(text); copied = true }
                }.disabled(notesText == nil).keyboardShortcut("c", modifiers: [.command, .shift])
                moreMenu
            }
            HStack(spacing: 8) {
                HudIcon(.calendar, size: 14)
                Text(dateChip)
                HudIcon(.clock, size: 14)
                Text(DesktopFormat.minutes(meeting.duration))
                if let people { HudIcon(.people, size: 14); Text(people) }
            }.hud(.meta).lineLimit(1)
        }
    }

    private var dateChip: String {
        let day = Calendar.current.isDateInToday(meeting.startedAt) ? "Today"
            : (Calendar.current.isDateInYesterday(meeting.startedAt) ? "Yesterday" : DesktopFormat.format(meeting.startedAt, "EEE d MMM"))
        return "\(day) \(DesktopFormat.clock(meeting.startedAt))"
    }

    /// Who was invited, from the calendar ("Deniz, Ece, you"); else who spoke.
    private var people: String? {
        if let invited = meeting.sourceMeeting.flatMap({ MeetingPeopleFormatter.withYou($0.attendees) }) { return invited }
        return speakers.isEmpty ? nil : speakers.prefix(4).joined(separator: ", ")
    }

    private var speakers: [String] {
        var seen = Set<String>()
        return (stored?.transcript.segments ?? []).compactMap { segment in
            let name = DesktopFormat.speakerName(segment)
            return seen.insert(name).inserted ? name : nil
        }
    }

    private var notesText: String? {
        if let summary { return MeetingMarkdownFormatter.notes(summary) }
        if let markdown = content.markdown { return markdown }
        return stored.map { TranscriptTextFormatter.plainText($0.transcript) }
    }

    private var canRetry: Bool {
        meeting.processingStatus == .failed || meeting.processingStatus == .recorded
    }

    private var moreMenu: some View {
        Menu {
            if let stored {
                Button("Open in Agent window") { actions.continueInAgent(meeting) }
                Button("Copy transcript") { actions.copyText(TranscriptTextFormatter.plainText(stored.transcript)) }
            }
            if let markdown = content.markdown {
                Button("Save as Markdown") { actions.exportMarkdown(markdown, meeting) }
            }
            if let stored {
                Button("Save as PDF") { actions.exportMeeting(.pdf, meeting, stored) }
                Button("Save as plain text") { actions.exportMeeting(.plainText, meeting, stored) }
            }
            if hasAudio {
                Button("Show audio in Finder") { actions.revealAudio(content.audioURL) }
            } else {
                Button("Show meeting folder in Finder") { actions.revealAudio(content.audioURL.deletingLastPathComponent()) }
            }
            if stored != nil, hasAudio {
                Button("Transcribe again…") { confirmingRetranscription = true }
                    .disabled(isProcessing || savingSpeaker)
            }
            if canRetry {
                Button("Retry processing") { actions.retryProcessing(meeting) }
            }
            Divider()
            Button("Delete meeting", role: .destructive) { actions.deleteMeeting(meeting) }
        } label: {
            HudIcon(.more, size: 14)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(HudButtonStyle(kind: .icon))
        .fixedSize()
        .help("More")
        .accessibilityLabel("More actions")
    }

    @ViewBuilder private var notes: some View {
        if let stored {
            if let failure = stored.summaryFailure {
                Text(failure).hud(.meta, Hud.Ink.signal)
                HudButton("AI settings") { openSettings(.ai) }
            }
            summaryHeader(stored).padding(.horizontal, -10)
            if let summary {
                Text(summary.overview.isEmpty ? "The transcript doesn’t have enough content to summarize." : summary.overview)
                    .hud(.read).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let summary {
                if !summary.decisions.isEmpty {
                    Text("Decisions").hud(.title).padding(.top, 10)
                    ForEach(Array(summary.decisions.enumerated()), id: \.offset) { _, decision in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("•")
                            Text(decision).hud(.read).textSelection(.enabled)
                        }
                    }
                }
                if !summary.actionItems.isEmpty { forYou(summary.actionItems).padding(.top, 10) }
            }
        } else { pendingRow }
    }

    private func screenshots(_ shots: [MeetingScreenshot]) -> some View {
        DriveScreenshots(shots: shots, meetingID: meeting.id, folder: content.audioURL.deletingLastPathComponent()) {
            showChat = true
        }
    }

    private func summaryHeader(_ stored: StoredTranscription) -> some View {
        HStack {
            Text("Summary").hud(.title)
            Spacer()
            HStack(spacing: 8) {
                if isProcessing { HudBusy() }
                Button { actions.retryProcessing(meeting) } label: {
                    HudButtonLabel(stored.summary == nil ? "Write notes" : "Rewrite", glyph: .ai)
                }
                .buttonStyle(HudButtonStyle(kind: .secondary, size: .mini))
                .disabled(isProcessing || savingSpeaker)
                .help("Write the notes again")
            }
            .desktopInline()
        }.padding(.horizontal, 10)
    }

    @ViewBuilder private func transcript(_ transcript: Transcript) -> some View {
        if transcript.segments.isEmpty {
            Text(verbatim: transcript.text)
                .hud(.read)
                .textSelection(.enabled)
                .hudTrim(.read)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Hud.Layout.rowPad)
            screenshots(meeting.screenshots ?? [])
        } else {
            let selectable = transcript.segments.count <= Self.inlineSelectionLimit
            let order = speakerOrder(transcript)
            let placed = MeetingMarkdownFormatter.placement(of: meeting.screenshots ?? [], in: transcript.segments)
            DesktopSpeakerNames(transcript: transcript, invited: meeting.sourceMeeting?.attendees ?? [],
                                isBusy: savingSpeaker || isProcessing, failure: messageFailed ? message : nil) { id, name in
                saveSpeaker(id, name: name)
            }
            ForEach(Array(transcript.segments.enumerated()), id: \.element.id) { index, segment in
                segmentRow(segment, speaker: order[segment.speakerID] ?? 0, selectable: selectable)
                if let shots = placed[index] { screenshots(shots) }
            }
        }
    }

    private var guests: [String] {
        guard let transcript = stored?.transcript else { return [] }
        let invited = meeting.sourceMeeting?.attendees ?? []
        return MeetingSpeakers.unusedGuests(MeetingSpeakers.list(in: transcript, invited: invited), invited: invited)
    }

    private func speakerOrder(_ transcript: Transcript) -> [String: Int] {
        var order: [String: Int] = [:]
        for segment in transcript.segments where order[segment.speakerID] == nil { order[segment.speakerID] = order.count }
        return order
    }

    private func segmentRow(_ segment: TranscriptSegment, speaker: Int, selectable: Bool) -> some View {
        let stamp = DesktopFormat.length(segment.startTime)
        let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let mark = TranscriptLineMark(id: segment.id, spoken: spokenLine, find: find)
        return HStack(alignment: .top, spacing: 12) {
            Button { play(segment.startTime) } label: {
                // Cap-aligned with the speaker's name.
                Text(verbatim: stamp).hudTrimmed(.micro, Hud.Ink.ink3)
                    .padding(.top, Hud.Style.label.size * (1 - 2 * Hud.Layout.lineExcess) - Hud.Style.micro.size * (1 - 2 * Hud.Layout.lineExcess))
                    .frame(width: 36, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Play from here")
            .accessibilityLabel(Text(verbatim: "Play from \(stamp)"))
            VStack(alignment: .leading, spacing: Hud.Layout.pair) {
                Text(verbatim: DesktopFormat.speakerName(segment))
                    .hudTrimmed(.label, mark.isSpoken ? Hud.Ink.signal : Hud.Ink.ink1)
                    .onTapGesture {
                        editingSpeakerName = segment.speakerName ?? ""
                        editingSpeakerID = segment.speakerID
                    }.help("Rename speaker")
                Group {
                    if selectable {
                        mark.text(text).textSelection(.enabled)
                    } else {
                        mark.text(text)
                    }
                }
                .hud(.read)
                .fixedSize(horizontal: false, vertical: true)
                .hudTrim(.read)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .hudRow(.icon)
        .transcriptLine(mark)
        .contentShape(Rectangle())
        .hudGlide(segment.id, hovered: $hoveredSegment, in: transcriptSpace)
        .contextMenu {
            Button("Copy") { actions.copyText(text) }
            Button("Play from here") { play(segment.startTime) }
        }
    }

    /// No transcript yet: one row that says where the recording stands.
    private var pendingRow: some View {
        let status = isProcessing ? StoredMeeting.ProcessingStatus.processing : meeting.processingStatus
        return HudActions {
            Group {
                switch status {
                case .failed: HudStatusShape(.err)
                case .recorded: HudStatusShape(.wait)
                case .processing: HudBusy()
                case .completed: HudStatusShape(.warn)
                }
            }
            .frame(width: 13)
            Text(verbatim: {
                switch status {
                case .failed: "Transcription didn’t finish"
                case .recorded: appState.transcriptionNeedsModel ? "No transcript yet. Choose how in Settings › Recording" : "Waiting to be transcribed"
                case .processing: "Preparing the transcript"
                case .completed: "Couldn’t read the transcript"
                }
            }()).hud(.body)
        } buttons: {
            if status == .failed || status == .completed || status == .recorded {
                HudButton(status == .recorded ? "Transcribe" : "Try again", size: .small) { actions.retryProcessing(meeting) }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: Hud.Radius.console, style: .continuous).fill(Color(white: 1, opacity: 0.035)))
        .hudScanner(status == .processing, radius: Hud.Radius.console)
        .padding(.horizontal, Hud.Layout.rowPad)
    }

    // MARK: Rail

    private var rail: some View {
        VStack(alignment: .leading, spacing: Hud.Layout.section) {

            if let stored {
                let shares = DesktopStats.talkTime(stored.transcript)
                if !shares.isEmpty { talkTime(shares) }
            }
            details
        }
    }

    private func forYou(_ items: [ActionItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The rail has no slabs: its text sits on the content edge.
            Text("Tasks").hud(.title).padding(.bottom, 10)
            if items.isEmpty {
                Text("Nothing for you from this meeting.").hudTrimmed(.meta)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    if let task = appState.tasks.first(where: { $0.sourceMeetingID == meeting.id && $0.sourceActionID == item.id }) {
                        TaskRowView(task: task, now: Date(), showSource: false)
                    } else {
                        actionRow(item).padding(.vertical, 8)
                    }
                }
            }
            if let message {
                HStack(spacing: 12) {
                    Group { if messageFailed { HudStatusShape(.err) } else { HudLamp(.teal) } }.frame(width: 13)
                    Text(verbatim: message).hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true).hudTrim(.meta)
                }
                .padding(.top, Hud.Layout.item)
                .transition(.hudFade)
            }
        }
    }

    private func actionRow(_ item: ActionItem) -> some View {
        let imported = importedActionIDs.contains(item.id)
        var meta: [String] = []
        if let due = item.dueDate { meta.append("by \(DesktopFormat.format(due, "EEE d"))") }
        if let time = item.sourceTime { meta.append(DesktopFormat.length(time)) }
        return HStack(alignment: .top, spacing: 10) {
            Button {
                if let time = item.sourceTime { play(time) }
            } label: {
                VStack(alignment: .leading, spacing: Hud.Layout.pair) {
                    Text(verbatim: item.title).hud(.label, imported ? Hud.Ink.ink2 : Hud.Ink.ink1)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .hudTrim(.label)
                    if !meta.isEmpty {
                        Text(verbatim: meta.joined(separator: " · ")).hudTrimmed(.meta)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(item.sourceTime == nil)
            .help(item.sourceTime == nil ? "" : "Play where this was said")
            // The button's box centres on the title's first line.
            if imported {
                HudStatusWord(.ok, "In Tasks").frame(height: Hud.Style.label.size - 2 * Hud.Style.label.trim)
            } else {
                Button {
                    importing.insert(item.id)
                    Task {
                        let result = await actions.analysis.importAction(content.id, item)
                        importing.remove(item.id)
                        if case .failed(let text) = result { show(text, failed: true) }
                    }
                } label: {
                    HudButtonLabel("Add to Tasks", glyph: .plus)
                }
                .buttonStyle(HudButtonStyle(kind: .secondary, size: .mini))
                .disabled(importing.contains(item.id) || isProcessing)
                .accessibilityLabel(Text(verbatim: "Add to tasks: \(item.title)"))
            }
        }
    }

    private func talkTime(_ shares: [DesktopStats.TalkShare]) -> some View {
        VStack(alignment: .leading, spacing: HudRowKind.plain.spacing) {
            HudGroupHeader(title: "Talk time", count: shares.count, rows: .plain) {
                Menu {
                    ForEach(shares.sorted { $0.index < $1.index }) { share in
                        Button(share.name) {
                            editingSpeakerName = stored?.transcript.segments.first { $0.speakerID == share.speakerID }?.speakerName ?? ""
                            editingSpeakerID = share.speakerID
                        }
                    }
                } label: {
                    Text("Rename")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(HudButtonStyle(kind: .ghost, size: .mini))
                .fixedSize()
                .disabled(isProcessing)
                .accessibilityLabel("Rename a speaker")
                .desktopInline()
            }
            .padding(.horizontal, -Hud.Layout.rowPad)
            // The header already carries `label` under it.
            .padding(.bottom, -HudRowKind.plain.spacing)
            ForEach(shares) { share in
                let ink = share.index == 0 ? Hud.Ink.ink1 : (share.index == 1 ? Hud.Ink.ink2 : Hud.Ink.ink3)
                VStack(spacing: Hud.Layout.pair) {
                    HStack(alignment: .lastTextBaseline) {
                        Text(verbatim: share.name).hudTrimmed(.label, ink)
                        Spacer(minLength: 4)
                        Text(verbatim: "\(DesktopFormat.minutes(share.seconds)) · \(Int((share.share * 100).rounded()))%").hudTrimmed(.meta)
                    }
                    HudTrack(value: share.share, tint: Hud.Ink.signal,
                             glows: share.index == 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var details: some View {
        HudFrame("Details") {
            keyValue("Recorded from", meeting.sourceMeeting.flatMap(DesktopFormat.venue) ?? "This Mac")
            if let organizer = meeting.sourceMeeting?.organizer {
                keyValue("Invited by", organizer)
            }
            keyValue("Audio", audioText)
            if let stored {
                keyValue("Transcript", transcriptText(stored.transcript))
                keyValue("Notes", stored.summary.map { $0.model ?? "Ready" } ?? "None")
            } else {
                keyValue("Transcript", "None")
            }
        }
    }

    private func keyValue(_ key: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(key).hud(.meta)
            Spacer(minLength: 4)
            Text(verbatim: value).hud(.meta, Hud.Ink.ink2).lineLimit(1).truncationMode(.middle)
        }
        .padding(.vertical, 5)
    }

    private var audioText: String {
        let tracks = [meeting.microphoneFileName, meeting.systemAudioFileName].compactMap { $0 }.count
        var parts = [tracks > 1 ? "\(tracks) tracks" : "1 track"]
        if let bytes = audioFileBytes, bytes > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }
        return parts.joined(separator: " · ")
    }

    private func transcriptText(_ transcript: Transcript) -> String {
        let lines = transcript.segments.count
        let language = transcript.languageCode.flatMap { AppLanguage.locale.localizedString(forLanguageCode: $0) }
        return [lines > 0 ? "\(lines) lines" : nil, language].compactMap { $0 }.joined(separator: " · ").ifEmpty("Ready")
    }

    private func show(_ text: String, failed: Bool) {
        message = text
        messageFailed = failed
    }

    // MARK: Rename speaker

    private var renameSheet: some View {
        VStack(alignment: .leading, spacing: Hud.Layout.block) {
            Text("Rename speaker").hudTrimmed(.title)
            if let id = editingSpeakerID, let quote = SpeakerQuote(speakerID: id, in: stored?.transcript) { SpeakerQuoteView(quote: quote) }
            TextField("", text: $editingSpeakerName, prompt: Text("Name").foregroundStyle(Hud.Ink.ink3))
                .textFieldStyle(.plain)
                .hud(.body)
                .focused($speakerFieldFocused)
                .hudField(isFocused: speakerFieldFocused)
                .accessibilityLabel("Speaker name")
            SpeakerSuggestions(names: guests) { editingSpeakerName = $0 }
            HudActions {
                if savingSpeaker { HudBusy() }
                if let message, messageFailed { Text(verbatim: message) }
            } buttons: {
                HudButton("Cancel", key: "esc") { editingSpeakerID = nil }
                    .keyboardShortcut(.cancelAction)
                    .disabled(savingSpeaker)
                HudButton("Save", key: "↩", kind: .primary) { saveSpeaker() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(savingSpeaker || isProcessing || editingSpeakerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Hud.Layout.edge)
        .frame(width: 380)
        .background(Color.black)
        .preferredColorScheme(.dark)
        .closesOnClickOutside(closeRenameFromOutside)
        .onAppear { speakerFieldFocused = true }
    }

    /// A click beside the sheet keeps a new name; Cancel drops it.
    private func closeRenameFromOutside() {
        guard !savingSpeaker else { return }
        let name = editingSpeakerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let old = stored?.transcript.segments.first { $0.speakerID == editingSpeakerID }?.speakerName ?? ""
        if name.isEmpty || name == old || isProcessing { editingSpeakerID = nil } else { saveSpeaker() }
    }

    private func saveSpeaker() {
        guard let speakerID = editingSpeakerID else { return }
        saveSpeaker(speakerID, name: editingSpeakerName)
    }

    private func saveSpeaker(_ speakerID: String, name: String) {
        guard !savingSpeaker else { return }
        savingSpeaker = true
        Task {
            let result = await actions.analysis.renameSpeaker(content.id, speakerID, name)
            savingSpeaker = false
            switch result {
            case .succeeded:
                message = nil
                editingSpeakerID = nil
                onChanged()
            case .failed(let text):
                show(text, failed: true)
            }
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

// MARK: - Player well

/// The player (`.well`, 78 pt): knob, segment time, the whole call as a waveform, who
/// spoke when as a lane under it, and the speed key. The only view that follows playback.
private struct DesktopPlayerWell: View {
    @ObservedObject var player: DesktopAudioPlayer
    let audioURL: URL
    let lane: [(share: Double, speaker: Int)]
    @State private var peaks: [Double]?
    @State private var scrubTime: TimeInterval?

    private var position: TimeInterval { scrubTime ?? player.currentTime }

    var body: some View {
        HStack(spacing: 16) {
            HudIconButton(player.isPlaying ? .pause : .play, help: player.isPlaying ? "Pause" : "Play", action: player.togglePlayback)
            VStack(alignment: .leading, spacing: Hud.Layout.pair) {
                HudSegmentDigits(DesktopFormat.length(position), height: 14)
                Text(verbatim: "of \(DesktopFormat.length(player.duration))").hudTrimmed(.micro)
            }
            .frame(width: player.duration >= 3_600 ? 76 : 58, alignment: .leading)
            VStack(spacing: 8) {
                GeometryReader { proxy in
                    let bars = max(8, Int(proxy.size.width / 3))
                    // Until the file is read (or if it can't be), the bars stay unlit ghosts.
                    HudWaveform(samples: peaks.map { DesktopWaveform.resample($0, to: bars) } ?? [Double](repeating: 0, count: bars),
                                progress: position / max(1, player.duration), headOverhang: (4, 4)) { fraction in
                        scrubTime = fraction * player.duration
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in
                        if let scrubTime { player.seek(to: scrubTime) }
                        scrubTime = nil
                    })
                    .opacity(peaks == nil ? 0.5 : 1)
                }
                .frame(height: 28)
                if lane.isEmpty {
                    Capsule().fill(Hud.Ink.track).frame(height: 3)
                } else {
                    HudLane(segments: lane)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue(Text(verbatim: DesktopFormat.length(position)))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.seek(to: min(player.duration, player.currentTime + 5))
                case .decrement: player.seek(to: max(0, player.currentTime - 5))
                @unknown default: break
                }
            }
            Button(action: player.nextRate) { Text(verbatim: player.rateLabel) }
                .buttonStyle(HudButtonStyle(kind: .secondary, size: .mini))
                .help("Playback speed")
                .accessibilityLabel(Text(verbatim: "Playback speed \(player.rateLabel)"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(height: 78)
        .hudWell()
        .task(id: audioURL) { peaks = await DesktopWaveform.peaks(for: audioURL) }
    }
}

extension Notification.Name {
    static let driveChatRequested = Notification.Name("Crenel.DriveChatRequested")
}

enum MeetingSection: String, CaseIterable {
    case notes = "Notes", transcript = "Transcript", details = "Details"
    static let choices = allCases.map { (value: $0, title: $0.rawValue) }

    var title: String {
        switch self {
        case .notes: String(localized: "Notes")
        case .transcript: String(localized: "Transcript")
        case .details: String(localized: "Details")
        }
    }
}

struct DriveScreenshots: View {
    let shots: [MeetingScreenshot]
    let meetingID: UUID
    let folder: URL
    /// The notch shows it on its own page; nil opens a sheet.
    var onPreview: ((URL) -> Void)?
    let openChat: () -> Void
    @Environment(\.crenelActions) private var controls
    @State private var preview: URL?

    var body: some View {
        ForEach(Array(shots.enumerated()), id: \.offset) { _, shot in
            ForEach(shot.fileNames, id: \.self) { name in
                let url = AgentImageCache.screenshotURL(name, in: folder)
                AgentScreenshotThumbnail(url: url, caption: TranscriptTextFormatter.timestamp(shot.offset),
                                         onOpen: { if let onPreview { onPreview(url) } else { preview = url } }, onAsk: {
                    openChat()
                    guard let model = controls.meetingChat else { return }
                    Task {
                        await model.prepareComposer(for: meetingID)
                        if let chat = model.currentChat(for: meetingID) { model.attach(name, to: chat.id) }
                    }
                })
            }
        }.sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
            if let preview {
                AgentImagePreview(url: preview) { self.preview = nil }.frame(width: 720, height: 460)
                    .closesOnClickOutside { self.preview = nil }
            }
        }
    }
}
