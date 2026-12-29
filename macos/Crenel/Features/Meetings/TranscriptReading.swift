import SwiftUI

/// Playback speeds, shared by the notch and the window.
enum PlaybackRate {
    static let all: [Float] = [1, 1.25, 1.5, 2]

    static func next(after rate: Float) -> Float {
        all[((all.firstIndex(of: rate) ?? 0) + 1) % all.count]
    }

    static func label(_ rate: Float) -> String { "\(String(format: "%g", rate))×" }
}

/// The transcript while its audio plays.
enum TranscriptFollow {
    /// The line being spoken; in a pause, the one before it.
    static func line(at time: TimeInterval, in segments: [TranscriptSegment]) -> UUID? {
        segments.last { $0.startTime <= time + 0.05 }?.id
    }

    /// The list moves along only while the last line is on screen: whoever scrolled away
    /// to read stays there, and coming back picks it up again.
    static func moves(from old: UUID?, visible: Set<UUID>) -> Bool {
        old.map(visible.contains) ?? true
    }
}

/// Finding words in a transcript: the lines that hold them, one of them current.
struct TranscriptFind: Equatable {
    var query = ""
    private(set) var matches: [UUID] = []
    private(set) var current: UUID?

    /// 1-based, for "3 of 12".
    var position: Int? { current.flatMap(matches.firstIndex).map { $0 + 1 } }
    var isSearching: Bool { !Self.normalized(query).isEmpty }

    /// Looks again after the words changed. The first match from `top` on becomes current,
    /// so typing doesn't throw the reader back to the start.
    mutating func update(in segments: [TranscriptSegment], from top: UUID?) {
        let words = Self.normalized(query)
        matches = words.isEmpty ? [] : segments.filter { Self.holds(words, in: $0.text) }.map(\.id)
        if let current, matches.contains(current) { return }
        let start = top.flatMap { id in segments.firstIndex { $0.id == id } } ?? 0
        let ahead = Set(segments[start...].map(\.id))
        current = matches.first(where: ahead.contains) ?? matches.first
    }

    mutating func step(_ offset: Int) {
        guard !matches.isEmpty else { return }
        let index = current.flatMap(matches.firstIndex) ?? 0
        current = matches[(index + offset + matches.count) % matches.count]
    }

    /// Where the words stand in a line.
    static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        let words = normalized(query), plain = dotless(text)
        guard !words.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = [], from = plain.startIndex
        while let found = plain.range(of: words, options: options, range: from..<plain.endIndex) {
            // Folding replaces letters one for one, so the distances also hold in `text`.
            let lower = text.index(text.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: found.lowerBound))
            ranges.append(lower..<text.index(lower, offsetBy: plain.distance(from: found.lowerBound, to: found.upperBound)))
            from = found.upperBound
        }
        return ranges
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    private static func holds(_ words: String, in text: String) -> Bool {
        dotless(text).range(of: words, options: options) != nil
    }

    /// One letter matches nearly every line, so looking starts with two.
    private static func normalized(_ query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count < 2 ? "" : dotless(trimmed)
    }

    /// Case folding doesn't know that ı and İ are both an i to someone who is searching.
    private static func dotless(_ text: String) -> String {
        text.contains(where: { $0 == "ı" || $0 == "İ" }) ? String(text.map { $0 == "ı" || $0 == "İ" ? "i" : $0 }) : text
    }
}

/// How a transcript line stands out.
struct TranscriptLineMark: Equatable {
    /// Being spoken.
    var isSpoken = false
    /// The words searched for; empty when none.
    var query = ""
    /// The match the arrows stopped at.
    var isCurrentMatch = false

    init(id: UUID, spoken: UUID?, find: TranscriptFind?) {
        isSpoken = spoken == id
        if let find, find.isSearching {
            query = find.query
            isCurrentMatch = find.current == id
        }
    }

    init() {}

    func text(_ text: String) -> Text {
        guard !query.isEmpty else { return Text(verbatim: text) }
        var marked = AttributedString(text)
        for range in TranscriptFind.ranges(of: query, in: text) {
            guard let found = Range(range, in: marked) else { continue }
            marked[found].backgroundColor = isCurrentMatch ? Hud.Ink.signal : Hud.Ink.signal.opacity(0.24)
            if isCurrentMatch { marked[found].foregroundColor = Hud.Ink.onKey }
        }
        return Text(marked)
    }
}

extension View {
    /// The line being spoken is lit.
    func transcriptLine(_ mark: TranscriptLineMark) -> some View {
        background {
            if mark.isSpoken {
                RoundedRectangle(cornerRadius: Hud.Layout.slabRadius, style: .continuous).fill(Hud.Ink.signal.opacity(0.10))
                    .transition(.hudFade)
            }
        }
        .accessibilityAddTraits(mark.isSpoken ? .isSelected : [])
    }
}

/// Words, "3 of 12", and the arrows between matches. ↩ goes on, ⇧↩ goes back, esc closes.
struct TranscriptFindField: View {
    @Binding private var find: TranscriptFind
    private let onClose: () -> Void
    @FocusState private var focused: Bool

    /// Closing sets `find` to nil while the field is still fading out, and the field reads and
    /// may write it once more. `Binding($find)` unwraps by force and crashes there.
    init(find: Binding<TranscriptFind?>) {
        _find = Binding(
            get: { find.wrappedValue ?? TranscriptFind() },
            set: { if find.wrappedValue != nil { find.wrappedValue = $0 } }
        )
        onClose = { find.wrappedValue = nil }
    }

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                HudIcon(.search, size: 14).foregroundStyle(Hud.Ink.ink3)
                TextField("", text: $find.query, prompt: Text("Find in transcript").foregroundStyle(Hud.Ink.ink3))
                    .textFieldStyle(.plain).hud(.label).focused($focused)
                    .onKeyPress(keys: [.return], phases: .down) { press in
                        find.step(press.modifiers.contains(.shift) ? -1 : 1)
                        return .handled
                    }
                    .onSubmit { find.step(1); focused = true }
                    .onKeyPress(.downArrow) { find.step(1); return .handled }
                    .onKeyPress(.upArrow) { find.step(-1); return .handled }
                    .onKeyPress(.escape) { onClose(); return .handled }
                    .accessibilityLabel("Find in transcript")
                if find.isSearching {
                    Text(verbatim: count).hud(.meta).monospacedDigit().fixedSize()
                        .accessibilityLabel(find.matches.isEmpty ? "No results" : "Line \(find.position ?? 0) of \(find.matches.count)")
                }
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(focused ? Hud.Ink.hover : Hud.Ink.field, in: Capsule())
            HudIconButton(.chevronDown, small: true, help: "Previous match") { find.step(-1) }
                .rotationEffect(.degrees(180)).disabled(find.matches.isEmpty)
            HudIconButton(.chevronDown, small: true, help: "Next match") { find.step(1) }.disabled(find.matches.isEmpty)
            HudIconButton(.close, small: true, help: "Close search", action: onClose)
        }
        .onAppear { focused = true }
    }

    private var count: String {
        find.matches.isEmpty ? String(localized: "No results") : "\(find.position ?? 0) / \(find.matches.count)"
    }
}
