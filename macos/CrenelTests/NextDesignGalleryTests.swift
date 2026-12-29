import AppKit
import SwiftUI
import XCTest
@testable import Crenel

/// Every page of the open notch in the design's own scenes, drawn through the real panel.
/// With `/tmp/CrenelExportUIAudit` present the PNGs land in `artifacts/ui-audit/next`.
@MainActor
final class NextDesignGalleryTests: XCTestCase {
    private static let now = Date()

    private func at(_ minutes: Double) -> Date { Self.now.addingTimeInterval(minutes * 60) }

    private func state() -> AppState {
        let state = AppState()
        state.updateNotchPanelAvailableSize(CGSize(width: 1512, height: 940))
        state.updateCalendarAccessState(.authorized)
        state.updateCalendarIntegrationSnapshot(CalendarIntegrationSnapshot(
            sources: [.init(kind: .google, calendarCount: 2)], scannedEventCount: 4, matchedMeetingCount: 3, refreshedAt: Self.now
        ))
        state.updateAudioCapturePermissions(.init(microphone: .authorized, systemAudio: .authorized))
        state.updateUpcomingMeetings(events)
        state.replaceStoredMeetings(meetings)
        state.replaceTasks(tasks)
        return state
    }

    private var events: [Meeting] {
        func event(_ title: String, _ start: Double, _ length: Double, _ url: String?, place: String? = nil,
                   response: CalendarResponseStatus = .none, color: String) -> Meeting {
            Meeting(title: title, startDate: at(start), endDate: at(start + length),
                    meetingURL: url.flatMap(URL.init(string:)), kind: .meeting, responseStatus: response, location: place,
                    calendarTitle: "Work", calendarColorHex: color, attendees: ["Deniz Aksoy", "Ece Yılmaz"])
        }
        return [
            event("Design review", 12, 45, "https://meet.google.com/abc-defg-hij", color: "#86AAFF"),
            event("Product planning", 40, 5, "https://zoom.us/j/1", color: "#86AAFF"),
            event("Lunch with Deniz", 46, 5, nil, place: "Karaköy", color: "#73C6A2"),
            event("Research plan", 52, 4, "https://meet.google.com/x", response: .pending, color: "#C29AE8")
        ]
    }

    private func stored(_ title: String, daysAgo: Double, status: StoredMeeting.ProcessingStatus = .completed) -> StoredMeeting {
        let start = Self.now.addingTimeInterval(-daysAgo * 86_400 - 1_440)
        return StoredMeeting(id: UUID(), title: title, startedAt: start, endedAt: start.addingTimeInterval(1_440),
                             sourceMeeting: nil, audioFileName: "recording.m4a", microphoneFileName: nil,
                             systemAudioFileName: nil, processingStatus: status)
    }

    private lazy var meetings: [StoredMeeting] = [
        stored("Mobile team", daysAgo: 0, status: .processing), stored("Design review", daysAgo: 0),
        stored("First setup review", daysAgo: 1), stored("Road map", daysAgo: 3),
        stored("Customer calls", daysAgo: 4, status: .failed)
    ]

    private lazy var tasks: [TaskItem] = [
        TaskItem(title: "Call Ece", createdAt: at(-50), dueDate: at(60 * 24)),
        TaskItem(title: "Review the setup copy", createdAt: at(-40), dueDate: Calendar.current.startOfDay(for: Self.now),
                 sourceMeetingID: meetings[1].id),
        TaskItem(title: "Prepare the team deck", createdAt: at(-30))
    ]

    private func note(intervals: [RecordingInterval]? = nil) -> MeetingDetailContent {
        var meeting = meetings[1]
        meeting.intervals = intervals
        let segments = [
            TranscriptSegment(speakerID: "speaker_0", startTime: 0, endTime: 4, text: "How many people join the first try?"),
            TranscriptSegment(speakerID: "speaker_1", speakerName: "Ece", startTime: 5, endTime: 9, text: "Six is a good start.")
        ]
        return MeetingDetailContent(
            meeting: meeting,
            storedTranscription: StoredTranscription(
                transcript: Transcript(text: "", languageCode: "en", segments: segments),
                summary: MeetingSummary(overview: "The first try is on Friday with six people.", decisions: ["Turkish first."],
                                        actionItems: [ActionItem(title: "Send the draft to Ece")])
            ),
            markdown: "# Design review", audioURL: URL(fileURLWithPath: "/tmp/none.m4a")
        )
    }

