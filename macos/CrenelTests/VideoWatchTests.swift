import IOKit.pwr_mgt
import SwiftUI
import XCTest
@testable import Crenel

@MainActor
final class VideoWatchTests: XCTestCase {
    private func watching(_ name: String, holder: pid_t = 7, process: String = "Browser", front: pid_t? = 7, app: String = "company.thebrowser.dia") -> Bool {
        VideoWatchPolicy.isWatching([DisplayHold(processID: holder, processName: process, name: name)], frontmost: front, bundleID: app)
    }

    func testOnlyAVideoInTheAppInFrontCounts() {
        XCTAssertTrue(watching("Video Wake Lock"))
        XCTAssertTrue(watching("com.apple.coremedia.iq.ca.client-1", app: "com.apple.QuickTimePlayerX"))
        XCTAssertTrue(watching("WebCore: HTMLMediaElement playback", holder: 9, process: "com.apple.WebKit.GPU", app: "com.apple.Safari"))
        XCTAssertFalse(watching("Video Wake Lock", front: 8), "it plays behind other work")
        XCTAssertFalse(watching("Video Wake Lock", front: nil))
        for name in ["Capturing", "Blink Wake Lock", "net.whatsapp.idletimer", "Ongoing A/V conference", "Electron"] {
            XCTAssertFalse(watching(name), name)
        }
        XCTAssertFalse(watching("Describe Activity Type", app: "us.zoom.xos"))
        XCTAssertFalse(VideoWatchPolicy.isWatching([], frontmost: 7, bundleID: nil))
    }

    func testShortGapsDoNotFlicker() {
        let start = Date()
        var smoothing = VideoWatchSmoothing()
        func sample(_ value: Bool, at seconds: TimeInterval) -> Bool {
            smoothing.update(value, now: start.addingTimeInterval(seconds))
            return smoothing.isWatching
        }
        XCTAssertFalse(sample(true, at: 0))
        XCTAssertTrue(sample(true, at: 2))
        XCTAssertTrue(sample(false, at: 4))
        XCTAssertTrue(sample(true, at: 6), "a seek")
        XCTAssertTrue(sample(false, at: 8))
        XCTAssertTrue(sample(false, at: 10))
        XCTAssertFalse(sample(false, at: 12))
    }

