import AVFoundation
import SwiftUI
import XCTest
@testable import Crenel

/// Deleting with Undo, reading a transcript, and what the last meeting left behind.
/// With `/tmp/CrenelExportUIAudit` present the PNGs land in `artifacts/ui-audit/next`.
@MainActor
final class ReadingAndUndoTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.orderOut(nil); $0.contentView = nil }
        windows = []
    }

    private func stored(_ title: String, daysAgo: Double = 1, event: Meeting? = nil, status: StoredMeeting.ProcessingStatus = .completed) -> StoredMeeting {
        let start = Date().addingTimeInterval(-daysAgo * 86_400)
        return StoredMeeting(id: UUID(), title: title, startedAt: start, endedAt: start.addingTimeInterval(1_440),
                             sourceMeeting: event, audioFileName: "recording.m4a", processingStatus: status)
    }

    private func event(_ title: String, in minutes: Double, id: String? = nil, people: [String] = [], link: Bool = true) -> Meeting {
        let start = Date().addingTimeInterval(minutes * 60)
        return Meeting(title: title, startDate: start, endDate: start.addingTimeInterval(1_800),
                       meetingURL: link ? URL(string: "https://meet.google.com/abc-defg-hij") : nil, eventIdentifier: id, attendees: people)
    }

    // MARK: The note stays announced

    func testLaterFoldsTheNewsIntoTheEars() {
        let state = AppState(), session = RecordingSession(startedAt: .now)
        let meeting = StoredMeeting(id: session.id, title: "Weekly", startedAt: Date(), endedAt: Date(), sourceMeeting: nil, audioFileName: "a.m4a")
        state.prepareForRecording()
        state.recordingStarted(session)
        state.stopRecording()
        state.recordingSaved(RecordingCaptureResult(session: session, tracks: []), storedMeeting: meeting)
        XCTAssertTrue(state.closedNotchState(now: Date()).isStrip)
        state.foldResult()
        XCTAssertEqual(state.closedNotchState(now: Date()), .readyQuiet(meeting))
        // A failure that is closed later says nothing about the waiting note.
        state.foldResult()
        XCTAssertEqual(state.quietReadyMeeting, meeting)
        state.noteOpened(meeting.id)
        XCTAssertNotEqual(state.closedNotchState(now: Date()), .readyQuiet(meeting))
    }

    func testTheWaitingNoteGivesWayOnlyToAnEventThatNeedsYou() {
        let now = Date(), own = event("Weekly", in: -20), note = stored("Weekly", event: own)
        func state(_ status: NotchCompactStatus) -> NotchClosedState {
            NotchClosedResolver.state(NotchClosedInput(status: status, quietReady: note, now: now))
        }
        func agenda(_ item: Meeting, _ phase: NotchAgendaStatus.Phase) -> NotchCompactStatus { .agenda(.init(item: item, phase: phase)) }
        XCTAssertEqual(state(agenda(event("Later", in: 90), .upcoming(startsIn: 5_400))), .readyQuiet(note))
        XCTAssertEqual(state(.focus(TaskItem(title: "Write"))), .readyQuiet(note))
        XCTAssertEqual(state(agenda(own, .ongoing(remaining: 600))), .readyQuiet(note), "it ended early")
        XCTAssertNotEqual(state(agenda(event("Soon", in: 8), .upcoming(startsIn: 480))), .readyQuiet(note))
        XCTAssertNotEqual(state(agenda(event("Other", in: -5), .ongoing(remaining: 600))), .readyQuiet(note))
    }

    // MARK: Undo

    func testUndoBringsBackExactlyWhatWasThere() async {
        let state = AppState(), meeting = stored("Weekly"), other = stored("Other", daysAgo: 2)
        let deletions = DeletionCoordinator(appState: state, undoWindow: 60)
        var committed = 0
        state.replaceStoredMeetings([meeting, other])
        state.replaceProcessingJobs([ProcessingJob(meetingID: meeting.id)])
        state.quietReadyMeeting = meeting
        state.hideStoredMeeting(meeting)
        deletions.delete("Meeting deleted", name: "Weekly", inNotch: true, restore: { state.showStoredMeeting(id: meeting.id) }, commit: { committed += 1 })
        XCTAssertEqual(state.storedMeetings, [other])
        state.replaceStoredMeetings([meeting, other])
        XCTAssertEqual(state.storedMeetings, [other], "a reload doesn’t bring it back")

        guard case .notice(let notice) = state.closedNotchState(now: Date()) else { return XCTFail("no strip") }
        XCTAssertEqual(notice.answers.map(\.title), ["Undo"])
        notice.answers[0].run()
        XCTAssertEqual(state.storedMeetings.map(\.id), [meeting.id, other.id])
        XCTAssertEqual(state.processingJobs.map(\.meetingID), [meeting.id])
        XCTAssertEqual(state.quietReadyMeeting?.id, meeting.id)
        XCTAssertNil(state.pendingDeletion)
        await deletions.finish()
        XCTAssertEqual(committed, 0)
        XCTAssertFalse(deletions.isBusy)
    }

    func testTheTimeToUndoEnds() async throws {
        let state = AppState()
        let deletions = DeletionCoordinator(appState: state, undoWindow: 0.1)
        var order: [String] = []
        func delete(_ name: String) {
            deletions.delete("Task deleted", name: name, inNotch: false, restore: { order.append("undo \(name)") }, commit: { order.append(name) })
        }
        delete("first")
        delete("second")
        XCTAssertEqual(state.pendingDeletion?.name, "second")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(order, ["first", "second"])
        XCTAssertNil(state.pendingDeletion)

        // Quitting finishes it right away.
        let slow = DeletionCoordinator(appState: state, undoWindow: 60)
        slow.delete("Task deleted", name: "third", inNotch: true, restore: {}, commit: { order.append("third") })
        XCTAssertTrue(slow.isBusy)
        await slow.finish()
        XCTAssertEqual(order.last, "third")
        XCTAssertFalse(slow.isBusy)
    }

    func testAHiddenTaskStaysHiddenUntilItIsSavedAgain() {
        let state = AppState(), task = TaskItem(title: "Call Ece")
        state.replaceTasks([task])
        state.hideTask(id: task.id)
        state.replaceTasks([task])
        XCTAssertTrue(state.tasks.isEmpty)
        state.upsertTask(task)
        XCTAssertEqual(state.tasks, [task])
        XCTAssertFalse(state.forgetHiddenTask(id: task.id), "it came back, so nothing is deleted")
    }

    // MARK: Join and record

    func testJoinAndRecordRecordsOnlyWhenTheCallOpened() {
        let call = event("Review", in: 0.5)
        var opens = true, recorded: [UUID] = [], dismissed = 0
        var actions = NotchStripActions(joinMeeting: { _ in opens }, dismissStartingMeeting: { _ in dismissed += 1 })
        actions.recordStartingMeeting = { recorded.append($0.id) }
        actions.joinStartingMeeting(call)
        XCTAssertEqual(recorded, [], "Join alone never records")
        actions.joinStartingMeeting(call, records: true)
        XCTAssertEqual(recorded, [call.id])
        opens = false
        actions.joinStartingMeeting(call, records: true)
        XCTAssertEqual(recorded.count, 1)
        XCTAssertEqual(dismissed, 2)
    }

    // MARK: Last time

    func testTheLastMeetingOfASeries() {
        let next = event("Weekly sync", in: 4, id: "series", people: ["Ece"])
        func past(_ days: Double, _ id: String?, title: String = "Weekly sync", people: [String] = []) -> StoredMeeting {
            stored(title, daysAgo: days, event: event(title, in: -days * 1_440, id: id, people: people))
        }
        let old = past(14, "series"), moved = past(7, "series/RID=700"), other = past(1, "another")
        XCTAssertEqual(MeetingPreparation.previous(of: next, in: [old, moved, other])?.id, moved.id)
        let copied = past(2, "copy", title: "weekly sync ", people: ["Ece", "Deniz"])
        XCTAssertEqual(MeetingPreparation.previous(of: next, in: [old, copied])?.id, copied.id)
        XCTAssertNil(MeetingPreparation.previous(of: next, in: [other]), "the name alone isn’t enough")
        XCTAssertNil(MeetingPreparation.previous(of: next, in: [stored("Weekly sync", daysAgo: 3)]))
        var failed = moved
        failed.processingStatus = .failed
        XCTAssertNil(MeetingPreparation.previous(of: next, in: [failed]))
    }

    func testPreparationIsDueMinutesBefore() {
        let now = Date()
        func due(_ minutes: Double) -> Bool { MeetingPreparation.due(in: [event("Weekly", in: minutes)], now: now) != nil }
        XCTAssertFalse(due(6))
        XCTAssertTrue(due(4))
        XCTAssertFalse(due(0.9), "the last minute belongs to Join")
        XCTAssertFalse(due(-1))
        XCTAssertEqual(MeetingPreparation.sentence(decisions: 1, openTasks: 2), "Last time: 1 decision, 2 tasks")
        XCTAssertNil(MeetingPreparation.sentence(decisions: 0, openTasks: 0))

        var finished = TaskItem(title: "Done")
        let meeting = stored("Weekly")
        finished.sourceMeetingID = meeting.id
        finished.setStatus(.completed, at: now)
        let open = TaskItem(title: "Open", sourceMeetingID: meeting.id)
        XCTAssertEqual(MeetingPreparation.openTasks(from: meeting, in: [finished, open, TaskItem(title: "Mine")]), [open])

        // It can wait for the end of a video.
        var input = NotchClosedInput(status: .idle, isWatchingVideo: true)
        input.notice = NotchNotice(id: "last.time", title: "Weekly", sentence: "Last time", answers: [.init(title: "Show") {}], isPatient: true)
        XCTAssertEqual(NotchClosedResolver.state(input), .tucked)
        input.notice?.isPatient = false
        XCTAssertTrue(NotchClosedResolver.state(input).isStrip)
    }

    // MARK: Finding and following

    private func segments(_ texts: [String]) -> [TranscriptSegment] {
        texts.enumerated().map { TranscriptSegment(speakerID: "speaker_\($0.offset % 2)", startTime: Double($0.offset) * 10, endTime: Double($0.offset) * 10 + 8, text: $0.element) }
    }

    func testFindingGoesFromWhereYouAre() {
        let lines = segments(["Toplantı başlıyor", "Bütçe", "TOPLANTI notu", "Son", "toplanti bitti"])
        var find = TranscriptFind(query: "toplantı")
        find.update(in: lines, from: lines[1].id)
        XCTAssertEqual(find.matches, [lines[0].id, lines[2].id, lines[4].id])
        XCTAssertEqual(find.current, lines[2].id)
        XCTAssertEqual(find.position, 2)
        find.step(1); find.step(1)
        XCTAssertEqual(find.current, lines[0].id, "it wraps around")
        find.step(-1)
        XCTAssertEqual(find.current, lines[4].id)
        find.query = "toplanti b"
        find.update(in: lines, from: nil)
        XCTAssertEqual(find.current, lines[4].id, "typing on keeps the line")
        find.query = "t"
        find.update(in: lines, from: nil)
        XCTAssertTrue(find.matches.isEmpty)
        XCTAssertNil(find.current)
        let text = "İşte TOPLANTI, sonra toplantı"
        XCTAssertEqual(TranscriptFind.ranges(of: "toplantı", in: text).map { String(text[$0]) }, ["TOPLANTI", "toplantı"])
        XCTAssertEqual(TranscriptFind.ranges(of: "işte", in: text).map { String(text[$0]) }, ["İşte"])
    }

    func testTheSpokenLine() {
        let lines = segments(["a", "b", "c"])
        XCTAssertEqual(TranscriptFollow.line(at: 0, in: lines), lines[0].id)
        XCTAssertEqual(TranscriptFollow.line(at: 19, in: lines), lines[1].id, "a pause belongs to the line before")
        XCTAssertNil(TranscriptFollow.line(at: 3, in: []))
        XCTAssertTrue(TranscriptFollow.moves(from: nil, visible: []))
        XCTAssertTrue(TranscriptFollow.moves(from: lines[0].id, visible: [lines[0].id]))
        XCTAssertFalse(TranscriptFollow.moves(from: lines[0].id, visible: [lines[2].id]), "the reader scrolled away")
        XCTAssertEqual(PlaybackRate.next(after: 2), 1)
        XCTAssertEqual([1, 1.25, 1.5, 2].map(PlaybackRate.label), ["1×", "1.25×", "1.5×", "2×"])
    }

    func testPagesRememberWhereTheyWereLeft() {
        let scroller = NotchScroller(), meeting = UUID(), lines = [UUID(), UUID(), UUID()]
        let transcript = NotchScroller.transcriptPage(meeting), summary = "meeting.\(meeting).0"
        scroller.lines = lines
        scroller.visible = [lines[2], lines[1]]
        XCTAssertEqual(scroller.enter(transcript), .offset(0))
        scroller.leave(transcript)
        scroller.offset = 40
        XCTAssertEqual(scroller.enter(summary), .offset(0))
        scroller.leave(summary)
        XCTAssertEqual(scroller.enter(transcript), .line(lines[1], centered: false))
        XCTAssertEqual(scroller.enter(summary), .offset(40))
        scroller.spoken = lines[0]
        XCTAssertEqual(scroller.enter(transcript), .line(lines[0], centered: true))
        scroller.spoken = nil
        XCTAssertEqual(scroller.enter("tab.recordings"), .offset(0))
        XCTAssertEqual(scroller.enter(transcript), .offset(0), "opened again from the list")
    }

    // MARK: In the panel

    private var sentence: String { "We keep the first group small, start in Turkish and look at the numbers again on Friday before anything else moves." }

    private func content(lines: Int, audio: URL = URL(fileURLWithPath: "/tmp/none.m4a")) -> MeetingDetailContent {
        var texts = (0..<lines).map { "\($0). \($0 % 3 == 0 ? "Budget. " : "")" + String(sentence.prefix(40 + ($0 * 37) % 75)) }
        texts[0] = "Let’s begin."
        let start = Date().addingTimeInterval(-86_400)
        let meeting = StoredMeeting(id: UUID(), title: "Design review", startedAt: start, endedAt: start.addingTimeInterval(Double(lines) * 10),
                                    sourceMeeting: nil, audioFileName: "recording.m4a", processingStatus: .completed)
        return MeetingDetailContent(
            meeting: meeting,
            storedTranscription: StoredTranscription(
                transcript: Transcript(text: "", languageCode: "en", segments: segments(texts)),
                summary: MeetingSummary(overview: sentence, decisions: ["Turkish first."], actionItems: [])
            ),
            markdown: nil, audioURL: audio
        )
    }

    private func panel(_ state: AppState, brief: MeetingBriefState = .init(), actions: CrenelActions = .init()) -> NSView {
        state.updateNotchPanelAvailableSize(CGSize(width: 1512, height: 940))
        return host(NotchPanelView(brief: brief).environmentObject(state).environment(\.crenelActions, actions).background(Color.black))
    }

    private func host(_ view: some View) -> NSView {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 640, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        windows.append(window)
        settle(host, 0.4)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        settle(host, 0.3)
        return host
    }

    private func settle(_ view: NSView, _ seconds: Double) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        view.layoutSubtreeIfNeeded()
    }

    private func export(_ host: NSView, _ name: String) throws {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit") else { return }
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "artifacts/ui-audit/next")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }

    /// The meeting on its own in the panel's scroll view, with the page in the test's hands.
    private final class Reader: ObservableObject {
        @Published var brief = MeetingBriefState(section: .transcript)
        var scroller: NotchScroller?
    }

    private struct ReaderView: View {
        @ObservedObject var reader: Reader
        let content: MeetingDetailContent
        var body: some View {
            NotchPanelScrollableContent(
                pageID: reader.brief.section == .transcript ? NotchScroller.transcriptPage(content.id) : "meeting.\(content.id).0", maximumHeight: 420
            ) {
                MeetingDetailView(content: content, brief: $reader.brief, onCopyText: { _ in }, onExportMarkdown: { _ in },
                                  onRevealAudio: { _ in }, onRetry: { _ in }, onDelete: { _ in })
                    .background(Probe(reader: reader))
            }
            .frame(width: 456).background(Color.black)
        }
    }

    private struct Probe: View {
        let reader: Reader
        @Environment(\.notchScroller) private var scroller
        var body: some View { Color.clear.onAppear { reader.scroller = scroller } }
    }

    func testTheTranscriptOpensWhereItWasLeft() throws {
        let reader = Reader(), content = content(lines: 120)
        let view = host(ReaderView(reader: reader, content: content).environmentObject(AppState()))
        let scroller = try XCTUnwrap(reader.scroller), lines = scroller.lines
        XCTAssertEqual(lines.count, 120)
        XCTAssertEqual(scroller.top, lines[0])
        scroller.scrollTo(lines[70], .top)
        settle(view, 0.5)
        let left = try XCTUnwrap(scroller.top.flatMap(lines.firstIndex))
        XCTAssertLessThanOrEqual(abs(left - 70), 1)
        reader.brief.section = .notes
        settle(view, 0.5)
        reader.brief.section = .transcript
        settle(view, 0.6)
        let back = try XCTUnwrap(scroller.top.flatMap(lines.firstIndex))
        XCTAssertLessThanOrEqual(abs(back - left), 1, "left at \(left), came back to \(back)")
    }

    func testTypingJumpsToTheLine() throws {
        let reader = Reader(), content = content(lines: 120)
        let view = host(ReaderView(reader: reader, content: content).environmentObject(AppState()))
        let scroller = try XCTUnwrap(reader.scroller), lines = scroller.lines
        reader.brief.find = TranscriptFind()
        settle(view, 0.1)
        reader.brief.find?.query = "99. budget"
        settle(view, 1)
        XCTAssertEqual(reader.brief.find?.current, lines[99])
        XCTAssertTrue(scroller.visible.contains(lines[99]))
        reader.brief.section = .notes
        settle(view, 0.3)
        XCTAssertNil(reader.brief.find)
    }

    private struct ReaderHead: View {
        @ObservedObject var reader: Reader
        let content: MeetingDetailContent
        var body: some View {
            MeetingDetailToolbar(content: content, onBack: {}, onCopyText: { _ in }, brief: $reader.brief)
                .frame(width: 456).background(Color.black)
        }
    }

    /// The field reads its text once more while it goes away: closing must not trip over it.
    func testTheSearchCloses() throws {
        let reader = Reader(), view = host(ReaderHead(reader: reader, content: content(lines: 12)))
        for close in [{ reader.brief.find = nil }, { reader.brief.section = .notes; reader.brief.find = nil }] {
            for query in ["", "budget"] {
                reader.brief.section = .transcript
                reader.brief.find = TranscriptFind()
                settle(view, 0.4)
                let editor = try XCTUnwrap(view.window?.firstResponder as? NSTextView, "the search is ready to type in")
                editor.insertText(query, replacementRange: NSRange(location: NSNotFound, length: 0))
                settle(view, 0.2)
                XCTAssertEqual(reader.brief.find?.query, query)
                close()
                settle(view, 0.5)
                XCTAssertNil(reader.brief.find)
            }
        }
    }

    func testTheListFollowsTheAudio() throws {
        let audio = try silence(seconds: 1_200)
        defer { try? FileManager.default.removeItem(at: audio) }
        let reader = Reader(), content = content(lines: 120, audio: audio)
        let view = host(ReaderView(reader: reader, content: content).environmentObject(AppState()))
        let scroller = try XCTUnwrap(reader.scroller), lines = scroller.lines
        reader.brief.isPlaying = true
        settle(view, 1)
        XCTAssertEqual(scroller.spoken, lines[0])
        reader.brief.isPlaying = false
        settle(view, 0.3)
        XCTAssertNil(scroller.spoken)
        try export(view, "reader-playing")
    }

    private func silence(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "crenel-silence-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8_000, channels: 1, interleaved: true))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(8_000 * seconds)))
        buffer.frameLength = buffer.frameCapacity
        try file.write(from: buffer)
        return url
    }

    func testPanelPages() throws {
        // Looking for a word.
        let finding = AppState(), note = content(lines: 40)
        finding.presentMeetingDetail(note)
        var brief = MeetingBriefState(section: .transcript)
        try export(panel(finding, brief: brief), "transcript")
        brief.find = TranscriptFind(query: "budget")
        brief.find?.update(in: note.storedTranscription!.transcript.segments, from: nil)
        try export(panel(finding, brief: brief), "transcript-find")

        // Undo at the foot of the panel.
        let deleting = AppState(), meetings = [stored("Quarterly planning with the whole design and product team"), stored("Road map", daysAgo: 3)]
        deleting.replaceStoredMeetings(meetings)
        deleting.selectedTab = .recordings
        let plain = panel(deleting).bounds.height
        deleting.pendingDeletion = PendingDeletion(id: UUID(), text: "Meeting deleted", name: meetings[0].title, isInNotch: true) {}
        let withUndo = panel(deleting)
        XCTAssertGreaterThan(withUndo.bounds.height, plain + 30)
        try export(withUndo, "undo-panel")

        // Before the next meeting of a series.
        let preparing = AppState(), previous = stored("Weekly sync", daysAgo: 7), next = event("Weekly sync", in: 4, people: ["Ece Yılmaz"])
        preparing.replaceTasks([TaskItem(title: "Send the draft to Ece", sourceMeetingID: previous.id), TaskItem(title: "Book the room", sourceMeetingID: previous.id)])
        preparing.notchRoute = .event(next)
        let without = panel(preparing).bounds.height
        var actions = CrenelActions()
        actions.preparation = { _ in .init(previous: previous, decisions: ["Turkish first.", "Keep the first group small and look at the numbers again on Friday."]) }
        let prepared = panel(preparing, actions: actions)
        XCTAssertGreaterThan(prepared.bounds.height, without + 100)
        try export(prepared, "event-last-time")
    }
}
