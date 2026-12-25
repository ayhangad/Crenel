import Foundation
import XCTest
@testable import Crenel

final class AuditRegressionTests: XCTestCase {
    // MARK: - MeetingFlowMachine

    func testMeetingFlowAllowsProcessingFromUpcomingAndFailedAndTracksRetryPhase() throws {
        var machine = MeetingFlowMachine()
        let meeting = Meeting(
            id: UUID(),
            title: "Design Sync",
            startDate: Date().addingTimeInterval(300),
            endDate: Date().addingTimeInterval(2_100),
            meetingURL: URL(string: "https://meet.google.com/abc-defg-hij")
        )
        try machine.send(.detectedUpcomingMeeting(meeting))
        try machine.send(.processingStarted)
        XCTAssertEqual(machine.state.phase, .uploading)

        try machine.send(.fail(AppFailure(category: .provider, title: "Failed", message: "Transcription timed out", recoveryAction: .retry)))
        XCTAssertEqual(machine.state.phase, .failed)
        XCTAssertEqual(machine.retryPhase, .uploading)

        try machine.send(.processingStarted)
        XCTAssertEqual(machine.state.phase, .uploading)
    }

    // MARK: - Storage & Keychain Debug Isolation + Permissions

    func testDebugStorageAndKeychainIsolationAndPrivatePermissions() throws {
        #if DEBUG
        XCTAssertEqual(AppStorageLayout.defaultFolderName, "Crenel Dev")
        XCTAssertEqual(KeychainAPIKeyRepository.servicePrefix, "gad.Crenel.dev")
        #else
        XCTAssertEqual(AppStorageLayout.defaultFolderName, "Crenel")
        XCTAssertEqual(KeychainAPIKeyRepository.servicePrefix, "gad.Crenel")
        #endif

        let root = FileManager.default.temporaryDirectory
            .appending(path: "crenel-perm-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let layout = AppStorageLayout(root: root)
        try layout.createDirectories()

        let dirPerms = (try FileManager.default.attributesOfItem(atPath: root.path)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirPerms, 0o700)

        let secretFile = root.appending(path: "secret.json", directoryHint: .notDirectory)
        try AppStorageLayout.writePrivateData(Data("{\"ok\":true}".utf8), to: secretFile)
        let filePerms = (try FileManager.default.attributesOfItem(atPath: secretFile.path)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(filePerms, 0o600)
    }

    // MARK: - FileMeetingRepository schema safety & Retention protection

    func testLoadAllDoesNotQuarantineUnsupportedSchemaMeeting() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "crenel-schema-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let repo = FileMeetingRepository(rootURL: root)
        try await repo.prepare()

        let futureID = UUID()
        let folder = root.appending(path: "Meetings/\(futureID.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let futureJSON = """
        {
          "schemaVersion": 99,
          "id": "\(futureID.uuidString)",
          "title": "Future Meeting",
          "startedAt": "2026-12-15T10:00:00Z",
          "endedAt": "2026-12-15T10:30:00Z",
          "audioFileName": "audio.m4a",
          "processingStatus": "completed"
        }
        """
        try Data(futureJSON.utf8).write(to: folder.appending(path: "metadata.json", directoryHint: .notDirectory))

        let meetings = try await repo.loadAll()
        XCTAssertTrue(meetings.isEmpty)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: folder.path),
            "Meetings written by newer app versions must not be moved to quarantine"
        )
    }

    func testRetentionCleanupRespectsProtectedMeetingIDs() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "crenel-retention-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let repo = FileMeetingRepository(rootURL: root)
        try await repo.prepare()

        let oldDate = Date(timeIntervalSinceNow: -40 * 86_400)
        let protected = try await saveDummyMeeting(repo: repo, root: root, title: "Protected", startedAt: oldDate)
        let expired = try await saveDummyMeeting(repo: repo, root: root, title: "Expired", startedAt: oldDate)

        let cleanup = MeetingRetentionCleanupService(repository: repo)
        let report = try await cleanup.cleanup(
            policy: try XCTUnwrap(MeetingRetentionPolicy(deletingAfterDays: 7)),
            excluding: [protected.id]
        )

        XCTAssertEqual(report.deletedMeetingIDs, [expired.id])
        let remaining = try await repo.loadAll()
        XCTAssertEqual(remaining.map(\.id), [protected.id])
    }

    private func saveDummyMeeting(
        repo: FileMeetingRepository,
        root: URL,
        title: String,
        startedAt: Date
    ) async throws -> StoredMeeting {
        let sessionID = UUID()
        let tempDir = root.appending(path: "tmp-\(sessionID.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let audio = tempDir.appending(path: "recording.m4a", directoryHint: .notDirectory)
        try Data([0x00, 0x01]).write(to: audio)
        var session = RecordingSession(
            id: sessionID,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(600),
            audioFileURL: audio
        )
        session.customTitle = title
        let capture = RecordingCaptureResult(session: session, tracks: [])
        return try await repo.saveCapture(capture)
    }

    // MARK: - Codex Chat Safety & Session ID Validation

    func testCodexChatDisablesShellAndValidatesSessionID() {
        XCTAssertNil(AgentChatTurn.validatedSessionID(nil))
        XCTAssertNil(AgentChatTurn.validatedSessionID(""))
        XCTAssertNil(AgentChatTurn.validatedSessionID("-dangerous-flag"))
        XCTAssertNil(AgentChatTurn.validatedSessionID("sess;rm -rf /"))
        XCTAssertNil(AgentChatTurn.validatedSessionID("../escape"))
        XCTAssertEqual(AgentChatTurn.validatedSessionID("thread_abc-123"), "thread_abc-123")

        let turn = AgentChatTurn(
            tool: .codex,
            model: "gpt-5",
            sessionID: "-bad-flag",
            resumes: true,
            meetingFolder: URL(fileURLWithPath: "/tmp/meeting"),
            prompt: "Summarize"
        )
        let args = turn.arguments
        XCTAssertFalse(args.contains("-bad-flag"))
        XCTAssertFalse(args.contains("resume"))
        for feature in CodexSafety.chatDisabledFeatures {
            XCTAssertTrue(args.contains(feature), "Expected Codex chat to disable \(feature)")
        }
    }

    // MARK: - MeetingURLMatcher Scheme Enforcement

    func testMeetingURLMatcherRejectsNonHTTPSchemes() {
        let matcher = MeetingURLMatcher()
        XCTAssertNil(matcher.firstMeetingURL(explicitURL: URL(string: "file:///etc/passwd"), location: nil, notes: nil))
        XCTAssertNil(matcher.firstMeetingURL(explicitURL: URL(string: "javascript:alert(1)"), location: nil, notes: nil))
        XCTAssertNil(matcher.firstMeetingURL(explicitURL: URL(string: "smb://meet.google.com/abc-defg-hij"), location: nil, notes: nil))
        XCTAssertEqual(
            matcher.firstMeetingURL(explicitURL: nil, location: nil, notes: "Join: https://meet.google.com/abc-defg-hij")?.absoluteString,
            "https://meet.google.com/abc-defg-hij"
        )
    }

    // MARK: - TaskInputParser, TaskRecurrence, TaskItem

    func testTaskInputParserHandlesNFDAndStaleIndicesAndNightMinutes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10, minute: 0))!
        let parser = TaskInputParser(calendar: calendar)

        // NFD decomposed Turkish string ("Yarın" / "gönder" with combining marks)
        let nfd = "Raporu go\u{0308}nder yarın".decomposedStringWithCanonicalMapping
        let nfdSuggestions = parser.suggestions(for: nfd, now: now)
        let nfdResult = parser.apply(nfdSuggestions, to: nfd)
        XCTAssertNotNil(nfdResult.dueDate)

        // Safe apply with out-of-bounds suggestion range must not crash
        let longText = "a much longer string than hi"
        let stale = TaskInputSuggestion(
            id: "stale",
            kind: .priority(.high),
            range: longText.startIndex..<longText.endIndex,
            matchedText: longText,
            label: "High"
        )
        let applied = parser.apply([stale], to: "hi")
        XCTAssertEqual(applied.title, "hi")
        XCTAssertEqual(applied.priority, .high)

        // Night 12:30 should preserve :30 instead of dropping minutes to midnight
        let nightText = "Deploy gece 12:30"
        let nightResult = parser.apply(parser.suggestions(for: nightText, now: now), to: nightText)
        if let due = nightResult.dueDate {
            let comps = calendar.dateComponents([.hour, .minute], from: due)
            XCTAssertEqual(comps.minute, 30)
        } else {
            XCTFail("Expected night 12:30 to parse a due date")
        }
    }

    func testTaskRecurrenceWeeklyAcrossYearBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2 // Monday
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let anchor = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9))! // Mon Dec 28, 2026
        let recurrence = TaskRecurrence(frequency: .weekly, interval: 1, weekdays: [2]) // Every Monday
        let next = recurrence.nextOccurrence(after: anchor, calendar: calendar)

        let expected = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!
        XCTAssertEqual(next, expected)
    }

    func testRecurringTaskCompletionCopiesMetadataAndFastForwardsOverdue() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let anchor = calendar.date(from: DateComponents(year: 2025, month: 1, day: 1, hour: 9))!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
        let meetingID = UUID()
        let actionID = UUID()

        let task = TaskItem(
            title: "Daily standup notes",
            dueDate: anchor,
            dueHasTime: true,
            recurrence: TaskRecurrence(frequency: .daily, interval: 1),
            sourceMeetingID: meetingID,
            sourceActionID: actionID,
            sourceTime: 42.5,
            sourceSpeakerID: "speaker_0"
        )

        let outcome = try XCTUnwrap(task.completingRecurrence(at: now, calendar: calendar))
        XCTAssertEqual(outcome.history.sourceMeetingID, meetingID)
        XCTAssertEqual(outcome.history.sourceActionID, actionID)
        XCTAssertEqual(outcome.history.sourceTime, 42.5)
        XCTAssertEqual(outcome.history.sourceSpeakerID, "speaker_0")
        XCTAssertNotNil(outcome.next.dueDate)
        XCTAssertGreaterThan(outcome.next.dueDate ?? .distantPast, now)

        // Decoding task with nil dueDate must normalize dueHasTime to false
        let json = """
        {
          "id": "\(UUID().uuidString)",
          "title": "Test",
          "dueHasTime": true,
          "status": "open",
          "priority": 0,
          "createdAt": 0,
          "updatedAt": 0
        }
        """
        let decoded = try JSONDecoder().decode(TaskItem.self, from: Data(json.utf8))
        XCTAssertNil(decoded.dueDate)
        XCTAssertFalse(decoded.dueHasTime)
    }

    // MARK: - MeetingMicrophoneGate NTP Step-Back

    func testMicrophoneGateManualMuteSurvivesNTPClockStepBack() {
        let t0 = Date(timeIntervalSince1970: 2_000)
        var gate = MeetingMicrophoneGate(recordingStartedAt: t0)
        // Client reports open at t0 + 100
        _ = gate.observeClientState(.open, confidence: .confirmed, at: t0.addingTimeInterval(100))
        // NTP steps clock backwards to t0 + 50; manual mute MUST still win
        let event = gate.setManualState(.closed, at: t0.addingTimeInterval(50))
        XCTAssertNotNil(event)
        XCTAssertEqual(gate.state, .closed)
    }

    // MARK: - SparkleAppUpdater Reset

    @MainActor
    func testSparkleAppUpdaterResetsWhenDismissedOrMissingReply() {
        let updater = SparkleAppUpdater()
        var phases: [AppUpdatePhase] = []
        updater.onPhaseChange = { phases.append($0) }

        updater.dismissUpdateInstallation()
        XCTAssertEqual(phases.last, .idle)

        updater.installAndRelaunch()
        XCTAssertEqual(phases.last, .idle)
    }

    // MARK: - RecordingRecoveryService Single-Track

    func testRecordingRecoveryRecoversSingleTrackCapture() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "crenel-recovery-single-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let layout = AppStorageLayout(root: root)
        try layout.createDirectories()
        let repo = FileMeetingRepository(rootURL: root)
        try await repo.prepare()

        let sessionID = UUID()
        let sessionDir = layout.temporary.appending(path: sessionID.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        let micURL = sessionDir.appending(path: "microphone.m4a", directoryHint: .notDirectory)
        try Data(repeating: 0x11, count: 64).write(to: micURL)

        var session = RecordingSession(id: sessionID, startedAt: Date(timeIntervalSince1970: 1_765_789_200))
        session.customTitle = "Solo Mic Call"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(session).write(to: sessionDir.appending(path: "session.json", directoryHint: .notDirectory))

        let service = RecordingRecoveryService(
            repository: repo,
            rootURL: root,
            durationLoader: { _ in 42.0 }
        )
        let report = await service.recoverInterruptedCaptures()
        XCTAssertEqual(report.recoveredMeetings.count, 1)
        XCTAssertEqual(report.recoveredMeetings.first?.title, "Solo Mic Call")
        XCTAssertEqual(report.preservedCount, 0)
    }

    // MARK: - Anthropic Key Validator & Markdown Sanitization

    func testAnthropicKeyValidatorCallsModelsEndpointAndSurfacesAuthFailure() async throws {
        final class MockHTTP: AgentHTTPClient, @unchecked Sendable {
            let status: Int
            var capturedRequest: URLRequest?
            init(status: Int) { self.status = status }
            func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                capturedRequest = request
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: status,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data("{}".utf8), response)
            }
        }

        let okHTTP = MockHTTP(status: 200)
        let okValidator = AnthropicAPIKeyValidator(http: okHTTP)
        try await okValidator.validate("sk-ant-valid-key")
        XCTAssertEqual(okHTTP.capturedRequest?.httpMethod, "GET")
        XCTAssertEqual(okHTTP.capturedRequest?.value(forHTTPHeaderField: "x-api-key"), "sk-ant-valid-key")

        let failValidator = AnthropicAPIKeyValidator(http: MockHTTP(status: 401))
        do {
            try await failValidator.validate("sk-ant-bad-key")
            XCTFail("Expected unauthorized error")
        } catch let error as AgentError {
            XCTAssertEqual(error, .authentication(.anthropic))
        }
    }

    func testMarkdownFormatterCollapsesInjectedNewlines() {
        let summary = MeetingSummary(
            overview: "Overview text.",
            decisions: ["Line one\n## Injected Heading"],
            actionItems: [ActionItem(title: "Task\nwith newline", assignee: "Ada\r\nLovelace")],
            model: "test"
        )
        let meeting = StoredMeeting(
            id: UUID(),
            title: "Title\nInjected",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_600),
            sourceMeeting: nil,
            audioFileName: "audio.m4a",
            processingStatus: .completed
        )
        let transcription = StoredTranscription(
            transcript: Transcript(text: "Hello", segments: []),
            summary: summary
        )
        let md = MeetingMarkdownFormatter.markdown(meeting: meeting, transcription: transcription)
        XCTAssertTrue(md.hasPrefix("# Title Injected\n"))
        XCTAssertFalse(md.contains("\n## Injected Heading"))
        XCTAssertFalse(md.contains("Task\nwith newline"))
    }

    // MARK: - Settings Search Integrity

    func testSettingsSearchCategoryPairsAreUniqueAndIncludeScreenshots() {
        let pairs = SettingsCategory.allCases.flatMap { cat in
            cat.searchTitles.map { "\(cat.rawValue)|\($0)" }
        }
        XCTAssertEqual(pairs.count, Set(pairs).count, "Duplicate (category, title) pairs found in SettingsCategory.searchTitles")
        XCTAssertTrue(SettingsCategory.general.searchTitles.contains("Screen recording"))
    }

    // MARK: - Regression fixes after the audit

    func testShorterRetentionNeedsConfirmation() {
        XCTAssertTrue(SettingsView.retentionShortens(from: nil, to: 7))
        XCTAssertTrue(SettingsView.retentionShortens(from: 30, to: 7))
        XCTAssertFalse(SettingsView.retentionShortens(from: 7, to: 30))
        XCTAssertFalse(SettingsView.retentionShortens(from: 30, to: 30))
    }

    func testPausableScheduleStopsTickingWhilePaused() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let now = start.addingTimeInterval(125)
        let paused = Array(HudPausableSchedule(from: start, by: 60, paused: true)
            .entries(from: now, mode: .normal).prefix(3))
        XCTAssertEqual(paused, [now])
        let running = Array(HudPausableSchedule(from: start, by: 60, paused: false)
            .entries(from: now, mode: .normal).prefix(3))
        XCTAssertEqual(running, [start.addingTimeInterval(120), start.addingTimeInterval(180), start.addingTimeInterval(240)])
    }

    func testCorruptTaskSidecarIsBackedUpAndReplacedOnUpdate() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "reminders-sidecar.json")
        try Data("not json".utf8).write(to: url)

        let sidecar = TaskSidecarFile(url: url)
        try await sidecar.update { $0.listIdentifier = "list-1" }

        let backup = directory.appending(path: "reminders-sidecar.corrupt.json")
        XCTAssertEqual(try Data(contentsOf: backup), Data("not json".utf8))
        let reopened = TaskSidecarFile(url: url)
        let listIdentifier = await reopened.load().listIdentifier
        XCTAssertEqual(listIdentifier, "list-1")
    }
}
