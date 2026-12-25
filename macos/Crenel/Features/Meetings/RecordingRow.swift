@preconcurrency import AVFoundation
import SwiftUI

// MARK: - Preview data

/// What a Recordings row shows beyond the stored meeting: the first line of the notes,
/// how many action items they hold, and where the audio is (for the waveform and Play).
struct RecordingPreview: Equatable, Sendable {
    var overview: String?
    var actionCount: Int?
    var audioURL: URL?
}

/// Loads a row's preview. The app reads it from the meeting repository; galleries and
/// tests pass fixed values, and without a loader rows show only what the meeting knows.
struct RecordingPreviewLoader: Sendable {
    let load: @Sendable (StoredMeeting) async -> RecordingPreview?
}

private struct RecordingPreviewLoaderKey: EnvironmentKey {
    static let defaultValue: RecordingPreviewLoader? = nil
}

extension EnvironmentValues {
    var recordingPreviewLoader: RecordingPreviewLoader? {
        get { self[RecordingPreviewLoaderKey.self] }
        set { self[RecordingPreviewLoaderKey.self] = newValue }
    }
}

/// Previews already read, keyed by meeting and processing state, so reopening the panel
/// does not decode every transcript again; a reprocessed meeting gets a fresh entry.
actor RecordingPreviewCache {
    static let shared = RecordingPreviewCache()
    private static let limit = 256
    private var entries: [String: RecordingPreview] = [:]

    func preview(for meeting: StoredMeeting, load: () async -> RecordingPreview?) async -> RecordingPreview? {
        let key = "\(meeting.id)|\(meeting.processingStatus.rawValue)|\(meeting.summaryNeedsAttention == true)"
        if let hit = entries[key] { return hit }
        guard let value = await load() else { return nil }
        if entries.count >= Self.limit {
            entries.removeAll(keepingCapacity: true)
        }
        entries[key] = value
        return value
    }
}

extension RecordingPreview {
    /// The notes' overview, cut to its first sentence-ish line.
    static func firstLine(_ overview: String?) -> String? {
        guard let text = overview?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text.split(whereSeparator: \.isNewline).first.map(String.init)
    }
}

// MARK: - Inline playback

/// One recording plays at a time from the list, without opening it.
@MainActor
final class RecordingInlinePlayback: ObservableObject {
    @Published private(set) var playingID: UUID?
    @Published private(set) var progress: Double = 0

    private var player: AVPlayer?
    private var observer: Any?
    private var endObserver: NSObjectProtocol?

    func toggle(_ id: UUID, url: URL, duration: TimeInterval) {
        if playingID == id {
            stop()
            return
        }
        stop()
        let player = AVPlayer(url: url)
        let length = max(duration, 0.1)
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in self?.progress = min(1, max(0, time.seconds / length)) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.stop() }
        }
        self.player = player
        playingID = id
        progress = 0
        player.play()
    }

    func stop() {
        player?.pause()
        if let observer { player?.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        observer = nil
        endObserver = nil
        player = nil
        playingID = nil
        progress = 0
    }
}

// MARK: - Date tile

/// The day a recording was made (`HudDateTile` with the month). A corner lamp appears
/// only when the recording needs something: notes want a look (amber), failed (red),
/// processing (blinking amber) or not transcribed yet (dim). Ready recordings stay quiet.
struct RecordingDateTile: View {
    let date: Date
    let attention: RecordingAttention

    static let width = HudDateTile.width

    var body: some View {
        HudDateTile(date: date, caption: .month, lamp: lamp.color, lampLoop: lamp.loop)
    }

    private var lamp: (color: Hud.LampColor?, loop: HudLoop) {
        switch attention {
        case .none: (nil, .steady)
        case .noNotes: (.amber, .steady)
        case .failed: (.red, .steady)
        case .processing: (.amber, .blink)
        case .notTranscribed: (.dim, .steady)
        }
    }
}

// MARK: - Mini waveform

/// A short row of bars that reads as a recording. It is drawn, not decoded: the shape is
/// a speech-like pattern seeded by the meeting, so every row has its own and nothing
/// waits on the audio file. The played part lights up while it plays inline.
struct RecordingMiniWaveform: View {
    let peaks: [Double]
    var progress: Double = 0

    init(seed: UUID, progress: Double = 0) {
        peaks = Self.cachedPattern(seed: seed)
        self.progress = progress
    }

    @MainActor private static var patterns: [UUID: [Double]] = [:]

    @MainActor private static func cachedPattern(seed: UUID) -> [Double] {
        if let hit = patterns[seed] { return hit }
        let made = pattern(seed: seed)
        patterns[seed] = made
        return made
    }

