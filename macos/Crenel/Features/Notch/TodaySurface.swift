import AppKit
import SwiftUI

/// What the calendar can show right now. Every state but `.ready` is an empty state:
/// the gauge at rest, one sentence, one fix.
enum TodayCalendarState: Equatable, Sendable {
    /// Calendar is switched off in Settings.
    case off
    /// Access was never asked for.
    case connect
    /// The system dialog is open.
    case waiting
    /// Access was refused or is restricted.
    case accessOff
    /// The last refresh failed; `lastRefresh` is when the list was last read.
    case failed(lastRefresh: Date?)
    /// Access granted, first read still running.
    case reading
    /// Access granted, but there is no calendar on this Mac.
    case noCalendars
    /// Only empty iCloud or local calendars: Google or Outlook was never added.
    case needsAccount
    /// Events can be shown.
    case ready

    init(enabled: Bool, access: CalendarAccessState, snapshot: CalendarIntegrationSnapshot?) {
        guard enabled else {
            self = .off
            return
        }
        switch access {
        case .notDetermined: self = .connect
        case .requesting: self = .waiting
        case .denied, .restricted: self = .accessOff
        case .failed: self = .failed(lastRefresh: snapshot?.refreshedAt)
        case .authorized:
            guard let snapshot else {
                self = .reading
                return
            }
            self = snapshot.readableCalendarCount == 0 ? .noCalendars : snapshot.needsAccount ? .needsAccount : .ready
        }
    }
}


/// The single fix of each calendar empty state.
struct TodayCalendarFixes {
    var openPrivacySettings: () -> Void = {}
    var retry: () -> Void = {}
    var turnOn: () -> Void = {}
    var openAccounts: () -> Void = {}

    /// Wired to the running app.
    @MainActor static var live: TodayCalendarFixes {
        TodayCalendarFixes(
            openPrivacySettings: { (NSApp.delegate as? AppDelegate)?.openCalendarPrivacySettings() },
            retry: { (NSApp.delegate as? AppDelegate)?.refreshCalendar() },
            turnOn: {
                NotificationCenter.default.post(
                    name: .openDesktopSettings, object: nil, userInfo: ["category": SettingsCategory.calendar.rawValue]
                )
            },
            openAccounts: { (NSApp.delegate as? AppDelegate)?.openInternetAccountsSettings() }
        )
    }
}

