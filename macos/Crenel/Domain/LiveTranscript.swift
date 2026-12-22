import Foundation
import Observation

/// One line heard while the recording runs. A preview: the batch transcript replaces it.
struct LiveTranscriptLine: Identifiable, Equatable, Sendable {
    enum Source: String, Sendable {
        case microphone, systemAudio

        var label: String {
            switch self {
            case .microphone: String(localized: "You")
            case .systemAudio: String(localized: "Call")
            }
        }
    }

    let id: UUID
    let source: Source
    /// Seconds on the recording's clock.
    let offset: TimeInterval
    var text: String
    /// False while the recognizer may still change the words.
    var isFinal: Bool

    init(id: UUID = UUID(), source: Source, offset: TimeInterval, text: String, isFinal: Bool = true) {
        self.id = id
        self.source = source
        self.offset = offset
        self.text = text
        self.isFinal = isFinal
    }
}

/// The running recording's words. Final lines stay; the line still being spoken is
/// replaced until it settles. Shown while recording only: the saved transcript is written
/// from the finished audio.
@MainActor
@Observable
final class LiveTranscriptFeed {
    private(set) var isOn = false
    /// Why there are no words, when there should be.
    private(set) var note: String?
    private(set) var lines: [LiveTranscriptLine] = []

    /// The notch shows the last two.
    var lastLines: [LiveTranscriptLine] { Array(lines.suffix(2)) }

    func begin(note: String? = nil) {
        lines = []
        isOn = true
        self.note = note
    }

    func say(_ note: String?) { self.note = note }

    func end() {
        isOn = false
        note = nil
        lines = []
    }

    /// Adds a line, or replaces the unfinished one of the same source.
    func receive(_ line: LiveTranscriptLine) {
        guard isOn, !line.text.isEmpty else { return }
        lines.removeAll { !$0.isFinal && $0.source == line.source }
        let index = lines.lastIndex { $0.offset <= line.offset }.map { $0 + 1 } ?? 0
        lines.insert(line, at: index)
        note = nil
    }
}
