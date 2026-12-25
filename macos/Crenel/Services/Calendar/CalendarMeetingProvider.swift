import CoreGraphics
import EventKit
import Foundation

protocol CalendarMeetingProviding: Sendable {
    func selectCalendars(_ ids: [String]?) async
    func authorizationState() async -> CalendarAccessState
    func requestAccess() async throws -> Bool
    func query(from startDate: Date, to endDate: Date) async throws -> CalendarMeetingQueryResult
}

extension CalendarMeetingProviding {
    func selectCalendars(_ ids: [String]?) async {}
}

actor EventKitMeetingProvider: CalendarMeetingProviding {
    private var eventStore: EKEventStore
    private let urlMatcher: MeetingURLMatcher
    private var selectedCalendarIDs: [String]?
    /// An event store made before calendar access was granted keeps returning no
    /// calendars, and `reset()` does not always revive it; only a relaunch did. The store
    /// is replaced the first time access is seen, whichever path granted it (the system
    /// prompt, onboarding, or a switch flipped in System Settings).
    private var storeCreatedWithAccess: Bool
    private var lastEmptyStoreRebuild: Date?

    func selectCalendars(_ ids: [String]?) async { selectedCalendarIDs = ids }

    init(urlMatcher: MeetingURLMatcher = MeetingURLMatcher()) {
        self.eventStore = EKEventStore()
        self.urlMatcher = urlMatcher
        self.storeCreatedWithAccess = EventKitAccess.hasFullAccess(.event)
    }

    static func hasFullAccess(_ status: EKAuthorizationStatus) -> Bool {
        status == .fullAccess || status == .authorized
    }

    /// A store made right after the grant can also come up empty while the calendar daemon
    /// loads its accounts, which kept the agenda blank for minutes. With access granted, a
    /// store that sees no calendars is replaced at most every 30 s until one shows up.
    private func replaceStoreIfCreatedWithoutAccess() {
        guard EventKitAccess.hasFullAccess(.event) else { return }
        if !storeCreatedWithAccess {
            eventStore = EKEventStore()
            storeCreatedWithAccess = true
            lastEmptyStoreRebuild = Date()
            return
        }
        guard eventStore.calendars(for: .event).isEmpty else { return }
        let now = Date()
        if let lastEmptyStoreRebuild, now.timeIntervalSince(lastEmptyStoreRebuild) < 30 { return }
        eventStore = EKEventStore()
        lastEmptyStoreRebuild = now
    }

    func authorizationState() -> CalendarAccessState {
        switch EventKitAccess.status(for: .event) {
        case .notDetermined:
            .notDetermined
        case .restricted:
            .restricted
        case .denied, .writeOnly:
            .denied
        case .authorized, .fullAccess:
            .authorized
        @unknown default:
            .denied
        }
    }

    func requestAccess() async throws -> Bool {
        let granted = try await eventStore.requestFullAccessToEvents()
        if granted {
            EventKitAccess.markGranted(.event)
            replaceStoreIfCreatedWithoutAccess()
        }
        return granted
    }

    func query(
        from startDate: Date,
        to endDate: Date
    ) -> CalendarMeetingQueryResult {
        replaceStoreIfCreatedWithoutAccess()
        eventStore.refreshSourcesIfNecessary()
        let allCalendars = eventStore.calendars(for: .event)
        let calendars = allCalendars.filter { selectedCalendarIDs?.contains($0.calendarIdentifier) ?? true }
        let predicate = eventStore.predicateForEvents(
            withStart: startDate,
            end: endDate,
            calendars: calendars
        )
        let events = calendars.isEmpty ? [] : eventStore.events(matching: predicate)
        let meetings = CalendarEventClassifier.deduplicatedMeetings(
            events
                .filter(isRelevantEvent)
                .compactMap(makeMeeting)
        )

        return CalendarMeetingQueryResult(
            meetings: meetings,
            sources: sourceSummaries(for: allCalendars),
            scannedEventCount: events.count,
            calendars: allCalendars.map {
                CalendarChoice(id: $0.calendarIdentifier, title: $0.title, account: summary(of: $0.source, count: 0).title)
            }.sorted { ($0.account ?? "", $0.title) < ($1.account ?? "", $1.title) },
            hasOwnEvents: events.contains { $0.calendar.type != .subscription && $0.calendar.type != .birthday }
        )
    }

    private func isRelevantEvent(_ event: EKEvent) -> Bool {
        guard event.status != .canceled else { return false }
        return CalendarEventClassifier.isVisible(
            responseStatus: currentUserParticipantStatus(event)
        )
    }

    private func currentUserParticipantStatus(_ event: EKEvent) -> EKParticipantStatus? {
        event.attendees?.first(where: \.isCurrentUser)?.participantStatus
    }

    private func makeMeeting(from event: EKEvent) -> Meeting? {
        guard let startDate = event.startDate, let endDate = event.endDate, startDate <= endDate else { return nil }
        let meetingURL = urlMatcher.firstMeetingURL(
            explicitURL: event.url,
            location: event.location,
            notes: event.notes
        )
        let others = event.attendees?.filter { !$0.isCurrentUser } ?? []
        let otherAttendeeCount = others.count
        let kind = CalendarEventClassifier.kind(
            hasMeetingURL: meetingURL != nil,
            otherAttendeeCount: otherAttendeeCount
        )

        let occurrence = event.occurrenceDate ?? startDate
        let sourceIdentifier = [
            event.calendar.calendarIdentifier,
            event.eventIdentifier ?? "event",
            String(occurrence.timeIntervalSince1970)
        ].joined(separator: "|")

        return Meeting(
            id: MeetingStableIdentifier.uuid(for: sourceIdentifier),
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                ?? (kind == .event ? "Untitled event" : "Untitled meeting"),
            startDate: startDate,
            endDate: endDate,
            meetingURL: meetingURL,
            calendarIdentifier: event.calendar.calendarIdentifier,
            externalIdentifier: sourceIdentifier,
            kind: kind,
            isAllDay: event.isAllDay,
            responseStatus: CalendarEventClassifier.responseStatus(
                currentUserParticipantStatus(event)
            ),
            location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
            calendarTitle: event.calendar.title,
            calendarColorHex: event.calendar.cgColor.flatMap(CalendarEventClassifier.hexColor),
            isSuggestion: CalendarEventClassifier.isSuggestionCalendar(
                typeRawValue: event.calendar.type.rawValue
            ),
            eventIdentifier: event.eventIdentifier,
            attendees: CalendarEventClassifier.attendeeNames(others.map {
                (name: $0.name, url: $0.url, isPerson: $0.participantType != .room && $0.participantType != .resource)
            }),
            organizer: event.organizer.flatMap { organizer in
                organizer.isCurrentUser ? nil : CalendarEventClassifier.participantName(name: organizer.name, url: organizer.url)
            },
            webURL: isFromGoogle(event) ? GoogleCalendarLink.url(day: startDate, account: event.calendar.source.title) : nil
        )
    }

    /// Accounts added under a work address carry only that address as their name; the
    /// event's own identifier still says Google.
    private func isFromGoogle(_ event: EKEvent) -> Bool {
        guard let source = event.calendar.source else { return false }
        return switch accountKind(for: source) {
        case .google: true
        case .calDAV: source.title.contains("@") && event.calendarItemExternalIdentifier?.contains("@google.com") == true
        default: false
        }
    }

    private func sourceSummaries(for calendars: [EKCalendar]) -> [CalendarSourceSummary] {
        let order = CalendarAccountKind.allCases
        return Dictionary(grouping: calendars.filter { $0.source != nil }) { $0.source.sourceIdentifier }
            .values.compactMap { group in group.first.map { summary(of: $0.source, count: group.count) } }
            .sorted { lhs, rhs in
                let left = order.firstIndex(of: lhs.kind) ?? 0, right = order.firstIndex(of: rhs.kind) ?? 0
                return left == right ? lhs.title < rhs.title : left < right
            }
    }

    private func summary(of source: EKSource?, count: Int) -> CalendarSourceSummary {
        guard let source else { return CalendarSourceSummary(kind: .other, calendarCount: count) }
        let kind = accountKind(for: source)
        // macOS names its own sources "Default" and "Other"; those say less than the kind.
        let isAccount = [.google, .iCloud, .exchange, .calDAV].contains(kind)
        return CalendarSourceSummary(kind: kind, calendarCount: count, name: isAccount ? source.title.nonEmpty : nil)
    }

    private func accountKind(for source: EKSource) -> CalendarAccountKind {
        let normalizedTitle = source.title.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        if normalizedTitle.contains("google") || normalizedTitle.contains("gmail") {
            return .google
        }
        // EventKit reports iCloud as CalDAV.
        if normalizedTitle == "icloud" { return .iCloud }

        return switch source.sourceType {
        case .local: .local
        case .exchange: .exchange
        case .calDAV: .calDAV
        case .mobileMe: .iCloud
        case .subscribed: .subscribed
        case .birthdays: .other
        @unknown default: .other
        }
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}

/// Pure EventKit-to-domain rules, kept separate so they can be unit tested.
enum CalendarEventClassifier {
    /// `EKCalendarType` 5 is the undocumented "Siri Suggestions" calendar, which holds
    /// events Siri found in Mail and Messages.
    static let siriSuggestionsCalendarTypeRawValue = 5

    static func deduplicatedMeetings(_ meetings: [Meeting]) -> [Meeting] {
        struct LinkedOccurrence: Hashable {
            let url: URL
            let start: Date
            let end: Date
        }
        var seen = Set<LinkedOccurrence>()
        let byIdentity = meetings.sorted {
            ($0.calendarIdentifier ?? "", $0.eventIdentifier ?? "", $0.id.uuidString)
                < ($1.calendarIdentifier ?? "", $1.eventIdentifier ?? "", $1.id.uuidString)
        }
        return byIdentity.filter { meeting in
            guard let url = meeting.meetingURL else { return true }
            return seen.insert(LinkedOccurrence(url: url, start: meeting.startDate, end: meeting.endDate)).inserted
        }.sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
    }

    static func kind(hasMeetingURL: Bool, otherAttendeeCount: Int) -> CalendarItemKind {
        if hasMeetingURL { return .onlineMeeting }
        return otherAttendeeCount > 0 ? .meeting : .event
    }

    static func isVisible(responseStatus: EKParticipantStatus?) -> Bool {
        responseStatus != .declined
    }

    static func responseStatus(_ status: EKParticipantStatus?) -> CalendarResponseStatus {
        switch status {
        case .accepted, .completed, .delegated, .inProcess: .accepted
        case .tentative: .tentative
        case .pending: .pending
        case .declined, .unknown, .none: .none
        @unknown default: .none
        }
    }

    /// A participant as people read it: the calendar's name, else the address from the
    /// `mailto:` URL.
    static func participantName(name: String?, url: URL?) -> String? {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        guard let url, url.scheme?.lowercased() == "mailto" else { return nil }
        let address = String(url.absoluteString.dropFirst("mailto:".count))
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return address?.isEmpty == false ? address : nil
    }

    /// The other people invited, in calendar order: rooms and resources left out, each
    /// name once.
    static func attendeeNames(_ participants: [(name: String?, url: URL?, isPerson: Bool)]) -> [String] {
        var seen = Set<String>()
        return participants.compactMap { participant in
            guard participant.isPerson,
                  let name = participantName(name: participant.name, url: participant.url),
                  seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }
    }

    static func isSuggestionCalendar(typeRawValue: Int) -> Bool {
        typeRawValue == siriSuggestionsCalendarTypeRawValue
    }

    static func hexColor(_ color: CGColor) -> String? {
        guard let rgb = color.converted(
            to: CGColorSpace(name: CGColorSpace.sRGB)!,
            intent: .defaultIntent,
            options: nil
        ), let components = rgb.components, components.count >= 3 else { return nil }
        let channels = components.prefix(3).map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
}