/// "Today" while nothing is recording: the next event as one instrument, the shape of
/// the day on a ruler, then a timetable of what is left today and what comes later.
/// The console under the hero opens only when the call is near or on.
struct TodaySurface: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hudVisibility) private var hudVisibility
    let events: [Meeting]
    let emptyMessage: String
    let canRequestCalendarAccess: Bool
    let onRequestCalendarAccess: () -> Void
    let onOpenMeetingURL: (URL) -> Void
    let onStartRecording: () -> Void
    /// nil: derived from `canRequestCalendarAccess` (older call sites).
    var calendar: TodayCalendarState?
    var fixes: TodayCalendarFixes?
    /// The call Crenel sees running, with nothing recorded yet.
    var call: MeetingClientID?
    /// Opens an event's own page.
    var onDetails: ((Meeting) -> Void)?
    /// Asks for system audio before the call; nil when it is already allowed.
    var onPrepare: (() -> Void)?
    /// What setup left for later.
    var setup: TodaySetupLeft?
    /// A fixed clock, for renders and tests.
    var now: Date?
    /// Sweep the gauge once: only when the panel opens from closed.
    var ignite = false
    /// A row (its event id) or the hero (`TodaySurface.heroHoverID`) drawn as hovered, for renders.
    var previewHover: AnyHashable?
    static let heroHoverID: AnyHashable = "today.hero"
    @State private var appeared = false

    init(
        events: [Meeting],
        emptyMessage: String,
        canRequestCalendarAccess: Bool,
        onRequestCalendarAccess: @escaping () -> Void,
        onOpenMeetingURL: @escaping (URL) -> Void,
        onStartRecording: @escaping () -> Void,
        calendar: TodayCalendarState? = nil,
        fixes: TodayCalendarFixes? = nil,
        call: MeetingClientID? = nil,
        onDetails: ((Meeting) -> Void)? = nil,
        onPrepare: (() -> Void)? = nil,
        setup: TodaySetupLeft? = nil,
        now: Date? = nil,
        ignite: Bool = false,
        previewHover: AnyHashable? = nil
    ) {
        self.events = events
        self.emptyMessage = emptyMessage
        self.canRequestCalendarAccess = canRequestCalendarAccess
        self.onRequestCalendarAccess = onRequestCalendarAccess
        self.onOpenMeetingURL = onOpenMeetingURL
        self.onStartRecording = onStartRecording
        self.calendar = calendar
        self.fixes = fixes
        self.call = call
        self.onDetails = onDetails
        self.onPrepare = onPrepare
        self.setup = setup
        self.now = now
        self.ignite = ignite
        self.previewHover = previewHover
    }

    var body: some View {
        Group {
            if let now {
                content(now: now)
            } else {
                TimelineView(HudPausableSchedule(from: .now, by: 15, paused: hudVisibility?.isHidden == true)) { context in
                    content(now: context.date)
                }
            }
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let agenda = TodayAgenda(events: events, now: now)
        let state = calendar ?? (canRequestCalendarAccess ? .connect : .ready)
        VStack(spacing: 0) {
            DriveAgenda(agenda: agenda, now: now, compact: true, state: state, fixes: fixes ?? .live,
                        connect: onRequestCalendarAccess, join: onOpenMeetingURL, record: onStartRecording,
                        call: call, onDetails: onDetails, onPrepare: onPrepare, setup: setup, previewHover: previewHover)
        }.padding(.horizontal, 10).padding(.top, 4)
    }
}

struct DriveDial: View {
    let minutes: Int
    var active = false
    var width: CGFloat = 240
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var lit = false

    var body: some View {
        let scale = minutes > 30 ? 60 : 30
        let factor = width / 240
        ZStack(alignment: .top) {
            Canvas { context, _ in
                context.scaleBy(x: factor, y: factor)
                for i in 0...60 {
                    let angle = Double(i * 4 - 120) * .pi / 180
                    let major = i % 10 == 0
                    let on = i * scale <= minutes * 60
                    func point(_ r: CGFloat) -> CGPoint {
                        CGPoint(x: 120 + r * sin(angle), y: 111 - r * cos(angle))
                    }
                    var tick = Path()
                    tick.move(to: point(major ? 79 : 85))
                    tick.addLine(to: point(96))
                    context.stroke(tick, with: .color(Color(hud: on ? 0xFFB454 : major ? 0xA7A49F : 0x525150)), lineWidth: major ? 2.6 : 2)
                    if on {
                        var dot = Path()
                        dot.move(to: point(99))
                        dot.addLine(to: point(101))
                        context.stroke(dot, with: .color(Color(hud: 0xFFAD42)), lineWidth: 4.3)
                    }
                    if major {
                        context.draw(Text("\(i * scale / 60)").font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(hud: on ? 0xFFC37A : 0xAAA7A2)), at: point(67))
                    }
                }
            }.opacity(lit || reduced ? 1 : 0.5)
            HudSegmentDigits(String(format: "%02d", minutes), height: 50 * factor, color: Color(hud: 0xFFB352))
                .padding(.top, 82 * factor)
            Text(active ? "min left" : "min").font(.system(size: 11 * factor, weight: .medium))
                .foregroundStyle(Color(hud: 0xE4AD6C)).padding(.top, 146 * factor)
        }.frame(width: width, height: 184 * factor)
        .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.42)) { lit = true } }
        .accessibilityElement(children: .ignore).accessibilityLabel(active ? "\(minutes) minutes left" : "In \(minutes) minutes")
    }
}

