import XCTest
@testable import Crenel

final class SystemAudioCaptureScopeTests: XCTestCase {
    private let resolver = MeetingAudioCaptureScopeResolver()

    func testZoomDetectionProducesOnlyItsVerifiedProcessObject() throws {
        let process = AudioProcessSnapshot(
            audioObjectID: 81,
            processID: 4_200,
            bundleIdentifier: "us.zoom.xos",
            isRunningInput: true,
            isRunningOutput: true
        )
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(
                state: .ready,
                confidence: .confirmed,
                clientID: .zoom,
                processID: process.processID
            ),
            audioProcess: process,
            client: nil
        )

        XCTAssertEqual(
            resolver.resolve(detection: detection, meeting: nil),
            .meetingProcesses([81])
        )
    }

    func testZoomRecordsSystemAudioWhenProcessDoesNotMatchSession() {
        let process = AudioProcessSnapshot(
            audioObjectID: 81,
            processID: 4_201,
            bundleIdentifier: "us.zoom.xos",
            isRunningInput: true,
            isRunningOutput: true
        )
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(clientID: .zoom, processID: 4_200),
            audioProcess: process,
            client: nil
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    func testGoogleMeetRecordsSystemAudioNotChromeProcess() {
        let process = AudioProcessSnapshot(
            audioObjectID: 91,
            processID: 5_200,
            bundleIdentifier: "com.google.Chrome",
            isRunningInput: true,
            isRunningOutput: true
        )
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(clientID: .googleMeetChrome, processID: process.processID),
            audioProcess: process,
            client: nil
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    func testCalendarLinkAloneDoesNotBlockRecordingAnotherCall() throws {
        // A Slack huddle while a Zoom or Meet event sits in the calendar.
        let zoomMeeting = Meeting(
            title: "Zoom",
            startDate: .now,
            endDate: .now.addingTimeInterval(1_800),
            meetingURL: URL(string: "https://acme.zoom.us/j/123")
        )
        let meetMeeting = Meeting(
            title: "Meet",
            startDate: .now,
            endDate: .now.addingTimeInterval(1_800),
            meetingURL: URL(string: "https://meet.google.com/abc-defg-hij")
        )

        XCTAssertEqual(resolver.resolve(detection: nil, meeting: zoomMeeting), .explicitManualGlobal)
        XCTAssertEqual(resolver.resolve(detection: nil, meeting: meetMeeting), .explicitManualGlobal)
    }

    func testEndedSessionNoLongerScopesTheNextRecording() throws {
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(state: .ended, clientID: .zoom, processID: 4_200),
            audioProcess: nil,
            client: nil
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    func testIdleZoomInTheBackgroundIsNotACall() throws {
        let process = AudioProcessSnapshot(
            audioObjectID: 81,
            processID: 4_200,
            bundleIdentifier: "us.zoom.xos",
            isRunningInput: false,
            isRunningOutput: false
        )
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(state: .candidate, clientID: .zoom, processID: process.processID),
            audioProcess: process,
            client: clientSnapshot(.zoom, processID: process.processID, inCall: false)
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    func testChromePlayingAudioWithoutAMeetCallUsesGlobalScope() throws {
        // Slack in a Chrome tab, or a video, while Chrome is readable and shows no Meet call.
        let process = AudioProcessSnapshot(
            audioObjectID: 91,
            processID: 5_200,
            bundleIdentifier: "com.google.Chrome",
            isRunningInput: true,
            isRunningOutput: true
        )
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(state: .candidate, clientID: .googleMeetChrome, processID: process.processID),
            audioProcess: process,
            client: clientSnapshot(.googleMeetChrome, processID: process.processID, inCall: false)
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    func testVisibleMeetCallRecordsSystemAudio() {
        let detection = MeetingSessionDetectionSnapshot(
            session: MeetingSession(state: .ready, clientID: .googleMeetChrome, processID: 5_200),
            audioProcess: nil,
            client: clientSnapshot(.googleMeetChrome, processID: 5_200, inCall: true)
        )

        XCTAssertEqual(resolver.resolve(detection: detection, meeting: nil), .explicitManualGlobal)
    }

    private func clientSnapshot(_ client: MeetingClientID, processID: Int32, inCall: Bool) -> MeetingClientSnapshot {
        MeetingClientSnapshot(
            clientID: client,
            processID: processID,
            availability: .available,
            meetingWindowPresent: inCall,
            callControlsPresent: inCall,
            microphoneState: inCall ? .open : .unknown
        )
    }

    func testExplicitManualRecordingWithoutSupportedMeetingUsesGlobalScope() throws {
        XCTAssertEqual(
            resolver.resolve(detection: nil, meeting: nil),
            .explicitManualGlobal
        )
    }

    func testMeetingProcessScopeNormalizesInvalidAndDuplicateObjectIDs() {
        XCTAssertEqual(
            SystemAudioCaptureScope.meetingProcesses([7, 0, 7, 3]).includedProcessObjectIDs,
            [3, 7]
        )
    }

    func testPipelineHeartbeatTreatsAdvancingSilentFramesAsHealthy() {
        var heartbeat = AudioPipelineHeartbeat(unchangedPollLimit: 2)

        XCTAssertNil(heartbeat.observe(capturedFrameCount: 0))
        XCTAssertNil(heartbeat.observe(capturedFrameCount: 480))
        XCTAssertNil(heartbeat.observe(capturedFrameCount: 960))
        XCTAssertFalse(heartbeat.isStalled)
    }

    func testPipelineHeartbeatReportsStallOnlyAfterUnchangedLimit() {
        var heartbeat = AudioPipelineHeartbeat(unchangedPollLimit: 2)

        XCTAssertNil(heartbeat.observe(capturedFrameCount: 480))
        XCTAssertNil(heartbeat.observe(capturedFrameCount: 480))
        XCTAssertEqual(
            heartbeat.observe(capturedFrameCount: 480),
            .pipelineStalled
        )
        XCTAssertNil(heartbeat.observe(capturedFrameCount: 480))
    }

    func testPipelineHeartbeatReportsRecoveryWhenFramesResume() {
        var heartbeat = AudioPipelineHeartbeat(unchangedPollLimit: 1)

        XCTAssertNil(heartbeat.observe(capturedFrameCount: 100))
        XCTAssertEqual(heartbeat.observe(capturedFrameCount: 100), .pipelineStalled)
        XCTAssertEqual(heartbeat.observe(capturedFrameCount: 200), .pipelineRecovered)
        XCTAssertFalse(heartbeat.isStalled)
    }

    func testPipelineHeartbeatFailsImmediatelyOnWriterError() {
        var heartbeat = AudioPipelineHeartbeat(unchangedPollLimit: 30)

        XCTAssertEqual(
            heartbeat.observe(capturedFrameCount: 100, hasWriteError: true),
            .pipelineStalled
        )
        XCTAssertTrue(heartbeat.isStalled)
    }
}

extension SystemAudioCaptureScopeTests {
    private var testURL: URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "system.m4a")
    }

    func testRouteChangeReopensOnlyOriginalProcessesAndReportsFrames() async throws {
        let reconnecting = expectation(description: "reconnecting")
        let recovered = expectation(description: "frames resumed")
        var taps: [FakeSystemTap] = []
        var reads = 0
        let source = SystemAudioCaptureSource(scope: .meetingProcesses([81]), makeTap: {
            let tap = FakeSystemTap()
            tap.advancing = !taps.isEmpty
            taps.append(tap)
            return tap
        }, readRoute: {
            reads += 1
            return OutputRoute(device: reads == 1 ? 1 : 2, sampleRate: 48_000)
        }, pollInterval: .milliseconds(5))
        source.onConnectionStateChange = {
            if $0 == .pipelineReconnecting { reconnecting.fulfill() }
            if $0 == .pipelineRecovered { recovered.fulfill() }
        }
        try await source.prepare(outputURL: testURL)
        try await source.start()
        source.setPaused(true)
        await fulfillment(of: [reconnecting, recovered], timeout: 3, enforceOrder: true)
        await source.cancel()
        XCTAssertEqual(taps.count, 2)
        XCTAssertTrue(taps.allSatisfy { $0.objectIDs == [81] && $0.paused })
        XCTAssertTrue(taps.last?.cancelled == true)
    }

    func testFrozenTapRetriesTwiceAndKeepsFirstSegment() async throws {
        let stalled = expectation(description: "retry limit")
        var taps: [FakeSystemTap] = []
        let source = SystemAudioCaptureSource(scope: .explicitManualGlobal, makeTap: {
            let tap = FakeSystemTap()
            tap.frames = taps.isEmpty ? 480 : 0
            taps.append(tap)
            return tap
        }, readRoute: { nil }, pollInterval: .milliseconds(3))
        source.onConnectionStateChange = { if $0 == .pipelineStalled { stalled.fulfill() } }
        let url = testURL
        try await source.prepare(outputURL: url)
        try await source.start()
        await fulfillment(of: [stalled], timeout: 4)
        let track = try await source.stop()
        XCTAssertEqual(track.fileURL, url)
        XCTAssertEqual(taps.count, 3)
        XCTAssertTrue(taps.allSatisfy { $0.stopped })
        XCTAssertEqual(taps.last?.destination?.lastPathComponent, "system-part-1.m4a")
    }

    func testStopWhileReplacementTapHasNoFramesKeepsFinishedAudio() async throws {
        let started = expectation(description: "replacement started")
        var taps: [FakeSystemTap] = []
        let source = SystemAudioCaptureSource(scope: .explicitManualGlobal, makeTap: {
            let tap = FakeSystemTap()
            if taps.isEmpty { tap.frames = 480 } else { tap.onStart = { started.fulfill() } }
            taps.append(tap)
            return tap
        }, readRoute: { nil }, pollInterval: .milliseconds(15))
        let url = testURL
        try await source.prepare(outputURL: url)
        try await source.start()
        await fulfillment(of: [started], timeout: 4)
        let track = try await source.stop()
        XCTAssertEqual(track.fileURL, url)
        XCTAssertEqual(taps.count, 2)
        XCTAssertTrue(taps.allSatisfy { $0.stopped })
    }

    func testWriterFailureStopsWithoutRetry() async throws {
        let failed = expectation(description: "writer failure")
        var taps: [FakeSystemTap] = []
        let source = SystemAudioCaptureSource(scope: .explicitManualGlobal, makeTap: {
            let tap = FakeSystemTap()
            tap.hasWriteError = true
            taps.append(tap)
            return tap
        }, readRoute: { nil }, pollInterval: .milliseconds(3))
        source.onConnectionStateChange = { if $0 == .writerFailed { failed.fulfill() } }
        try await source.prepare(outputURL: testURL)
        try await source.start()
        await fulfillment(of: [failed], timeout: 3)
        await source.cancel()
        XCTAssertEqual(taps.count, 1)
    }
}

private final class FakeSystemTap: SystemTap {
    var currentLevel: Float = 0
    var frames: UInt64 = 0
    var advancing = false
    var capturedFrameCount: UInt64 {
        if advancing { frames += 480 }
        return frames
    }
    var firstSampleTime: TimeInterval = 10
    var lastSampleTime: TimeInterval = 10.01
    var hasWriteError = false
    var objectIDs: [NSNumber]?
    var destination: URL?
    var paused = false
    func setCapturePaused(_ paused: Bool) { self.paused = paused }
    var cancelled = false
    var stopped = false

    func prepare(outputURL: URL) throws { destination = outputURL }
    func prepare(outputURL: URL, includedProcessObjectIDs: [NSNumber]) throws {
        destination = outputURL
        objectIDs = includedProcessObjectIDs
    }
    var onStart: (() -> Void)?
    func start() throws { onStart?() }
    func stop() throws { stopped = true }
    func cancel() { cancelled = true }
}