    /// Bursts and pauses like speech, from a seed: same meeting, same bars.
    static func pattern(seed: UUID, bars: Int = bars) -> [Double] {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        withUnsafeBytes(of: seed.uuid) { bytes in
            for byte in bytes { value = (value ^ UInt64(byte)) &* 0x100_0000_01B3 }
        }
        func next() -> Double {
            value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(value >> 11) / Double(1 << 53)
        }
        var envelope = 0.5
        return (0..<bars).map { index in
            if index % 5 == 0 { envelope = 0.25 + 0.75 * next() }
            return min(1, max(0.08, envelope * (0.45 + 0.55 * next())))
        }
    }

    static let bars = 34
    static let size = CGSize(width: 102, height: 18)

    var body: some View {
        Canvas { context, size in
            let count = Self.bars
            let gap: CGFloat = 1
            let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            var played = Path(), rest = Path()
            for index in 0..<count {
                let sample = peaks.indices.contains(index) ? peaks[index] : 0
                let height = max(3, min(size.height, 3 + CGFloat(sample) * (size.height - 3)))
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: (size.height - height) / 2, width: width, height: height)
                let bar = Path(roundedRect: rect, cornerRadius: width / 2)
                if progress > 0, Double(index) / Double(count) < progress { played.addPath(bar) } else { rest.addPath(bar) }
            }
            context.fill(rest, with: .color(Hud.Ink.ink4))
            context.fill(played, with: .color(Hud.Ink.ink1))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }
}

// MARK: - Row

/// One recording: its title and when it was. The whole row opens it; under the pointer, and
/// while it plays, Play stands in the chevron's place.
struct RecordingRow: View {
    let meeting: StoredMeeting
    var now: Date = Date()
    /// Galleries: draw the row as hovered.
    var forcedHover = false
    @ObservedObject var playback: RecordingInlinePlayback
    let onOpen: () -> Void

    @Environment(\.recordingPreviewLoader) private var loader
    @State private var preview: RecordingPreview?
    /// The row's own hover: the buttons follow the pointer at once, without waiting on
    /// the list's sliding slab.
    @State private var hovering = false

    /// A tile row (`HudRowKind.tile`): the list adds this between rows so hover slabs
    /// never touch; tile to tile 12.
    static let spacing: CGFloat = Hud.Layout.tileGap
    static let trailingWidth: CGFloat = 140

    var body: some View {
        let attention = RecordingAttention(meeting)
        let isPlaying = playback.playingID == meeting.id
        let isHovered = forcedHover || hovering
        let audio = preview?.audioURL
        // Play takes the chevron's place, so nothing in the row moves under the pointer.
        let showsPlay = (isHovered || isPlaying) && audio != nil
        Button(action: onOpen) {
            HStack(spacing: Hud.Layout.rowPad) {
                HudIcon(.people, size: 16)
                    .foregroundStyle(Hud.Ink.ink3)
                Text(meeting.title).hud(.body).lineLimit(1)
                Spacer(minLength: 0)
                switch attention {
                case .processing:
                    NotchWord(.busy, String(localized: "Processing"))
                case .none:
                    Text(verbatim: RecordingsFormat.when(meeting, now: now)).hud(.meta).monospacedDigit()
                default:
                    HStack(spacing: 7) {
                        attention.shape
                        Text(attention == .failed ? String(localized: "Couldn’t be transcribed") : attention.word ?? "")
                            .hud(.meta, Hud.Ink.ink2)
                    }
                }
                HudIcon(.chevronRight, size: 12).foregroundStyle(Hud.Ink.ink3)
                    .opacity(showsPlay ? 0 : 1)
            }.frame(height: 43).contentShape(Rectangle())
        }
        .buttonStyle(DriveRowStyle(selected: forcedHover))
        .overlay(alignment: .trailing) {
            if let audio, showsPlay {
                HudIconButton(isPlaying ? .pause : .play, small: true, help: isPlaying ? "Pause" : "Play") {
                    playback.toggle(meeting.id, url: audio, duration: meeting.duration)
                }
                // Its glyph sits where the chevron was.
                .padding(.trailing, -7)
            }
        }
        .onHover { hovering = $0 }
        .task(id: "\(meeting.id)|\(meeting.processingStatus.rawValue)") { await load() }
    }

    private func load() async {
        guard let loader else { return }
        let meeting = meeting
        let loaded = await RecordingPreviewCache.shared.preview(for: meeting) { await loader.load(meeting) }
        preview = loaded
    }
}