struct DriveAgenda: View {
    let agenda: TodayAgenda
    let now: Date
    let compact: Bool
    let state: TodayCalendarState
    let fixes: TodayCalendarFixes
    let connect: () -> Void
    let join: (URL) -> Void
    let record: () -> Void
    var recording = false
    var call: MeetingClientID?
    var onDetails: ((Meeting) -> Void)?
    var onPrepare: (() -> Void)?
    var setup: TodaySetupLeft?
    var previewHover: AnyHashable?
    @Environment(\.crenelActions) private var actions
    @State private var detail: Meeting?

    /// Invitations still open; in the notch they get a row of their own.
    private var invites: [Meeting] { compact ? agenda.today.filter { $0.responseStatus == .pending } : [] }
    private var rest: [Meeting] { compact ? agenda.today.filter { $0.responseStatus != .pending } : agenda.today }

    /// The empty day already offers its own way to the calendar.
    private var setupParts: [SetupPart] {
        guard let setup else { return [] }
        return setup.parts.filter { $0 != .calendar || state == .ready }
    }

    private func show(_ event: Meeting) {
        if let onDetails { onDetails(event) } else { detail = event }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if !recording {
                if let event = agenda.focus {
                    hero(event).driveHero(compact: compact)
                        .overlay {
                            if previewHover == TodaySurface.heroHoverID {
                                RoundedRectangle(cornerRadius: 15).strokeBorder(Hud.Ink.ink3)
                            }
                        }
                        .modifier(EventActions(event: event, join: event.meetingURL.map { url in { join(url) } }, onStartRecording: recording ? nil : record))
                } else if let call {
                    callHero(call).driveHero(compact: compact)
                } else if compact {
                    TodayBlankHero(state: state, onConnect: connect, fixes: fixes).driveHero(compact: true, hugs: true)
                } else {
                    TodayEmptyState(state: state, onConnect: connect, fixes: fixes).driveHero(compact: compact, hugs: true)
                }
            }
            if !invites.isEmpty {
                VStack(spacing: 10) { ForEach(invites) { invite($0) } }.padding(.top, -3)
            }
            if recording, let event = agenda.focus, event.startDate > now {
                group("Up next", [event])
            }
            if !rest.isEmpty { group("Later today", rest) }
            // Above the other days, so a long list never pushes Record out of the notch.
            if compact { controls.padding(.top, -9) }
            if compact, !recording, !setupParts.isEmpty, let setup {
                TodaySetupLine(parts: setupParts, resume: setup.resume, dismiss: setup.dismiss).padding(.top, -14)
            }
            if !agenda.later.isEmpty { group("Upcoming", agenda.later) }
        }
        .popover(item: $detail) { event in
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    HudIconButton(.chevronLeft, help: "Back") { detail = nil }
                    Text(event.title).hud(.hero)
                }
                Text(TodayText.dayAndTime(event, now: now) + " – " + DesktopFormat.clock(event.endDate)).hud(.body)
                if let location = event.location { Text(location).textSelection(.enabled) }
                if let calendar = event.calendarTitle { Text(calendar).hud(.meta) }
                if event.responseStatus == .pending { Text("Awaiting your response").hud(.label, Hud.Ink.signal) }
                if let organizer = event.organizer { Text("Organizer · \(organizer)").hud(.meta) }
                if !event.attendees.isEmpty { Text(event.attendees.joined(separator: ", ")).hud(.read).lineLimit(5) }
                HStack {
                    HudButton("Open in Calendar", glyph: .calendar) { detail = nil; actions.openInCalendar(event) }
                    if let url = event.meetingURL {
                        HudButton("Join meeting", glyph: .video, kind: .primary) { detail = nil; join(url) }
                    }
                }
            }.padding(22).frame(width: 405)
        }
    }

    private var controls: some View {
        HStack {
            HudButton("Dictate", glyph: .mic, kind: .ghost, action: actions.dictation.toggleHandsFree)
                .padding(.leading, -12)
            Spacer()
            // In a call the hero already carries the one Record.
            if call == nil {
                HudButton("Record", lamp: .red, action: record).hudShortcut("r", modifiers: .command)
            }
        }
    }

    private func hero(_ event: Meeting) -> some View {
        let active = event.startDate <= now
        let minutes = TodayText.minutes((active ? event.endDate : event.startDate).timeIntervalSince(now))
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: compact ? 8 : 11) {
                HStack(spacing: 7) {
                    HudIcon(call == nil ? .calendar : .video, size: 16, solid: true)
                    Text(call != nil ? "In a call" : active ? "Happening now" : "Up next")
                }.hud(.label, Hud.Ink.signal)
                Text(event.title).font(.system(size: compact ? 19 : 24, weight: .semibold)).tracking(compact ? -0.5 : 0)
                    .foregroundStyle(.white).lineLimit(1).help(event.title)
                let venue = DesktopFormat.venue(event) ?? event.location ?? event.calendarTitle
                let start = Calendar.current.isDate(event.startDate, inSameDayAs: now)
                    ? DesktopFormat.clock(event.startDate) : TodayText.dayAndTime(event, now: now)
                Text(start + " – " + DesktopFormat.clock(event.endDate) + (venue.map { "  ·  " + $0 } ?? ""))
                    .hud(.meta, Hud.Ink.ink2).lineLimit(1)
                HStack(spacing: 7) {
                    if call != nil {
                        recordCall
                    } else if let url = event.meetingURL {
                        HudButton(compact ? "Join" : "Join meeting", glyph: .video, kind: .primary) { join(url) }
                            .hudShortcut("j", modifiers: .command)
                        if let onPrepare, !setupParts.contains(.sound) {
                            HudButton("Prepare to record", action: onPrepare)
                                .help("Allow system audio before the call starts")
                        }
                    } else if compact, event.location != nil {
                        HudButton("Location", glyph: .place, kind: .primary) { show(event) }
                    } else {
                        HudButton("Open in Calendar", glyph: .calendar, kind: .primary) { actions.openInCalendar(event) }
                    }
                    HudIconButton(.more, framed: true, help: "Meeting details") { show(event) }
                }.padding(.top, 6)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if minutes <= 60 {
                DriveDial(minutes: minutes, active: active, width: compact ? 166 : 240)
                    .padding(.vertical, compact ? -7 : -22)
            } else {
                HudSegmentDigits(ClockText.digits(active ? event.endDate : event.startDate), height: 34, color: Hud.Ink.signal)
            }
        }
    }

    private var recordCall: some View {
        HudButton("Record the call", glyph: .mic, kind: .primary, action: record).hudShortcut("r", modifiers: .command)
    }

    /// A call that isn't in the calendar.
    private func callHero(_ call: MeetingClientID) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 11) {
            HStack(spacing: 7) {
                HudIcon(.video, size: 16, solid: true)
                Text("In a call")
            }.hud(.label, Hud.Ink.signal)
            Text(verbatim: NotchClosedText.clientName(call)).font(.system(size: compact ? 19 : 24, weight: .semibold)).foregroundStyle(.white)
            Text("Not in your calendar.").hud(.meta, Hud.Ink.ink2)
            recordCall.padding(.top, 6)
        }
    }

    /// macOS lets apps read invitations but not answer them, so the answer is one click away.
    private func invite(_ event: Meeting) -> some View {
        HStack(spacing: 10) {
            HudIcon(.calendar, size: 16).foregroundStyle(Hud.Ink.ink2).frame(maxHeight: .infinity, alignment: .top).padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: event.title).hud(.label, Hud.Ink.ink1).lineLimit(1)
                Text(verbatim: "\(event.isAllDay ? String(localized: "All day") : DesktopFormat.clock(event.startDate)) · \(String(localized: "Awaiting your answer"))")
                    .hud(.meta).lineLimit(1)
            }
            Spacer(minLength: 8)
            HudButton("Details", kind: .ghost) { show(event) }
            HudButton("Answer in Calendar") { actions.openInCalendar(event) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 42)
        .accessibilityElement(children: .contain)
    }

    private func group(_ title: LocalizedStringKey, _ events: [Meeting]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: compact ? 15 : 17, weight: .semibold)).foregroundStyle(Hud.Ink.ink1).padding(.bottom, compact ? 10 : 7)
            ForEach(events) { event in
                Button { show(event) } label: {
                    HStack(spacing: 12) {
                        Text(verbatim: TodayText.rowTime(event, now: now))
                            .monospacedDigit().frame(width: Calendar.current.isDate(event.startDate, inSameDayAs: now) ? 46 : 93, alignment: .leading)
                        let hex = event.calendarColorHex?.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                        Capsule().fill(Color(hud: UInt32(hex ?? "", radix: 16) ?? 0x86AAFF)).frame(width: 3, height: 17)
                        Text(event.title).foregroundStyle(Hud.Ink.ink1).lineLimit(1)
                        if event.responseStatus == .pending { HudIcon(.bell).foregroundStyle(Hud.Ink.signal) }
                        Spacer(minLength: 2)
                        if let venue = DesktopFormat.venue(event) ?? event.location ?? event.calendarTitle {
                            HStack(spacing: 6) {
                                HudIcon(event.meetingURL == nil ? .place : .video, size: 16)
                                Text(venue).lineLimit(1).hud(.meta)
                            }.fixedSize(horizontal: false, vertical: true).layoutPriority(-1)
                        }
                    }.font(.system(size: 14)).foregroundStyle(Hud.Ink.ink2).frame(height: compact ? 43 : 46)
                }.buttonStyle(DriveRowStyle(selected: previewHover == AnyHashable(event.id))).driveRule(event.id != events.last?.id)
                    .modifier(EventActions(event: event, join: event.meetingURL.map { url in { join(url) } }, onStartRecording: recording ? nil : record))
            }
        }
    }
}

