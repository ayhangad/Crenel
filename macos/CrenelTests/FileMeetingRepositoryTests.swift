import CoreGraphics
import Foundation
import XCTest
@testable import Crenel

final class FileMeetingRepositoryTests: XCTestCase {
    private var root: URL!
    private var repository: FileMeetingRepository!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "MeetingRepositoryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        repository = FileMeetingRepository(rootURL: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testPrepareCreatesApplicationDirectories() async throws {
        try await repository.prepare()

        for name in ["Meetings", "Tasks", "Temporary", "Recovery"] {
            var isDirectory: ObjCBool = false
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: root.appending(path: name).path,
                isDirectory: &isDirectory
            ))
            XCTAssertTrue(isDirectory.boolValue)
        }
    }

    func testSaveIsAtomicCleansTemporaryFilesAndLoadsAfterRestart() async throws {
        let capture = try makeCapture(
            title: "Ürün / Haftalık: Plan?",
            startedAt: Date(timeIntervalSince1970: 1_720_980_000)
        )

        let stored = try await repository.saveCapture(capture)

        XCTAssertEqual(stored.schemaVersion, StoredMeeting.currentSchemaVersion)
        XCTAssertFalse(stored.audioFileName.contains("/"))
        XCTAssertTrue(stored.audioFileName.hasSuffix(".m4a"))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: capture.session.audioFileURL!.deletingLastPathComponent().path
        ))

        let finalDirectory = root.appending(path: "Meetings/\(stored.id.uuidString)")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: finalDirectory.appending(path: "metadata.json").path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: finalDirectory.appending(path: stored.audioFileName).path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: finalDirectory.appending(path: "microphone.m4a").path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: finalDirectory.appending(path: "system-audio.m4a").path
        ))

        let restartedRepository = FileMeetingRepository(rootURL: root)
        let restartedMeetings = try await restartedRepository.loadAll()
        XCTAssertEqual(restartedMeetings, [stored])
    }

    func testLoadSortsNewestFirstAndConcurrentSavesAreSerialized() async throws {
        let oldCapture = try makeCapture(
            title: "Old",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let newCapture = try makeCapture(
            title: "New",
            startedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        async let oldMeeting = repository.saveCapture(oldCapture)
        async let newMeeting = repository.saveCapture(newCapture)
        _ = try await [oldMeeting, newMeeting]

        let loaded = try await repository.loadAll()
        XCTAssertEqual(loaded.map(\.title), ["New", "Old"])
    }

    func testCorruptAndIncompleteDirectoriesMoveToRecovery() async throws {
        try await repository.prepare()
        let corrupt = root.appending(path: "Meetings/corrupt", directoryHint: .isDirectory)
        let staging = root.appending(path: "Meetings/.staging-leftover", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("not-json".utf8).write(to: corrupt.appending(path: "metadata.json"))

        let loaded = try await repository.loadAll()
        XCTAssertTrue(loaded.isEmpty)

        let recoveryEntries = try FileManager.default.contentsOfDirectory(
            at: root.appending(path: "Recovery"),
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(recoveryEntries.count, 2)
        XCTAssertTrue(recoveryEntries.contains { $0.lastPathComponent.hasPrefix("Corrupt-") })
        XCTAssertTrue(recoveryEntries.contains { $0.lastPathComponent.hasPrefix("Incomplete-") })
    }

    func testMetadataCannotReferenceAudioOutsideItsMeetingDirectory() async throws {
        try await repository.prepare()
        let meeting = StoredMeeting(
            id: UUID(),
            title: "Unsafe",
            startedAt: .now,
            endedAt: .now,
            sourceMeeting: nil,
            audioFileName: "../outside.m4a"
        )
        let directory = root.appending(
            path: "Meetings/\(meeting.id.uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(meeting).write(to: directory.appending(path: "metadata.json"))
        try Data("outside".utf8).write(to: root.appending(path: "Meetings/outside.m4a"))

        let loaded = try await repository.loadAll()

        XCTAssertTrue(loaded.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testDeleteRemovesMeetingAndAllLinkedFiles() async throws {
        let stored = try await repository.saveCapture(try makeCapture(title: "Delete", startedAt: .now))

        try await repository.delete(id: stored.id)

        let loaded = try await repository.loadAll()
        XCTAssertTrue(loaded.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: root.appending(path: "Meetings/\(stored.id.uuidString)").path
        ))
    }

    /// The whole folder goes, under its own name, so putting it back restores the meeting.
    func testDeletedMeetingsGoToTheTrash() async throws {
        let bin = root.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        // Through the protocol, as the app calls it.
        let repository: any MeetingRepository = FileMeetingRepository(rootURL: root, trash: {
            try FileManager.default.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent))
        })
        let stored = try await repository.saveCapture(try makeCapture(title: "Delete", startedAt: .now))
        try await repository.moveToTrash(id: stored.id)
        let left = try await repository.loadAll()
        XCTAssertTrue(left.isEmpty)
        let trashed = bin.appending(path: stored.id.uuidString)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashed.appending(path: stored.audioFileName).path))
        try FileManager.default.moveItem(at: trashed, to: root.appending(path: "Meetings/\(stored.id.uuidString)"))
        let back = try await repository.loadAll()
        XCTAssertEqual(back.map(\.id), [stored.id])
        try await repository.moveToTrash(id: UUID())
    }

    func testSaveTranscriptionPersistsSummaryAndMarkdownAtomically() async throws {
        let meeting = try await repository.saveCapture(
            try makeCapture(title: "Markdown Meeting", startedAt: .now)
        )
        let transcript = Transcript(
            text: "Karar verdik: V1 devam edecek.",
            languageCode: "tr",
            segments: [TranscriptSegment(
                speakerID: "speaker_0",
                startTime: 3,
                endTime: 6,
                text: "Karar verdik: V1 devam edecek."
            )]
        )
        let summary = MeetingSummary(
            overview: "V1 kapsamı konuşuldu.",
            decisions: ["V1 devam edecek."],
            actionItems: []
        )

        let updated = try await repository.saveTranscription(
            TranscriptionResult(transcript: transcript),
            summary: summary,
            for: meeting
        )

        XCTAssertEqual(updated.processingStatus, .completed)
        let loadedTranscription = try await repository.loadTranscription(for: meeting.id)
        let stored = try XCTUnwrap(loadedTranscription)
        XCTAssertEqual(stored.summary, summary)
        let loadedMarkdown = try await repository.loadMarkdown(for: meeting.id)
        let markdown = try XCTUnwrap(loadedMarkdown)
        XCTAssertTrue(markdown.contains("# Markdown Meeting"))
        XCTAssertTrue(markdown.contains("## Decisions"))
        XCTAssertTrue(markdown.contains("V1 devam edecek."))
        let directory = root.appending(path: "Meetings/\(meeting.id.uuidString)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "meeting.md").path))
    }

    func testEditRefreshesMarkdownPreservesNotesAndAllowsUnlinkAfterAudioDeletion() async throws {
        let original = try await repository.saveCapture(try makeCapture(title: "Before", startedAt: .now))
        let transcript = Transcript(text: "Keep these words", languageCode: "en", segments: [])
        let ready = try await repository.saveTranscription(TranscriptionResult(transcript: transcript),
                                                           summary: nil, for: original)
        try await repository.deleteAudio(for: ready)
        let event = Meeting(title: "Past call", startDate: .distantPast, endDate: .now)
        let updated = try await repository.editRecording(id: original.id, title: " After ", event: event)
        XCTAssertEqual(updated.title, "After")
        XCTAssertEqual(updated.sourceMeeting?.id, event.id)
        let markdown = try await repository.loadMarkdown(for: original.id)
        XCTAssertTrue(markdown?.contains("After") == true)
        let stored = try await repository.loadTranscription(for: original.id)
        XCTAssertEqual(stored?.transcript.text, transcript.text)
        _ = try await repository.editRecording(id: original.id, title: "After", event: nil)
        let reloaded = try await FileMeetingRepository(rootURL: root).load(id: original.id)
        XCTAssertEqual(reloaded?.title, "After")
        XCTAssertNil(reloaded?.sourceMeeting)
        do {
            _ = try await repository.editRecording(id: original.id, title: "   ", event: nil)
            XCTFail("An empty title must not be saved")
        } catch RecordingEditError.invalidTitle {}
    }

    func testFileNameSanitizesAndLimitsLongTitles() {
        let title = String(repeating: "Çok/Uzun:*? Başlık ", count: 20)
        let fileName = MeetingFileName.audioFileName(
            title: title,
            startedAt: Date(timeIntervalSince1970: 0),
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            calendar: Calendar(identifier: .gregorian)
        )

        XCTAssertFalse(fileName.contains("/"))
        XCTAssertFalse(fileName.contains(":"))
        XCTAssertLessThan(fileName.count, 90)
        XCTAssertTrue(fileName.hasSuffix("_aaaaaaaa.m4a"))
    }

    func testRenamingSpeakerPersistsAcrossReloadAndUpdatesActionOwnership() async throws {
        let meeting = try await repository.saveCapture(try makeCapture(title: "İsimsiz Toplantı", startedAt: .now))
        let segment = TranscriptSegment(speakerID: "speaker_0", startTime: 45, endTime: 50, text: "Teklifi ben göndereceğim.")
        let transcript = Transcript(text: segment.text, languageCode: "tr", segments: [segment])
        let summary = MeetingSummary(overview: "Teklif görüşüldü.", decisions: [], actionItems: [
            ActionItem(title: "Teklifi gönder", speakerID: "speaker_0", sourceSegmentID: segment.id, sourceTime: 45)
        ], suggestedTitle: "Teklif görüşmesi", model: "fixture")
        _ = try await repository.saveTranscription(.init(transcript: transcript), summary: summary, for: meeting)
        let metadataURL = root.appending(path: "Meetings/\(meeting.id.uuidString)/metadata.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(StoredMeeting.self, from: Data(contentsOf: metadataURL))
        XCTAssertFalse(metadata.summaryNeedsAttention ?? true)
        let audioURL = await repository.audioFileURL(for: metadata)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path))
        let loaded = try await repository.loadAll()
        XCTAssertEqual(loaded.map(\.id), [meeting.id])
        let renamed = try await repository.renameSpeaker(meetingID: meeting.id, speakerID: "speaker_0", name: "Ayşe")
        XCTAssertEqual(renamed.title, "Teklif görüşmesi")
        let restarted = FileMeetingRepository(rootURL: root)
        let stored = try await restarted.loadTranscription(for: meeting.id)
        XCTAssertEqual(stored?.transcript.segments.first?.speakerName, "Ayşe")
        XCTAssertEqual(stored?.summary?.actionItems.first?.assignee, "Ayşe")
        let markdown = try await restarted.loadMarkdown(for: meeting.id)
        XCTAssertTrue(markdown?.contains("Ayşe") == true)
        XCTAssertTrue(markdown?.contains("00:45") == true)
    }

    func testLegacyExtractorNotesAreFlaggedOnceForAIRewrite() async throws {
        let legacy = try await repository.saveCapture(try makeCapture(title: "İsimsiz Toplantı", startedAt: .now))
        let modern = try await repository.saveCapture(try makeCapture(title: "Planning", startedAt: .now.addingTimeInterval(-60)))
        let transcript = Transcript(text: "Merhaba.", languageCode: "tr", segments: [])
        _ = try await repository.saveTranscription(
            .init(transcript: transcript),
            summary: MeetingSummary(overview: "Merhaba.", decisions: [], actionItems: []),
            for: legacy
        )
        _ = try await repository.saveTranscription(
            .init(transcript: transcript),
            summary: MeetingSummary(overview: "Plan.", decisions: [], actionItems: [], suggestedTitle: "Plan", model: "fixture"),
            for: modern
        )

        let flagged = try await repository.flagLegacySummaries()
        let flaggedAgain = try await repository.flagLegacySummaries()

        XCTAssertEqual(flagged, 1)
        XCTAssertEqual(flaggedAgain, 0)
        let stored = try await repository.loadTranscription(for: legacy.id)
        XCTAssertEqual(stored?.summaryFailure, FileMeetingRepository.legacySummaryFailure)
        XCTAssertEqual(stored?.summary?.overview, "Merhaba.")
        let meetings = try await repository.loadAll()
        XCTAssertEqual(meetings.first { $0.id == legacy.id }?.summaryNeedsAttention, true)
        XCTAssertEqual(meetings.first { $0.id == modern.id }?.summaryNeedsAttention, false)
        let modernStored = try await repository.loadTranscription(for: modern.id)
        XCTAssertNil(modernStored?.summaryFailure)
    }

    func testCompletedMigrationSkipsTranscriptReadsAcrossLaunchesAndLoadReadsOnlyRequestedID() async throws {
        let meeting = try await repository.saveCapture(try makeCapture(title: "Example", startedAt: .now))
        _ = try await repository.saveTranscription(.init(transcript: Transcript(text: "Text", languageCode: "en", segments: [])),
            summary: MeetingSummary(overview: "Modern", decisions: [], actionItems: [], model: "fixture"), for: meeting)
        _ = try await repository.flagLegacySummaries()
        let path = root.appending(path: "Meetings").appending(path: meeting.id.uuidString)
        try Data("unreadable transcript".utf8).write(to: path.appending(path: "transcript.json"))
        let reopened = FileMeetingRepository(rootURL: root)
        let count = try await reopened.flagLegacySummaries()
        XCTAssertEqual(count, 0)
        let other = root.appending(path: "Meetings").appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let loaded = try await (reopened as any MeetingRepository).load(id: meeting.id)
        XCTAssertEqual(loaded?.id, meeting.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "A point lookup must not scan or move unrelated directories")
    }

    func testUnreadableTranscriptDoesNotKeepTheLegacyScanRunningOnEveryLaunch() async throws {
        let damaged = try await repository.saveCapture(try makeCapture(title: "Damaged", startedAt: .now))
        _ = try await repository.saveTranscription(.init(transcript: Transcript(text: "Text", languageCode: "en", segments: [])),
            summary: MeetingSummary(overview: "Modern", decisions: [], actionItems: [], model: "fixture"), for: damaged)
        let path = root.appending(path: "Meetings").appending(path: damaged.id.uuidString)
        try Data("unreadable transcript".utf8).write(to: path.appending(path: "transcript.json"))

        _ = try await repository.flagLegacySummaries()

        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: ".legacy-summary-scan-v1").path))
    }

    func testCombinedScreenshotsKeepBothFilesAtTheirNewOffsets() throws {
        let first = root.appending(path: "first")
        let second = root.appending(path: "second")
        let output = root.appending(path: "combined")
        for folder in [first, second] {
            try MeetingScreenshotStore.append([Self.image()], offset: 2, to: folder)
        }
        try MeetingScreenshotStore.combine([(first, 0), (second, 20)], into: output)
        let result = MeetingScreenshotStore.load(from: output)
        XCTAssertEqual(result.map(\.offset), [2, 22])
        XCTAssertEqual(Set(result.flatMap(\.fileNames)).count, 2)
        XCTAssertEqual(MeetingScreenshotStore.load(from: second).first?.offset, 2)
    }

    func testCombineRejectsMissingAudioWithoutChangingOriginals() async throws {
        let first = try await repository.saveCapture(try makeCapture(title: "First", startedAt: .now))
        let next = try await repository.saveCapture(try makeCapture(title: "Next", startedAt: .now))
        let complete = try await repository.saveTranscription(
            .init(transcript: Transcript(text: "Meeting", languageCode: "en", segments: [])), summary: nil, for: first)
        try await repository.deleteAudio(for: complete)
        let available = await repository.withAvailableAudio([complete, next])
        XCTAssertEqual(available.map(\.id), [next.id])
        do {
            _ = try await repository.combineRecordings(ids: [first.id, next.id], title: "Both", event: nil)
            XCTFail("Deleted audio cannot be combined")
        } catch MeetingRepositoryError.missingFinalAudio {}
        let all = try await repository.loadAll()
        XCTAssertEqual(Set(all.map(\.id)), [first.id, next.id])
    }

    func testScreenshotsTakenWhileRecordingAreSavedAndLinkedUnderTheirSegment() async throws {
        let capture = try makeCapture(title: "Review", startedAt: .now)
        let recordingDirectory = capture.session.audioFileURL!.deletingLastPathComponent()
        try MeetingScreenshotStore.append([Self.image()], offset: 12, to: recordingDirectory)
        try MeetingScreenshotStore.append([Self.image(), Self.image()], offset: 95, to: recordingDirectory)

        let meeting = try await repository.saveCapture(capture)

        XCTAssertEqual(meeting.screenshots?.map(\.offset), [12, 95])
        XCTAssertEqual(meeting.screenshots?.last?.fileNames.count, 2)
        let folder = root.appending(path: "Meetings/\(meeting.id.uuidString)/screenshots")
        for name in meeting.screenshots?.flatMap(\.fileNames) ?? [] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: name).path))
        }

        let transcript = Transcript(text: "a b c", languageCode: "en", segments: [
            TranscriptSegment(speakerID: "speaker_0", startTime: 0, endTime: 10, text: "Opening."),
            TranscriptSegment(speakerID: "speaker_1", startTime: 10, endTime: 60, text: "Here is the chart."),
            TranscriptSegment(speakerID: "speaker_0", startTime: 60, endTime: 120, text: "And the numbers.")
        ])
        _ = try await repository.saveTranscription(TranscriptionResult(transcript: transcript), summary: nil, for: meeting)
        let loadedMarkdown = try await repository.loadMarkdown(for: meeting.id)
        let markdown = try XCTUnwrap(loadedMarkdown)
        let first = try XCTUnwrap(meeting.screenshots?.first?.fileNames.first)
        let chart = try XCTUnwrap(markdown.range(of: "Here is the chart."))
        let firstShot = try XCTUnwrap(markdown.range(of: "](screenshots/\(first))"))
        let numbers = try XCTUnwrap(markdown.range(of: "And the numbers."))
        XCTAssertTrue(chart.upperBound < firstShot.lowerBound && firstShot.upperBound < numbers.lowerBound)
        XCTAssertTrue(markdown.contains("![Screenshot · 00:12](screenshots/\(first))"))
        XCTAssertTrue(markdown.contains("![Screenshot 2 · 01:35]"))
    }

    func testDeletingAudioKeepsAFinishedMeetingLoadableButNeverAnUnfinishedOne() async throws {
        let meeting = try await repository.saveCapture(try makeCapture(title: "Audio", startedAt: .now))
        try await repository.deleteAudio(for: meeting)
        let audio = await repository.audioFileURL(for: meeting)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path), "no transcript yet: audio stays")

        let transcript = Transcript(text: "Hello", languageCode: "en", segments: [])
        let completed = try await repository.saveTranscription(TranscriptionResult(transcript: transcript), summary: nil, for: meeting)
        try await repository.deleteAudio(for: completed)

        XCTAssertFalse(FileManager.default.fileExists(atPath: audio.path))
        let reloaded = try await FileMeetingRepository(rootURL: root).loadAll()
        XCTAssertEqual(reloaded.map(\.id), [meeting.id])
        let recovery = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Recovery").path)
        XCTAssertTrue(recovery.isEmpty)
    }

    private static func image() -> CGImage {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return context.makeImage()!
    }

    private func makeCapture(title: String, startedAt: Date) throws -> RecordingCaptureResult {
        let id = UUID()
        let directory = root
            .appending(path: "Temporary", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let finalAudio = directory.appending(path: "recording.m4a")
        let microphone = directory.appending(path: "microphone.m4a")
        let systemAudio = directory.appending(path: "system-audio.m4a")
        try Data("final".utf8).write(to: finalAudio)
        try Data("microphone".utf8).write(to: microphone)
        try Data("system".utf8).write(to: systemAudio)

        let meeting = Meeting(
            title: title,
            startDate: startedAt,
            endDate: startedAt.addingTimeInterval(1_800)
        )
        let session = RecordingSession(
            id: id,
            meetingID: meeting.id,
            sourceMeeting: meeting,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(600),
            audioFileURL: finalAudio
        )
        return RecordingCaptureResult(
            session: session,
            tracks: [
                CapturedAudioTrack(source: .microphone, fileURL: microphone, firstSampleTime: 1),
                CapturedAudioTrack(source: .systemAudio, fileURL: systemAudio, firstSampleTime: 1)
            ]
        )
    }
}
