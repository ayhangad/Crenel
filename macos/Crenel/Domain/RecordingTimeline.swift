import Foundation

/// Offsets on the recording's clock. No calendar, device or speaker identifiers.
struct RecordingInterval: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case pause, microphone, systemAudio

        var label: String {
            switch self {
            case .pause: "Paused"
            case .microphone: "Mic interrupted"
            case .systemAudio: "System audio interrupted"
            }
        }
    }

    let kind: Kind
    let start: TimeInterval
    let end: TimeInterval

    func shifted(by offset: TimeInterval) -> Self {
        Self(kind: kind, start: start + offset, end: end + offset)
    }
}

struct RecordingTimeline {
    private var active: [RecordingInterval.Kind: TimeInterval] = [:]
    private(set) var intervals: [RecordingInterval] = []

    mutating func set(_ kind: RecordingInterval.Kind, interrupted: Bool, at offset: TimeInterval) {
        if interrupted {
            if active[kind] == nil { active[kind] = max(0, offset) }
        } else if let start = active.removeValue(forKey: kind), offset > start {
            intervals.append(RecordingInterval(kind: kind, start: start, end: offset))
        }
    }

    func finished(at offset: TimeInterval) -> [RecordingInterval] {
        var copy = self
        for kind in active.keys { copy.set(kind, interrupted: false, at: offset) }
        return copy.intervals.sorted { $0.start < $1.start }
    }
}

enum InputHealth: String, Sendable {
    case idle, checking, receiving, missing

    static func check(start: TimeInterval, lastFrame: TimeInterval?, now: TimeInterval) -> Self {
        guard let lastFrame, lastFrame >= start else { return now - start < 3 ? .checking : .missing }
        return now - lastFrame < 3 ? .receiving : .missing
    }
}