/// The parts of setup that are still open, and the two answers to them.
struct TodaySetupLeft {
    var parts: [SetupPart]
    var resume: () -> Void = {}
    var dismiss: () -> Void = {}
}

/// One line that goes back into setup; its icons say what is missing.
struct TodaySetupLine: View {
    let parts: [SetupPart]
    let resume: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            NotchLine(nil, String(localized: "Finish setup"), size: .single, action: resume) {
                HStack(spacing: 10) {
                    ForEach(parts, id: \.self) { HudIcon(glyph($0), size: 16) }
                    HudIcon(.chevronRight, size: 14)
                }
                .foregroundStyle(Hud.Ink.ink2)
            }
            .accessibilityValue(parts.map(name).joined(separator: ", "))
            HudIconButton(.close, small: true, help: "Don’t show again", action: dismiss).padding(.trailing, -6)
        }
    }

    private func glyph(_ part: SetupPart) -> HudGlyph {
        switch part {
        case .calendar: .calendar
        case .sound: .speaker
        case .dictation: .mic
        }
    }

    private func name(_ part: SetupPart) -> String {
        switch part {
        case .calendar: String(localized: "Calendar")
        case .sound: String(localized: "Call sound")
        case .dictation: String(localized: "Dictation")
        }
    }
}

struct TodayAgenda {
    let focus: Meeting?
    let today: [Meeting]
    let later: [Meeting]
    /// Timed events of today, the hero included, for the ruler.
    let rulerEvents: [Meeting]