    /// The real list from macOS, with a hold of our own in it.
    func testReadsTheHoldsOfTheSystem() throws {
        var id = IOPMAssertionID(0)
        let name = "Crenel test video"
        XCTAssertEqual(IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                   IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &id), kIOReturnSuccess)
        let pid = ProcessInfo.processInfo.processIdentifier
        XCTAssertTrue(DisplayHold.current().contains { $0.processID == pid && $0.name == name })
        IOPMAssertionRelease(id)
        XCTAssertFalse(DisplayHold.current().contains { $0.name == name })
    }

    func testOnlyWhatCannotWaitShowsOverAVideo() {
        let now = Date()
        func state(_ status: NotchCompactStatus, _ change: (inout NotchClosedInput) -> Void = { _ in }) -> NotchClosedState {
            var input = NotchClosedInput(status: status, isWatchingVideo: true, now: now)
            change(&input)
            return NotchClosedResolver.state(input)
        }
        func agenda(startsIn: TimeInterval, link: Bool = false) -> NotchCompactStatus {
            let meeting = Meeting(title: "Dentist", startDate: now.addingTimeInterval(startsIn), endDate: now.addingTimeInterval(startsIn + 1_800),
                                  meetingURL: link ? URL(string: "https://zoom.us/j/1") : nil, kind: link ? .meeting : .event)
            return .agenda(.init(item: meeting, phase: startsIn > 0 ? .upcoming(startsIn: startsIn) : .ongoing(remaining: startsIn + 1_800)))
        }
        XCTAssertEqual(state(.idle), .tucked)
        XCTAssertEqual(state(.idle) { $0.dictationKeyHint = "fn" }, .tucked)
        XCTAssertEqual(state(.tasks(count: 3)), .tucked)
        XCTAssertEqual(state(.completed), .tucked)
        XCTAssertEqual(state(.processing(.transcribing)), .tucked)
        XCTAssertEqual(state(agenda(startsIn: 600)), .tucked)
        XCTAssertEqual(state(agenda(startsIn: 121)), .tucked)
        XCTAssertNotEqual(state(agenda(startsIn: 119)), .tucked, "an event without a link warns too")
        XCTAssertNotEqual(state(agenda(startsIn: -30)), .tucked)
        XCTAssertEqual(state(agenda(startsIn: -90)), .tucked)
        guard case .meetingStarting(let meeting) = state(agenda(startsIn: 45, link: true)) else { return XCTFail("no Join") }
        XCTAssertEqual(state(.agenda(.init(item: meeting, phase: .upcoming(startsIn: 45)))) { $0.dismissedStartingMeetingID = meeting.id }, .tucked)

        XCTAssertNotEqual(state(.recording(.init(startedAt: now, clientID: nil, microphoneState: .open))), .tucked)
        XCTAssertNotEqual(state(.dictation(.listening(startedAt: now, level: 0))), .tucked)
        XCTAssertNotEqual(state(.idle) { $0.prompt = .recordingOffer(sessionID: UUID(), clientID: .zoom) }, .tucked)
        XCTAssertNotEqual(state(.failed) { $0.failure = .recording("No") }, .tucked)
        XCTAssertNotEqual(state(.idle) { $0.notice = NotchNotice(id: "a", title: "", status: .warn, sentence: "") }, .tucked)
        XCTAssertEqual(state(.idle) { $0.notice = NotchNotice(id: "a", title: "", sentence: "") }, .tucked)
        XCTAssertEqual(NotchClosedResolver.state(NotchClosedInput(status: .idle, now: now)), .idle, "nothing changes without a video")
    }

    func testTheSettingIsOnUntilTurnedOff() throws {
        XCTAssertTrue(try JSONDecoder().decode(CrenelPreferences.self, from: Data("{}".utf8)).hidesDuringVideo)
        var off = CrenelPreferences.default
        off.hidesDuringVideo = false
        XCTAssertFalse(try JSONDecoder().decode(CrenelPreferences.self, from: JSONEncoder().encode(off)).hidesDuringVideo)
    }

    /// Nothing is drawn, on a screen with a notch or without one, and it comes back.
    func testATuckedNotchDrawsNothing() throws {
        for hasNotch in [true, false] {
            let model = CrenelNotchModel()
            model.metrics = CrenelNotchMetrics(hardware: CGSize(width: hasNotch ? 186 : 0, height: 32), hasPhysicalNotch: hasNotch)
            model.presentation = .compact
            let state = AppState()
            state.updateDictationKeyHint("fn")
            state.isWatchingVideo = true
            var frame = CGRect.null
            let root = CrenelNotchRootView(model: model, expanded: { AnyView(EmptyView()) },
                                           compact: { AnyView(CrenelCompactView().environmentObject(state)) },
                                           onShapeFrameChange: { frame = $0 }, onClosedTraitsChange: { model.closedTraits = $0 })
            let host = NSHostingView(rootView: root)
            host.frame = CGRect(x: 0, y: 0, width: 860, height: 200)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView = host
            defer { window.contentView = nil }
            func ink() throws -> Int {
                for _ in 0..<16 { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                var count = 0
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 { count += 1 }
                }
                return count
            }
            XCTAssertEqual(try ink(), 0, "notch: \(hasNotch)")
            XCTAssertLessThanOrEqual(frame.height, hasNotch ? 32 : 0)
            state.isWatchingVideo = false
            XCTAssertGreaterThan(try ink(), 50, "notch: \(hasNotch)")
        }
    }
}
