import Foundation

/// What the closed notch shows about the calendar: the next item counting down, or the
/// item in progress with its remaining time. Covers meetings and personal events alike.
struct NotchAgendaStatus: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case upcoming(startsIn: TimeInterval)
        case ongoing(remaining: TimeInterval)

        var isOngoing: Bool {
            if case .ongoing = self { return true }
            return false
        }
    }

    let item: Meeting
    let phase: Phase

    /// Countdown is shown for items starting within this window.
    static let defaultHorizon: TimeInterval = 12 * 60 * 60
    /// When something is in progress, the next item takes over this long before it starts.
    static let defaultHandoff: TimeInterval = 10 * 60

    static func resolve(
        items: [Meeting],
        now: Date,
        horizon: TimeInterval = defaultHorizon,
        handoff: TimeInterval = defaultHandoff
    ) -> NotchAgendaStatus? {
        let timed = items
            .filter { !$0.isAllDay && $0.endDate > now && $0.endDate > $0.startDate }
            .sorted { lhs, rhs in
                lhs.startDate == rhs.startDate
                    ? lhs.endDate < rhs.endDate
                    : lhs.startDate < rhs.startDate
            }

        let next = timed.first { $0.startDate > now }
        // Of overlapping items in progress, the most recently started one is most relevant.
        let ongoing = timed
            .filter { $0.startDate <= now }
            .max { $0.startDate < $1.startDate }

        if let next {
            let startsIn = next.startDate.timeIntervalSince(now)
            if ongoing == nil ? startsIn <= horizon : startsIn <= handoff {
                return NotchAgendaStatus(item: next, phase: .upcoming(startsIn: startsIn))
            }
        }
        if let ongoing {
            return NotchAgendaStatus(
                item: ongoing,
                phase: .ongoing(remaining: ongoing.endDate.timeIntervalSince(now))
            )
        }
        return nil
    }

    enum Urgency: Equatable, Sendable {
        case calm
        case soon
        case imminent
    }

    var urgency: Urgency {
        switch phase {
        case .ongoing:
            .calm
        case .upcoming(let startsIn):
            startsIn <= 60 ? .imminent : (startsIn <= Self.defaultHandoff ? .soon : .calm)
        }
    }
}

/// Short texts for the closed notch, e.g. "12 min", "1 h 5 min", "15:30", "25 min left".
enum NotchAgendaFormatter {
    static func compactText(
        for status: NotchAgendaStatus,
        calendar: Calendar = .current
    ) -> String {
        switch status.phase {
        case .upcoming(let startsIn):
            if startsIn < 60 { return "<1 min" }
            if startsIn >= 3 * 60 * 60 {
                return clockText(status.item.startDate, calendar: calendar)
            }
            return durationText(startsIn)
        case .ongoing(let remaining):
            if remaining < 60 { return "Ending" }
            return "\(durationText(remaining)) left"
        }
    }

    static func accessibilityText(
        for status: NotchAgendaStatus,
        calendar: Calendar = .current
    ) -> String {
        let noun = status.item.isMeetingLike ? "Meeting" : "Event"
        switch status.phase {
        case .upcoming(let startsIn):
            if startsIn >= 3 * 60 * 60 {
                return "\(status.item.title), at \(clockText(status.item.startDate, calendar: calendar))"
            }
            return "\(noun) in \(durationText(max(60, startsIn))): \(status.item.title)"
        case .ongoing(let remaining):
            return "\(status.item.title), ends in \(durationText(max(60, remaining)))"
        }
    }

    /// Minutes are rounded up so "starts in 59.5 min" never shows "59 min".
    static func durationText(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int((interval / 60).rounded(.up)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        if minutes == 0 { return "\(hours) h" }
        return "\(hours) h \(minutes) min"
    }

    static func clockText(_ date: Date, calendar: Calendar) -> String {
        ClockText.string(date, calendar: calendar)
    }
}

/// Deep link that opens an event in the Calendar app.
enum CalendarAppLink {
    /// EventKit identifiers look like "UUID:UUID"; Calendar expects the colon unescaped.
    private static let identifierCharacters = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-:._~"))

    /// An event from a Google account opens in Google Calendar, everything else in Apple's.
    static func url(for item: Meeting) -> URL? {
        if let webURL = item.webURL { return webURL }
        guard let identifier = item.eventIdentifier,
              let encoded = identifier.addingPercentEncoding(withAllowedCharacters: Self.identifierCharacters)
        else {
            return URL(string: "ical://")
        }
        return URL(string: "ical://ekevent/\(encoded)?method=show&options=more")
    }
}

/// Google Calendar on the web, at the day of an event. The event's own page needs an
/// identifier EventKit doesn't give.
enum GoogleCalendarLink {
    static func url(day: Date, account: String?, calendar: Calendar = Calendar(identifier: .gregorian)) -> URL? {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        var link = URLComponents(string: "https://calendar.google.com/calendar/r/day/\(year)/\(month)/\(day)")
        // Several accounts can be signed in in the browser.
        if let account, account.contains("@") { link?.queryItems = [URLQueryItem(name: "authuser", value: account)] }
        return link?.url
    }
}

/// Texts for agenda rows in the expanded notch and desktop.
enum AgendaRowText {
    static func subtitle(for item: Meeting, now: Date = Date(), calendar: Calendar = .current) -> String {
        var parts: [String] = []
        if item.isAllDay {
            parts.append("All day")
        } else {
            let start = NotchAgendaFormatter.clockText(item.startDate, calendar: calendar)
            let end = NotchAgendaFormatter.clockText(item.endDate, calendar: calendar)
            let day: String
            if calendar.isDate(item.startDate, inSameDayAs: now) {
                day = ""
            } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
                      calendar.isDate(item.startDate, inSameDayAs: tomorrow) {
                day = "Tomorrow "
            } else {
                let formatter = DateFormatter()
                formatter.calendar = calendar
                formatter.timeZone = calendar.timeZone
                formatter.locale = AppLanguage.locale
                formatter.dateFormat = "EEE d MMM"
                day = "\(formatter.string(from: item.startDate)) "
            }
            parts.append("\(day)\(start)–\(end)")
        }
        if let location = item.location, item.meetingURL == nil || !location.contains("://") {
            parts.append(location)
        } else if let calendarTitle = item.calendarTitle {
            parts.append(calendarTitle)
        }
        if item.isSuggestion { parts.append("Suggested from Mail") }
        return parts.joined(separator: " · ")
    }

    static func accessibilityLabel(for item: Meeting, now: Date = Date(), calendar: Calendar = .current) -> String {
        let action = item.meetingURL == nil ? "open in Calendar" : "join meeting"
        return "\(item.title), \(subtitle(for: item, now: now, calendar: calendar)), \(action)"
    }
}