    var hasRows: Bool { !today.isEmpty || (focus != nil && !later.isEmpty) }

    init(events: [Meeting], now: Date, calendar: Calendar = .current) {
        let upcoming = events
            .filter { $0.endDate > now }
            .sorted { ($0.isAllDay ? 1 : 0, $0.startDate) < ($1.isAllDay ? 1 : 0, $1.startDate) }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let next = upcoming.first { !$0.isAllDay }
        let focus = next.flatMap { event in
            calendar.isDate(event.startDate, inSameDayAs: now) || event.startDate <= now
                || calendar.isDate(event.startDate, inSameDayAs: tomorrow) ? event : nil
        }
        let rest = upcoming.filter { $0.id != focus?.id }
        func isToday(_ event: Meeting) -> Bool {
            calendar.isDate(event.startDate, inSameDayAs: now) || event.startDate <= now
        }
        self.focus = focus
        today = rest.filter(isToday)
        later = rest.filter { !isToday($0) }.sorted { $0.startDate < $1.startDate }
        rulerEvents = events.filter { !$0.isAllDay && calendar.isDate($0.startDate, inSameDayAs: now) }
    }
}

/// The day ruler's scale: 08–20, widened by whole hours when now or an event falls
/// outside it.
struct TodayRulerScale {
    let span: ClosedRange<Double>
    let now: Double
    let events: [HudDayRuler.Event]