    func testTabs() throws {
        let today = state()
        try render(today, "today")
        // Other days follow today's, and an all-day event names its day.
        let week = state()
        week.updateUpcomingMeetings(events + (1...6).map { day in
            Meeting(title: "Day \(day)", startDate: at(Double(day) * 1_440), endDate: at(Double(day) * 1_440 + 30),
                    meetingURL: nil, kind: .event, isAllDay: day.isMultiple(of: 2), calendarTitle: "Work")
        })
        try render(week, "today-week")
        let quiet = state()
        quiet.updateUpcomingMeetings([Meeting(title: "Weekly sync", startDate: at(3 * 1_440), endDate: at(3 * 1_440 + 30),
                                              meetingURL: URL(string: "https://zoom.us/j/1"), kind: .meeting)])
        try render(quiet, "today-quiet")
        let prepare = state()
        prepare.updateAudioCapturePermissions(.init(microphone: .authorized, systemAudio: .notDetermined))
        try render(prepare, "today-prepare")
        let left = state()
        left.setupLeft = [.sound, .dictation]
        try render(left, "today-setup")
        let empty = state()
        empty.updateUpcomingMeetings([])
        try render(empty, "emptyDay")
        let connect = state()
        connect.updateUpcomingMeetings([])
        connect.updateCalendarAccessState(.notDetermined)
        try render(connect, "noCalendar")
        let meetings = state()
        meetings.selectedTab = .recordings
        try render(meetings, "meetings")
        let tasks = state()
        tasks.selectedTab = .tasks
        try render(tasks, "tasks")
    }

    /// Decisions and who/when/where of a task show in the notch, not only on the desktop.
    func testNotchNoteShowsDecisionsAndTaskSources() throws {
        func height(_ summary: MeetingSummary) -> CGFloat {
            let view = MeetingBrief(summary: summary, linkedTasks: [], onPlay: { _ in }, onAdd: { _ in }).frame(width: 456)
            return NSHostingView(rootView: view).fittingSize.height
        }
        let plain = MeetingSummary(overview: "Short.", decisions: [], actionItems: [])
        let decided = MeetingSummary(overview: "Short.", decisions: ["Turkish first.", "Keep the first group small."], actionItems: [])
        XCTAssertGreaterThan(height(decided), height(plain) + 40)

        let bare = MeetingSummary(overview: "Short.", decisions: [], actionItems: [ActionItem(title: "Send the draft")])
        var item = ActionItem(title: "Send the draft", assignee: "Ece", dueDate: Self.now)
        item.sourceTime = 312
        let full = MeetingSummary(overview: "Short.", decisions: decided.decisions, actionItems: [item, ActionItem(title: "Book the room")])
        XCTAssertGreaterThan(height(MeetingSummary(overview: "Short.", decisions: [], actionItems: [item])), height(bare) + 5)

        let host = NSHostingView(rootView: MeetingBrief(summary: full, linkedTasks: [], onPlay: { _ in }, onAdd: { _ in })
            .frame(width: 456).padding(20).background(Color.black).environment(\.hudRelief, true).environmentObject(state()))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        try snapshot(host, "note-brief")
    }

    func testPages() throws {
        for (name, route) in [("event", NotchRoute.event(events[0])), ("search", .search), ("archive", .archive)] {
            let state = state()
            state.notchRoute = route
            try render(state, name)
        }
        let detail = state()
        detail.selectedTab = .recordings
        detail.presentMeetingDetail(note())
        try render(detail, "note", chat: true)
        for section in [MeetingSection.transcript, .details] {
            try render(detail, "note-\(section.rawValue.lowercased())", chat: true, brief: .init(section: section))
        }
    }

