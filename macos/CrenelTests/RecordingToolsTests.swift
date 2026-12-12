import XCTest
@testable import Crenel

final class RecordingToolsTests: XCTestCase {
    func testHealthUsesFreshFramesEvenWhenMutedAndDetectsStalls() {
        XCTAssertEqual(InputHealth.check(start: 10, lastFrame: nil, now: 11), .checking)
        XCTAssertEqual(InputHealth.check(start: 10, lastFrame: 9, now: 14), .missing)
        XCTAssertEqual(InputHealth.check(start: 10, lastFrame: 12, now: 14), .receiving)
        XCTAssertEqual(InputHealth.check(start: 10, lastFrame: 12, now: 15), .missing)
        XCTAssertEqual(InputHealth.check(start: 10, lastFrame: 15, now: 15), .receiving)
    }

    func testMeetWarningOnlyWhileTrackingUnavailableAndNotPaused() {
        var status = RecordingCaptureStatus()
        XCTAssertNil(status.muteWarning)
        status.expectsMeet = true
        XCTAssertNotNil(status.muteWarning)
        status.isPaused = true
        XCTAssertNil(status.muteWarning)
        status.isPaused = false
        status.muteTrackingClient = .googleMeetChrome
        XCTAssertNil(status.muteWarning)
        status.muteTrackingClient = nil
        XCTAssertTrue(status.needsInputAttention)
    }

    func testOverlappingFailuresDoNotDuplicateAndCloseAtStop() throws {
        var timeline = RecordingTimeline()
        timeline.set(.pause, interrupted: true, at: 1)
        timeline.set(.systemAudio, interrupted: true, at: 2)
        timeline.set(.systemAudio, interrupted: true, at: 3)
        timeline.set(.pause, interrupted: false, at: 5)
        var session = RecordingSession(startedAt: .now)
        session.intervals = timeline.finished(at: 6)
        XCTAssertEqual(session.intervals, [.init(kind: .pause, start: 1, end: 5),
                                          .init(kind: .systemAudio, start: 2, end: 6)])
        let data = try JSONEncoder().encode(session)
        XCTAssertEqual(try JSONDecoder().decode(RecordingSession.self, from: data).intervals, session.intervals)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "intervals")
        let old = try JSONSerialization.data(withJSONObject: legacy)
        XCTAssertTrue(try JSONDecoder().decode(RecordingSession.self, from: old).intervals.isEmpty)
    }

    func testDiagnosticReportIsBoundedAndDropsUnrecognizedFields() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for _ in 0..<20 { IssueReport.note(.started, defaults: defaults) }
        XCTAssertEqual(defaults.stringArray(forKey: IssueReport.historyKey)?.count, 12)
        defaults.set(["stop/privateMeeting", "https://meet.google.com/private", "/Users/secret"],
                     forKey: IssueReport.historyKey)
        IssueReport.note(.reconnecting, defaults: defaults)
        IssueReport.stopped(.audioStalled, defaults: defaults)
        var status = RecordingCaptureStatus()
        status.microphone.connectionState = .disconnected(deviceName: "private-device")
        let report = IssueReport.text(permissions: .init(microphone: .authorized, systemAudio: .denied),
                                      accessibility: true, status: status, defaults: defaults)
        XCTAssertTrue(report.contains("reconnecting → stop/audioStalled"))
        XCTAssertFalse(report.contains("private"))
        XCTAssertFalse(report.contains("/Users/"))
        XCTAssertTrue(report.contains("macOS"))
        XCTAssertTrue(report.contains("CPU"))
    }
}