    init(agenda: TodayAgenda, now date: Date, calendar: Calendar = .current) {
        func hours(_ value: Date) -> Double {
            let startOfDay = calendar.startOfDay(for: date)
            return min(24, max(0, value.timeIntervalSince(startOfDay) / 3_600))
        }
        let nowHours = hours(date)
        var lower = 8.0, upper = 20.0
        var blocks: [HudDayRuler.Event] = []
        for event in agenda.rulerEvents {
            let start = hours(event.startDate), end = max(hours(event.endDate), start + 0.25)
            lower = min(lower, start.rounded(.down))
            upper = max(upper, min(24, end.rounded(.up)))
            let kind: HudDayRuler.Event.Kind
            if event.id == agenda.focus?.id {
                let untilStart = event.startDate.timeIntervalSince(date)
                kind = untilStart <= 10 * 60 ? .amber : .focus
            } else if event.responseStatus == .pending {
                kind = .invite
            } else if event.kind == .event || event.responseStatus == .tentative || event.isSuggestion {
                kind = .dim
            } else {
                kind = .normal
            }
            blocks.append(HudDayRuler.Event(start, end, kind))
        }
        lower = min(lower, nowHours.rounded(.down))
        upper = max(upper, min(24, nowHours.rounded(.up)))
        span = lower...upper
        now = nowHours
        events = blocks
    }
}

/// Strings of the Today surface.
enum TodayText {
    /// "Wed" within the week, "12 Nov" further out.
    static func dayWord(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        return HudFormat.cached(days < 7 ? "EEE" : "d MMM", date: date, calendar: calendar)
    }

    /// "Wed 10:00", or "Wed" for an all-day event.
    static func dayAndTime(_ event: Meeting, now: Date) -> String {
        let day = dayWord(event.startDate, now: now)
        return event.isAllDay ? day : "\(day) \(HudFormat.clock(event.startDate))"
    }

    /// The time column of a row: "14:30" today, "Thu 18:30" on another day. An all-day
    /// event says "All day" once it has begun and its day before that.
    static func rowTime(_ event: Meeting, now: Date) -> String {
        if Calendar.current.isDate(event.startDate, inSameDayAs: now) || (event.isAllDay && event.startDate <= now) {
            return event.isAllDay ? String(localized: "All day") : DesktopFormat.clock(event.startDate)
        }
        return dayAndTime(event, now: now)
    }

    /// "in 3 h 48", "in 2 h".
    static func distance(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int((interval / 60).rounded(.up)))
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "in \(rest) min" }
        return rest == 0 ? "in \(hours) h" : "in \(hours) h \(String(format: "%02d", rest))"
    }

    /// Whole minutes, rounded up, never below 1.
    static func minutes(_ interval: TimeInterval) -> Int {
        max(1, Int((interval / 60).rounded(.up)))
    }
}

