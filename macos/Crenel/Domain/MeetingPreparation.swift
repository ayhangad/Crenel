import Foundation

/// What the last meeting of a series left behind, for the few minutes before the next one.
struct MeetingPreparation: Equatable, Sendable {
    let previous: StoredMeeting
    let decisions: [String]

    /// The notch speaks up this long before the start…
    static let lead: TimeInterval = 5 * 60
    /// …and leaves the last minute to "Starting now".
    static let quietBeforeStart: TimeInterval = 60

    /// The meeting to prepare for now.
    static func due(in events: [Meeting], now: Date) -> Meeting? {
        events.filter { event in
            let left = event.startDate.timeIntervalSince(now)
            return event.isReminderCandidate && left > quietBeforeStart && left <= lead
        }
        .min { $0.startDate < $1.startDate }
    }

    /// The last recorded meeting of the same series.
    static func previous(of event: Meeting, in meetings: [StoredMeeting]) -> StoredMeeting? {
        meetings
            .filter { meeting in
                guard meeting.processingStatus == .completed, let source = meeting.sourceMeeting else { return false }
                return source.startDate < event.startDate && isSameSeries(source, event)
            }
            .max { $0.startedAt < $1.startedAt }
    }

    static func openTasks(from meeting: StoredMeeting, in tasks: [TaskItem]) -> [TaskItem] {
        tasks.filter { $0.sourceMeetingID == meeting.id && !$0.isArchived && !$0.isCompleted }
    }

    /// Occurrences of a repeating event share an identifier. Someone who copies the event
    /// every week has only its name and its people in common.
    static func isSameSeries(_ first: Meeting, _ second: Meeting) -> Bool {
        if let series = seriesID(first), series == seriesID(second) { return true }
        func name(_ meeting: Meeting) -> String {
            meeting.title.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        return name(first) == name(second) && !Set(first.attendees).isDisjoint(with: second.attendees)
    }

    /// An occurrence that was moved carries "/RID=…" after the series' identifier.
    private static func seriesID(_ meeting: Meeting) -> String? {
        guard let id = meeting.eventIdentifier, !id.isEmpty else { return nil }
        return id.range(of: "/RID=").map { String(id[..<$0.lowerBound]) } ?? id
    }

    /// "Last time: 3 decisions, 2 tasks"; nil when there is nothing to say.
    static func sentence(decisions: Int, openTasks: Int) -> String? {
        var parts: [String] = []
        if decisions > 0 { parts.append(decisions == 1 ? String(localized: "1 decision") : String(localized: "\(decisions) decisions")) }
        if openTasks > 0 { parts.append(openTasks == 1 ? String(localized: "1 task") : String(localized: "\(openTasks) tasks")) }
        return parts.isEmpty ? nil : String(localized: "Last time: \(parts.joined(separator: ", "))")
    }
}
