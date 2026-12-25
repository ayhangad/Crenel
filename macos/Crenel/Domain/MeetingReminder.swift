import Foundation

enum CalendarAccessState: Equatable, Sendable {
    case notDetermined
    case requesting
    case authorized
    case denied
    case restricted
    case failed(String)
}

enum CalendarAccountKind: String, CaseIterable, Hashable, Sendable {
    case google
    case iCloud
    case exchange
    case calDAV
    case local
    case subscribed
    case other

    var title: String {
        switch self {
        case .google: "Google"
        case .iCloud: "iCloud"
        case .exchange: "Exchange"
        case .calDAV: "CalDAV"
        case .local: "This Mac"
        case .subscribed: "Subscribed"
        case .other: "Other"
        }
    }
}

struct CalendarSourceSummary: Equatable, Identifiable, Sendable {
    let kind: CalendarAccountKind
    let calendarCount: Int
    /// The account's name in Internet Accounts, often an e-mail address.
    var name: String?

    var id: String { "\(kind.rawValue)|\(title)" }
    var title: String { name ?? kind.title }
}

struct CalendarChoice: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    /// The account the calendar belongs to.
    var account: String?
}

struct CalendarMeetingQueryResult: Equatable, Sendable {
    let meetings: [Meeting]
    let sources: [CalendarSourceSummary]
    let scannedEventCount: Int
    var calendars: [CalendarChoice] = []
    /// Something other than holidays and birthdays was found.
    var hasOwnEvents = true

    var readableCalendarCount: Int {
        sources.reduce(0) { $0 + $1.calendarCount }
    }
}

struct CalendarIntegrationSnapshot: Equatable, Sendable {
    let sources: [CalendarSourceSummary]
    let scannedEventCount: Int
    let matchedMeetingCount: Int
    let refreshedAt: Date
    var calendars: [CalendarChoice] = []
    /// Something other than holidays and birthdays was found.
    var hasOwnEvents = true

    var readableCalendarCount: Int {
        sources.reduce(0) { $0 + $1.calendarCount }
    }

    /// Something besides iCloud and this Mac's own calendars was added.
    var hasNetworkAccount: Bool {
        sources.contains { [.google, .exchange, .calDAV].contains($0.kind) }
    }

    /// Only iCloud or this Mac's own calendars, and they are empty: whoever uses Google,
    /// Notion or Outlook hasn't added that account yet.
    var needsAccount: Bool { !hasOwnEvents && !hasNetworkAccount }
}

enum MeetingReminderLevel: Int, Comparable, Codable, Sendable {
    case none = 0
    case tenMinutes = 1
    case oneMinute = 2
    case started = 3

    static func < (lhs: MeetingReminderLevel, rhs: MeetingReminderLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct MeetingReminderSnapshot: Equatable, Sendable {
    let nextMeeting: Meeting?
    let level: MeetingReminderLevel
    let secondsUntilStart: TimeInterval?

    var presentationKey: String? {
        guard let nextMeeting, level != .none else { return nil }
        let source = nextMeeting.externalIdentifier ?? nextMeeting.id.uuidString
        return "\(source)|\(nextMeeting.startDate.timeIntervalSince1970)|\(level.rawValue)"
    }

    static func evaluate(
        meetings: [Meeting],
        now: Date,
        reminderLeadTime: TimeInterval = 10 * 60
    ) -> MeetingReminderSnapshot {
        let relevant = meetings
            .filter { $0.endDate > now }
            .sorted { lhs, rhs in
                if lhs.startDate == rhs.startDate {
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                return lhs.startDate < rhs.startDate
            }

        guard let meeting = relevant.first else {
            return MeetingReminderSnapshot(nextMeeting: nil, level: .none, secondsUntilStart: nil)
        }

        let seconds = meeting.startDate.timeIntervalSince(now)
        let level: MeetingReminderLevel

        if seconds <= 0 {
            level = .started
        } else if seconds <= 60 {
            level = .oneMinute
        } else if seconds <= max(60, reminderLeadTime) {
            level = .tenMinutes
        } else {
            level = .none
        }

        return MeetingReminderSnapshot(
            nextMeeting: meeting,
            level: level,
            secondsUntilStart: seconds
        )
    }
}

enum CalendarEmptyPresentation {
    static func message(enabled: Bool, access: CalendarAccessState, snapshot: CalendarIntegrationSnapshot?) -> String {
        guard enabled else { return "Calendar is off" }
        switch access {
        case .notDetermined: return "Connect your calendar to see meetings"
        case .requesting: return "Waiting for calendar access"
        case .denied, .restricted: return "Allow calendar access"
        case .failed: return "Couldn’t refresh calendar"
        case .authorized:
            guard let snapshot else { return "Reading calendars" }
            return snapshot.readableCalendarCount == 0 ? "No calendars on this Mac" : "Nothing else today"
        }
    }
}