/// A click on an event does nothing: joining is the Join button that shows on hover.
/// The context menu holds the rest.
private struct EventActions: ViewModifier {
    @Environment(\.crenelActions) private var actions
    let event: Meeting
    let join: (() -> Void)?
    let onStartRecording: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .contextMenu {
                if let url = event.meetingURL, let join {
                    Button("Join meeting", action: join)
                    Button("Copy link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    }
                    Button("Open in Calendar") { actions.openInCalendar(event) }
                    if let onStartRecording {
                        Divider()
                        Button("Record now", action: onStartRecording)
                    }
                } else {
                    Button("Open in Calendar") { actions.openInCalendar(event) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(AgendaRowText.accessibilityLabel(for: event))
            .accessibilityActions {
                if let join {
                    Button("Join meeting", action: join)
                }
                Button("Open in Calendar") { actions.openInCalendar(event) }
                if let onStartRecording { Button("Record now", action: onStartRecording) }
            }
    }
}

/// The one Record on Today. It always ends the top row (the hero's, the empty state's or
/// "Nothing else today"), with or without a meeting, and stays there when the console opens.
// MARK: - Console

/// What the console says and which of the call's two actions it offers.
struct TodayConsoleModel: Equatable {
    enum Note: Equatable {
        /// Before the start: Crenel offers to record when the call begins.
        case willAsk
        /// The meeting runs and nothing is being recorded.
        case notRecorded
    }

    let note: Note
    let canJoin: Bool

    /// nil when the console stays closed: the event is further than 10 minutes away.
    init?(focus: Meeting?, now: Date) {
        guard let focus, focus.startDate.timeIntervalSince(now) <= 10 * 60, focus.endDate > now,
              focus.isMeetingLike || focus.meetingURL != nil else { return nil }
        note = focus.startDate <= now ? .notRecorded : .willAsk
        canJoin = focus.meetingURL != nil
    }
}

/// The notch's hero with nothing in it: a name, a sentence and, when something is
/// missing, the one button that fixes it.
private struct TodayBlankHero: View {
    let state: TodayCalendarState
    let onConnect: () -> Void
    let fixes: TodayCalendarFixes

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 19, weight: .semibold)).tracking(-0.5).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                if state == .waiting { HudStatusShape(.warn, loop: .blink) }
                if state == .reading { HudBusy() }
                Text(verbatim: sentence).hud(.label, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
            }
            if let fix {
                HudButton(fix.0, glyph: fix.1, kind: .primary, action: fix.2).hudShortcut(.defaultAction).padding(.top, 10)
            }
        }
        .accessibilityElement(children: .contain)
    }

    static let accountSentence = String(localized: "Crenel shows the calendars on this Mac. If you use Google, Notion or Outlook, add that account.")

    private var title: LocalizedStringKey {
        switch state {
        case .ready: "Nothing today"
        case .failed: "Couldn’t read the calendar"
        case .noCalendars: "No calendars on this Mac"
        case .needsAccount: "No meetings found"
        case .off, .connect, .waiting, .accessOff, .reading: "Today"
        }
    }

    private var sentence: String {
        switch state {
        case .ready: String(localized: "The rest of the day is free.")
        case .off, .connect, .accessOff: String(localized: "See your meetings and invitations here.")
        case .waiting: String(localized: "macOS is asking for calendar access.")
        case .reading: String(localized: "Reading your calendar…")
        case .noCalendars: String(localized: "Add an account in Internet Accounts.")
        case .needsAccount: Self.accountSentence
        case .failed(let last):
            last.map { String(localized: "Showing what was there at \(HudFormat.clock($0)).") }
                ?? String(localized: "Your recordings aren’t affected.")
        }
    }

    private var fix: (LocalizedStringKey, HudGlyph, () -> Void)? {
        switch state {
        case .connect: ("Connect calendar", .calendar, onConnect)
        case .accessOff: ("Open calendar settings", .calendar, fixes.openPrivacySettings)
        case .off: ("Turn on calendar", .calendar, fixes.turnOn)
        case .noCalendars, .needsAccount: ("Add account", .link, fixes.openAccounts)
        case .failed: ("Try again", .repeats, fixes.retry)
        case .ready, .waiting, .reading: nil
        }
    }
}

/// One instrument at rest, one sentence, one fix at the trailing edge.
private struct TodayEmptyState: View {
    let state: TodayCalendarState
    let onConnect: () -> Void
    let fixes: TodayCalendarFixes