    /// Each Copy takes exactly what its name says.
    func testCopySummaryAndCopyTranscriptAreSeparate() throws {
        let content = note()
        let summary = try XCTUnwrap(content.summaryText), transcript = try XCTUnwrap(content.transcriptText)
        XCTAssertTrue(summary.contains("The first try is on Friday"))
        XCTAssertTrue(summary.contains("Turkish first."))
        XCTAssertFalse(summary.contains("How many people join"))
        XCTAssertTrue(transcript.contains("How many people join"))
        XCTAssertFalse(transcript.contains("The first try is on Friday"))
    }

    /// What used to be a sheet, a popover or an alert is a page of the notch.
    func testPagesInsteadOfWindows() throws {
        let tasks = tasks
        for (name, route) in [
            ("task", NotchRoute.task(tasks[1].id)), ("task-delete", .task(tasks[0].id, asksToDelete: true)),
            ("meeting-delete", .deleteMeeting(meetings[1]))
        ] {
            let state = state()
            state.selectedTab = .tasks
            state.notchRoute = route
            try render(state, name)
        }
        let image = FileManager.default.temporaryDirectory.appending(path: "crenel-shot.png")
        let shot = NSImage(size: .init(width: 1200, height: 750), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        try XCTUnwrap(shot.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])).write(to: image)
        for tool in [MeetingBriefTool.edit, .timeline, .speaker, .screenshot(image)] {
            let state = state()
            state.selectedTab = .recordings
            state.presentMeetingDetail(note(intervals: [.init(kind: .pause, start: 60, end: 95), .init(kind: .microphone, start: 300, end: 312)]))
            var brief = MeetingBriefState()
            brief.section = .details
            brief.tool = tool
            var analysis = MeetingAnalysisActions()
            analysis.calendarEvents = { [events] _ in events }
            try render(state, "meeting-\(tool.id.prefix(10))", brief: brief, analysis: analysis)
        }
    }

    func testTheCircleFinishesATaskAndTheTitleOpensItsPage() throws {
        let state = state()
        state.selectedTab = .tasks
        var finished: [TaskStatus] = []
        var actions = CrenelActions()
        actions.tasks.setStatus = { finished.append($1) }
        let panel = host(NotchPanelView().environmentObject(state).environment(\.crenelActions, actions).background(Color.black))
        settle(panel, 0.5)
        let window = try XCTUnwrap(panel.window)

        // Clicks reach only an ordered window; this one is off every screen and clear.
        window.alphaValue = 0
        window.setFrameOrigin(.init(x: -9_000, y: -9_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        settle(panel, 0.2)
        let before = panel.bounds.height
        click(panel, x: 0.056, y: 0.804)
        settle(panel, 0.5)
        XCTAssertEqual(finished, [.completed], "one click finishes it")
        XCTAssertEqual(panel.bounds.height, before, accuracy: 1, "nothing opens")

        click(panel, x: 0.25, y: 0.56) // the first row
        settle(panel, 0.5)
        guard case .task(let id, _, false) = state.notchRoute else { return XCTFail("no task page") }
        XCTAssertTrue(tasks.contains { $0.id == id })
        XCTAssertNil(window.attachedSheet)
        XCTAssertTrue(window.childWindows?.isEmpty ?? true)
    }

    func testChatListsOpenInTheMessageBox() throws {
        let state = state()
        state.selectedTab = .recordings
        state.presentMeetingDetail(note())
        var brief = MeetingBriefState()
        brief.isChatting = true
        var actions = CrenelActions()
        actions.meetingChat = AgentWorkspaceModel(.init(
            store: AgentChatStore(meetingsDirectory: { FileManager.default.temporaryDirectory }),
            meetingFolder: { _ in FileManager.default.temporaryDirectory }, loadPreferences: { .default },
            locate: { _ in URL(fileURLWithPath: "/usr/bin/true") }, codexModels: { [] }
        ))
        let panel = host(NotchPanelView(brief: brief).environmentObject(state).environment(\.crenelActions, actions).background(Color.black))
        let window = try XCTUnwrap(panel.window)
        window.alphaValue = 0
        window.setFrameOrigin(.init(x: -9_000, y: -9_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        settle(panel, 1)
        try snapshot(panel, "chat", settles: false)
        click(panel, x: 0.65, y: 0.89)
        settle(panel, 0.5)
        try snapshot(panel, "chat-models", settles: false)
        XCTAssertTrue(window.childWindows?.isEmpty ?? true)
    }

    /// A real click at a share of the panel's width and height, from its top left.
    private func click(_ view: NSView, x: CGFloat, y: CGFloat) {
        guard let window = view.window else { return }
        let point = CGPoint(x: view.bounds.width * x, y: view.bounds.height * (1 - y))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(event)
            }
            settle(view, 0.05)
        }
    }

    func testSetup() throws {
        for step in SetupModel.Step.allCases {
            let state = state()
            state.setup = SetupModel(step: step)
            try render(state, "setup-\(step.rawValue)")
        }
        // Whole pages with their picture, once it has settled. Only this renderer runs shaders.
        let events = events
        var on = SetupModel.Actions()
        on.isGranted = { _ in true }
        on.calendar = { .init(sources: [.init(kind: .google, calendarCount: 2)], scannedEventCount: 4, matchedMeetingCount: 3, refreshedAt: Self.now) }
        on.events = { events.map { event in
            var event = event
            event.startDate = Date().addingTimeInterval(3_600)
            event.endDate = Date().addingTimeInterval(7_200)
            return event
        } }
        var empty = on
        empty.events = { [] }
        var waiting = SetupModel.Actions()
        waiting.obtain = { _, _, _ in true }
        waiting.calendar = { .init(sources: [.init(kind: .iCloud, calendarCount: 1)], scannedEventCount: 0, matchedMeetingCount: 0, refreshedAt: Self.now) }
        let notion = SetupModel(step: .calendar, actions: waiting)
        let refused = SetupModel(step: .calendar)
        let asked = expectation(description: "asked")
        Task { await notion.choose(.notion); await refused.choose(.google); asked.fulfill() }
        wait(for: [asked], timeout: 10)
        XCTAssertEqual(notion.step, .account)
        let story = SetupModel(step: .welcome)
        story.show(chapter: 4)
        let pages: [(String, SetupModel)] = [
            ("welcome", SetupModel()), ("story", story), ("calendar", SetupModel(step: .calendar)), ("connected", SetupModel(step: .calendar, actions: on)),
            ("connected-empty", SetupModel(step: .calendar, actions: empty)), ("account", notion), ("refused", refused),
            ("sound", SetupModel(step: .sound)), ("sound-on", SetupModel(step: .sound, actions: on)),
            ("dictation", SetupModel(step: .dictation, actions: on)), ("done", SetupModel(step: .done, doneDelay: .seconds(60)))
        ]
        RunLoop.main.run(until: Date().addingTimeInterval(3.2))
        for (name, model) in pages {
            let state = state()
            state.setup = model
            let page = VStack(spacing: 12) {
                NotchBand(onTogglePin: {}, isPlain: true)
                SetupSurface(model: model).padding(.horizontal, Hud.Notch.openInset)
            }
            .padding(.bottom, Hud.Notch.openBottom)
            .frame(width: Hud.Notch.openWidth).environmentObject(state)
            .environment(\.colorScheme, .dark).environment(\.hudRelief, true).background(.black)
            let renderer = ImageRenderer(content: page)
            renderer.scale = 2
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            try export(bitmap, "page-\(name)")
            XCTAssertGreaterThan(light(bitmap), 0.01, name)
        }
    }

    /// The stage's scenes and the way from one into the next, frame by frame.
    func testSetupStage() throws {
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        func at(_ t: Double) -> Date { start.addingTimeInterval(t) }
        var voices = SetupPicture.Content()
        voices.microphone = SetupGlide(1)
        voices.callSound = SetupGlide(1)
        var key = SetupPicture.Content()
        key.hold = SetupGlide(1)
        key.isHolding = true
        key.words = "Let’s meet on Friday at three.".split(separator: " ").map { .init(text: String($0), since: start) }
        let hero = SetupPicture(.day, .init(isFull: true), start: start, loops: true)
        let scenes: [(String, SetupPicture)] = [
            ("day", hero), ("countdown", .init(.countdown, start: start, loops: true, after: hero)),
            ("voices", .init(.voices, voices, start: start, loops: true, after: hero)), ("note", .init(.note, start: start, loops: true, after: hero)),
            ("tasks", .init(.tasks, start: start, loops: true, after: hero)), ("key", .init(.key, key, start: start, loops: true, after: hero)),
            ("account", .init(.account, .init(isNotion: true), start: start, loops: true, after: hero))
        ]
        for (name, picture) in scenes {
            let times = [0, 0.2, 0.5, 2.6, 4]
            let sheet = VStack(spacing: 0) {
                ForEach(times, id: \.self) { SetupFrame(moment: picture.moment(at: at($0), calm: false)) }
            }
            .frame(width: 496, height: 212 * CGFloat(times.count)).background(.black)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 2
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            try export(bitmap, "stage-\(name)")
            XCTAssertGreaterThan(light(bitmap), 0.01, name)
        }
    }

    func testAccess() throws {
        let requests: [NotchAccessRequest] = [
            .init(capability: .calendar, reason: .calendar, wasRefused: false),
            .init(capability: .calendar, reason: .calendar, wasRefused: true),
            .init(capability: .microphone, reason: .recordingMicrophone, wasRefused: true),
            .init(capability: .systemAudio, reason: .recordingSystemAudio),
            .init(capability: .accessibility, reason: .muteSync),
            .init(capability: .screenRecording, reason: .screenshot),
            .init(capability: .inputMonitoring, reason: .dictation)
        ]
        for request in requests {
            let state = state()
            state.accessRequest = request
            try render(state, "access-\(request.capability.rawValue)\(request.wasRefused ? "-refused" : "")")
        }
    }

    func testRecording() throws {
        let state = state()
        XCTAssertTrue(state.prepareForRecording())
        state.send(.recordingStarted(at: at(-12.6)))
        XCTAssertTrue(state.meetingFlow.isRecording)
        state.selectedTab = .meetings
        state.liveTranscript.begin()
        state.liveTranscript.receive(.init(source: .systemAudio, offset: 738, text: "How many people join the first try?"))
        state.liveTranscript.receive(.init(source: .microphone, offset: 744, text: "Six is a good start.", isFinal: false))
        try render(state, "record")
        state.selectedTab = .tasks
        try render(state, "record-strip")
    }

    /// Every icon has the same line whatever its size, and no glyph brings a width of its own.
    func testIconsShareOneLine() throws {
        XCTAssertEqual(HudGlyphArt.weight, 1.75)
        XCTAssertEqual(HudGlyphArt.lineWidth(at: 24), 1.75)
        XCTAssertEqual(HudGlyphArt.lineWidth(at: 12), HudGlyphArt.lineWidth(at: 16))
        for (glyph, layers) in HudGlyphArt.line.merging(HudGlyphArt.solid, uniquingKeysWith: { $0 + $1 }) {
            for layer in layers where layer.paint == .ink {
                if case .stroke(let width, _) = layer.draw { XCTAssertNil(width, "\(glyph)") }
            }
        }
        let sheet = VStack(alignment: .leading, spacing: 18) {
            ForEach([12, 14, 16, 32], id: \.self) { size in
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(38)), count: 15), spacing: 10) {
                    ForEach(HudGlyph.allCases, id: \.self) { HudIcon($0, size: CGFloat(size)) }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38)), count: 15), spacing: 10) {
                ForEach(HudGlyph.allCases.filter(\.hasSolid), id: \.self) { HudIcon($0, size: 32, solid: true) }
            }
            HStack(spacing: 20) {
                ForEach(TaskStatus.allCases) { HudStateMark(state: $0) }
                ForEach(TaskStatus.allCases) { HudStateMark(state: $0, size: 32) }
            }
        }
        .foregroundStyle(Hud.Ink.ink1).padding(20).background(.black)
        try snapshot(host(sheet), "icons")
    }

    /// The slab reaches past the text; the text stays on the page's edge.
    func testRowsUnderThePointer() throws {
        let events = events
        let rows = VStack(alignment: .leading, spacing: 20) {
            TodaySurface(events: events, emptyMessage: "", canRequestCalendarAccess: false, onRequestCalendarAccess: {},
                         onOpenMeetingURL: { _ in }, onStartRecording: {}, calendar: .ready, now: Self.now,
                         previewHover: AnyHashable(events[1].id))
            RecordingRow(meeting: meetings[0], forcedHover: true, playback: RecordingInlinePlayback(), onOpen: {}).padding(.horizontal, 10)
            TaskRowView(task: tasks[0], now: Self.now, compact: true).modifier(DriveSlab(forcedHover: true)).padding(.horizontal, 10)
            NotchLine(.calendar, "Google Calendar", "Two calendars", isChosen: true, action: {}).padding(.horizontal, 10)
            NotchLine(.calendar, "Google Calendar", "Two calendars").padding(.horizontal, 10)
        }
        .environmentObject(state()).environment(\.hudRelief, true).environment(\.colorScheme, .dark)
        .padding(10).frame(width: 520).background(.black)
        try snapshot(host(rows), "rows-hover")
    }

    /// Entering a meeting: the old page is gone at once, the new one fades in, nothing else moves.
    func testPageChange() throws {
        let state = state()
        state.selectedTab = .recordings
        let panel = host(NotchPanelView().environmentObject(state).background(Color.black))
        settle(panel, 0.4)
        try snapshot(panel, "change-0", settles: false)
        state.presentMeetingDetail(note())
        for step in 1...6 {
            settle(panel, 0.04)
            try snapshot(panel, "change-\(step)", settles: false)
        }
        settle(panel, 0.4)
        let arrived = try snapshot(panel, "change-7", settles: false)
        XCTAssertGreaterThan(light(arrived), 0.004, "the page must be fully there after its change")
        state.dismissMeetingDetail()
        settle(panel, 0.5)
        XCTAssertGreaterThan(light(try snapshot(panel, "change-8", settles: false)), 0.004)
    }

    private func light(_ image: NSBitmapImageRep) -> Double {
        var sum = 0.0, count = 0.0
        for y in stride(from: image.pixelsHigh / 3, to: image.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: image.pixelsWide, by: 3) {
                sum += Double(image.colorAt(x: x, y: y)?.brightnessComponent ?? 0); count += 1
            }
        }
        return sum / max(1, count)
    }

    private var windows: [NSWindow] = []

    private func host(_ view: some View) -> NSView {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 640, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        windows.append(window)
        return host
    }

    private func settle(_ view: NSView, _ seconds: Double) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        view.layoutSubtreeIfNeeded()
    }

    @discardableResult
    private func snapshot(_ host: NSView, _ name: String, settles: Bool = true) throws -> NSBitmapImageRep {
        if settles {
            settle(host, 0.2)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            settle(host, 0.1)
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try export(bitmap, name)
        return bitmap
    }

    private func export(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        guard FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit") else { return }
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "artifacts/ui-audit/next")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }

    private func render(_ state: AppState, _ name: String, chat: Bool = false, brief: MeetingBriefState = .init(),
                        analysis: MeetingAnalysisActions = .init()) throws {
        var actions = CrenelActions()
        if chat { actions.meetingChat = AgentWorkspaceModel(.init(
                store: AgentChatStore(meetingsDirectory: { FileManager.default.temporaryDirectory }),
                meetingFolder: { _ in FileManager.default.temporaryDirectory }, loadPreferences: { .default },
                locate: { _ in nil }, codexModels: { [] }
            ))
        }
        let view = NotchPanelView(analysisActions: analysis, brief: brief).environmentObject(state).environment(\.crenelActions, actions).background(Color.black)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 600, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        let exporting = FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit")
        for _ in 0..<(exporting ? 24 : 3) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let size = host.fittingSize
        XCTAssertGreaterThan(size.height, 60, name)
        XCTAssertLessThan(size.height, 900, name)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard exporting else { return }
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "artifacts/ui-audit/next")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }
}