    var body: some View {
        HStack(alignment: .center, spacing: Hud.Layout.edge) {

            VStack(alignment: .leading, spacing: Hud.Layout.pair) {
                Text(title).hudTrimmed(.title)
                if let detail {
                    Text(verbatim: detail).hud(.meta).fixedSize(horizontal: false, vertical: true).hudTrim(.meta)
                }
                if state == .waiting {
                    HStack(spacing: 8) {
                        HudStatusShape(.warn, loop: .blink)
                        Text("System dialog is open").hudTrimmed(.meta)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            fix

        }
        .padding(.horizontal, Hud.Layout.rowPad)
        .accessibilityElement(children: .contain)
    }

    private var gaugeStatus: HudStatus? {
        switch state {
        case .failed: .err
        case .accessOff: .off
        default: nil
        }
    }

    private var title: LocalizedStringKey {
        switch state {
        case .off: "Calendar is off"
        case .connect: "Your calendar isn’t connected"
        case .waiting: "Waiting for calendar access"
        case .accessOff: "Calendar access is off"
        case .failed: "Couldn’t refresh calendars"
        case .reading: "Reading calendars"
        case .noCalendars: "No calendars on this Mac"
        case .needsAccount: "No meetings found"
        case .ready: "Nothing else today"
        }
    }

    private var detail: String? {
        switch state {
        case .connect, .accessOff, .waiting:
            String(localized: "Meetings and their countdown appear here.")
        case .failed(let lastRefresh):
            lastRefresh.map { "Showing what was there at \(HudFormat.clock($0))." }
        case .noCalendars:
            String(localized: "Add an account in Internet Accounts.")
        case .needsAccount:
            TodayBlankHero.accountSentence
        case .off, .reading, .ready:
            nil
        }
    }

    @ViewBuilder
    private var fix: some View {
        switch state {
        case .connect:
            HudButton("Connect", key: "↩", kind: .primary, size: .small, action: onConnect)
                .hudShortcut(.defaultAction)
        case .accessOff:
            HudButton("Privacy settings", glyph: .link, size: .small, action: fixes.openPrivacySettings)
        case .failed:
            HudButton("Try again", size: .small, action: fixes.retry)
        case .off:
            HudButton("Turn on", size: .small, action: fixes.turnOn)
        case .noCalendars, .needsAccount:
            HudButton("Add account", glyph: .link, size: .small, action: fixes.openAccounts)
        case .reading:
            // Nothing to fix: the working shape sits where the fix would.
            HudBusy().padding(.trailing, 10)
        case .waiting, .ready:
            EmptyView()
        }
    }
}

// MARK: - Kind

/// What kind of event this is: a call, a place, or a plain calendar entry.
struct MeetingKindIcon: View {
    let meeting: Meeting
    var tint: Color = Hud.Ink.text3

    var body: some View {
        Group {
            if meeting.meetingURL != nil {
                HudIcon(.video)
            } else if meeting.location?.isEmpty == false {
                HudIcon(.place)
            } else {
                HudIcon(.calendar)
            }
        }
        .foregroundStyle(tint)
    }
}

extension Meeting {
    /// The shortest word for where it happens: the call service, or the place.
    var venueWord: String? {
        if let host = meetingURL?.host()?.lowercased() {
            if host.contains("meet.google") { return "Google Meet" }
            if host.contains("zoom") { return "Zoom" }
            if host.contains("teams") { return "Teams" }
            if host.contains("webex") { return "Webex" }
            if host.contains("whereby") { return "Whereby" }
            if host.contains("facetime") || host.contains("apple.com") { return "FaceTime" }
            return host.replacingOccurrences(of: "www.", with: "")
        }
        if let location, !location.isEmpty, !location.contains("://") { return location }
        return calendarTitle
    }
}

extension Color {
    /// "#RRGGBB" calendar colours from EventKit.
    init?(crenelHex hex: String) {
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}
