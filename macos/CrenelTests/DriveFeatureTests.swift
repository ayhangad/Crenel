@preconcurrency import AVFoundation
import Foundation
import WhisperKit
import XCTest
@testable import Crenel

/// Setup, permissions, the notes folder, the Whisper model and live lines.
@MainActor
final class DriveFeatureTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "DriveFeatureTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "DriveFeatureTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: Permissions

    func testFreshPermissionUsesTheDialogWithoutAReasonPanel() async {
        let state = AppState(), grants = Grants()
        let guide = guide(state, grants)
        grants.onRequest = { XCTAssertNotNil(state.permissionWait); grants.values[$0] = .granted }
        let granted = await guide.obtain(.calendar, for: .calendar)
        XCTAssertTrue(granted)
        XCTAssertNil(state.accessRequest)
        XCTAssertNil(state.permissionWait)
        XCTAssertTrue(grants.opened.isEmpty)
    }

    func testRefusedPermissionExplainsAndGoesOnWhenItIsTurnedOn() async throws {
        let state = AppState(), grants = Grants()
        grants.values[.accessibility] = .blocked
        let guide = guide(state, grants)
        let result = Task { await guide.obtain(.accessibility, for: .muteSync) }
        try await wait { state.accessRequest != nil }
        XCTAssertEqual(state.accessRequest?.wasRefused, true)
        guide.openSettings()
        try await wait { !grants.opened.isEmpty }
        XCTAssertNil(state.accessRequest)
        grants.values[.accessibility] = .granted
        let granted = await result.value
        XCTAssertTrue(granted)
        XCTAssertNil(state.permissionWait)
    }

    func testSkippingAndANewerQuestionBothAnswerNo() async throws {
        let state = AppState(), grants = Grants()
        grants.values[.screenRecording] = .blocked
        grants.values[.accessibility] = .blocked
        let guide = guide(state, grants)
        let first = Task { await guide.obtain(.screenRecording, for: .screenshot) }
        try await wait { state.accessRequest?.capability == .screenRecording }
        let second = Task { await guide.obtain(.accessibility, for: .muteSync) }
        try await wait { state.accessRequest?.capability == .accessibility }
        let replaced = await first.value
        XCTAssertFalse(replaced)
        guide.skip()
        let skipped = await second.value
        XCTAssertFalse(skipped)
        XCTAssertNil(state.accessRequest)
        XCTAssertTrue(grants.opened.isEmpty)
    }

    func testAQuestionAboutARecordingLeavesWithIt() async throws {
        let state = AppState(), grants = Grants()
        grants.values[.accessibility] = .blocked
        let guide = guide(state, grants)
        let asked = Task { await guide.obtain(.accessibility, for: .muteSync) }
        try await wait { state.accessRequest != nil }
        guide.cancelRecordingQuestion()
        let answer = await asked.value
        XCTAssertFalse(answer)
        XCTAssertNil(state.accessRequest)

        let dictation = Task { await guide.obtain(.accessibility, for: .dictation) }
        try await wait { state.accessRequest != nil }
        guide.cancelRecordingQuestion()
        XCTAssertNotNil(state.accessRequest)
        guide.skip()
        _ = await dictation.value
    }

    /// 1.8.1 looked again at every recording. A user who refused once and turned system
    /// audio on later must not be left with microphone-only recordings.
    func testSystemAudioTurnedOnLaterIsFoundWithoutAsking() async {
        let state = AppState(), grants = Grants()
        grants.values[.systemAudio] = .blocked
        let guide = guide(state, grants)
        var probes = 0
        guide.stage.probe = { _ in probes += 1 }
        let refused = await guide.recheck(.systemAudio)
        XCTAssertFalse(refused)
        guide.stage.probe = { grants.values[$0] = .granted }
        let found = await guide.recheck(.systemAudio)
        XCTAssertTrue(found)
        XCTAssertEqual(probes, 1)
        XCTAssertNil(state.accessRequest)
        XCTAssertNil(state.permissionWait)
        XCTAssertTrue(grants.opened.isEmpty)
    }

    private func guide(_ state: AppState, _ grants: Grants) -> PermissionGuide {
        PermissionGuide(appState: state, setup: SetupCoordinator(system: grants.system), defaults: defaults,
                        settingsTimeout: .seconds(2), pollInterval: .milliseconds(10))
    }

    /// Opt-in (`audio-integration-tests.sh`): dictation still works while both sides of a
    /// meeting are written live. Uses the Mac's own speech models.
    func testDictationWorksBesideTheLiveTranscript() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/Crenel.run-audio-integration-tests"))
        let audio = root.appending(path: "speech.aiff")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", audio.path, "The design review moves to Thursday. Please send the budget before lunch."]
        try say.run()
        say.waitUntilExit()

        let recognizers = [LocalSpeechTranscriber(isLongForm: true), LocalSpeechTranscriber(isLongForm: true), LocalSpeechTranscriber()]
        let status = await recognizers[0].assetStatus(localeIdentifier: "en-US")
        try XCTSkipUnless(status == .installed, "English speech model isn't on this Mac")
        for recognizer in recognizers { _ = try await recognizer.start(localeIdentifier: "en-US", vocabulary: []) }
        for recognizer in recognizers {
            let file = try AVAudioFile(forReading: audio)
            while file.framePosition < file.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4_096)!
                try file.read(into: buffer)
                try recognizer.feed(buffer)
            }
        }
        for recognizer in recognizers {
            let text = try await recognizer.finish()
            XCTAssertTrue(text.localizedCaseInsensitiveContains("Thursday"), text)
        }
    }

    // MARK: Setup

    func testSetupConnectsTheCalendarAndFinishes() async {
        var granted = false, finished = 0
        var actions = SetupModel.Actions()
        actions.isGranted = { _ in granted }
        actions.obtain = { capability, _, _ in
            XCTAssertEqual(capability, .calendar)
            granted = true
            return true
        }
        actions.finish = { finished += 1 }
        let model = SetupModel(actions: actions)
        await model.advance()
        XCTAssertEqual(finished, 1)
    }

    func testSetupGoesOnWithoutTheCalendar() async {
        var finished = 0, asked: [Bool] = []
        var actions = SetupModel.Actions()
        actions.obtain = { _, _, direct in asked.append(direct); return false }
        actions.finish = { finished += 1 }
        let model = SetupModel(actions: actions)
        await model.advance()
        XCTAssertEqual(model.fault?.kind, .refused)
        XCTAssertEqual(finished, 0)
        await model.retry()
        XCTAssertEqual(asked, [false, true])
        model.dismissFault()
        XCTAssertEqual(finished, 1)
    }

    func testCloudEngineNeedsAKeyThatWorksAndWhisperStartsItsDownload() async {
        var saved: [CrenelPreferences] = [], downloads = 0
        var actions = SetupModel.Actions()
        actions.save = { saved.append($0); return .succeeded() }
        actions.saveEngineKey = { _, key in key == "good" ? nil : "Wrong key" }
        actions.downloadSpeechModel = { downloads += 1 }
        let model = SetupModel(step: .transcription, actions: actions)
        model.choose(.deepgram)
        await model.advance()
        XCTAssertNotNil(model.fault)
        model.key = "bad"
        await model.advance()
        XCTAssertEqual(model.fault?.message, "Wrong key")
        XCTAssertTrue(saved.isEmpty)
        model.key = "good"
        await model.advance()
        XCTAssertEqual(saved.last?.meetingProcessing.transcription, .deepgram)
        XCTAssertEqual(model.step, .customize)

        model.open(.transcription)
        model.choose(.whisper)
        await model.advance()
        XCTAssertEqual(downloads, 1)
        XCTAssertEqual(saved.last?.meetingProcessing.transcription, .whisper)
    }

    func testBackDropsWhatWasNotSaved() {
        let model = SetupModel(step: .folder)
        model.choose(folder: "/tmp/elsewhere")
        model.back()
        XCTAssertNil(model.preferences.notesFolder)
        XCTAssertEqual(model.step, .customize)
    }

    func testDictationTrialAsksInOrderAndShowsTheWords() async {
        var granted = Set<SetupCapability>(), order: [SetupCapability] = [], started = 0
        var actions = SetupModel.Actions()
        actions.isGranted = { granted.contains($0) }
        actions.obtain = { capability, _, _ in order.append(capability); granted.insert(capability); return true }
        actions.startTrial = { started += 1 }
        let model = SetupModel(step: .dictation, actions: actions)
        await model.advance()
        XCTAssertEqual(order, SetupModel.speechOrder)
        XCTAssertEqual(started, 1)
        XCTAssertEqual(model.trial, .listening)
        model.trialEnded("Merhaba")
        XCTAssertEqual(model.trial, .done("Merhaba"))
        model.trialEnded(nil)
        XCTAssertEqual(model.fault?.kind, .failed)
    }

    // MARK: Notes folder

    func testNoteCopyFollowsTheTitleButNeverOverwritesTheUsersEdits() async throws {
        let folder = root.appending(path: "Vault")
        let notes = NotesFolder(ledgerURL: root.appending(path: "ledger.json"), locale: Locale(identifier: "en_US"))
        let nothing = try await notes.save("a", for: meeting("Plan"))
        XCTAssertNil(nothing)
        await notes.use(folder.path)
        var item = meeting("Plan / review: 1")
        let first = try await notes.save("one", for: item)
        let firstURL = try XCTUnwrap(first)
        XCTAssertFalse(firstURL.lastPathComponent.contains(":"))
        XCTAssertEqual(firstURL.deletingLastPathComponent().standardizedFileURL, folder.standardizedFileURL)

        item.title = "New title"
        let renamed = try await notes.save("two", for: item)
        let renamedURL = try XCTUnwrap(renamed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
        XCTAssertEqual(try String(contentsOf: renamedURL, encoding: .utf8), "two")

        try "mine".write(to: renamedURL, atomically: true, encoding: .utf8)
        // A new object reads the ledger back, like a new launch.
        let later = NotesFolder(ledgerURL: root.appending(path: "ledger.json"), locale: Locale(identifier: "en_US"))
        await later.use(folder.path)
        let skipped = try await later.save("three", for: item)
        XCTAssertNil(skipped)
        XCTAssertEqual(try String(contentsOf: renamedURL, encoding: .utf8), "mine")
    }

    func testNoteCopyKeepsAFileThatWasAlreadyThere() async throws {
        let notes = NotesFolder(ledgerURL: root.appending(path: "ledger.json"))
        await notes.use(root.path)
        let item = meeting("Plan")
        let existing = root.appending(path: NotesFolder.fileName(for: item))
        try "theirs".write(to: existing, atomically: true, encoding: .utf8)
        let copy = try await notes.save("ours", for: item)
        XCTAssertNotEqual(copy?.lastPathComponent, existing.lastPathComponent)
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "theirs")
        XCTAssertNil(NotesFolder.problem(with: root.path))
        XCTAssertNotNil(NotesFolder.problem(with: existing.path + "/inside"))
    }

    private func meeting(_ title: String) -> StoredMeeting {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        return StoredMeeting(id: UUID(), title: title, startedAt: start, endedAt: start.addingTimeInterval(60), sourceMeeting: nil, audioFileName: "a.m4a")
    }

    // MARK: Whisper

    func testModelPausesResumesAndIsReadyOnlyAfterLoading() async throws {
        let base = root.appending(path: "Models"), installer = FakeInstaller()
        let store = SpeechModelStore(base: base, installer: installer, availableCapacity: { _ in nil })
        var ready = 0
        store.onReady = { ready += 1 }
        store.download()
        try await wait { store.status == .downloading(0.4) }
        store.pause()
        XCTAssertEqual(store.status, .paused(0.4))
        XCTAssertNil(SpeechModelStore.installedFolder(in: base))
        installer.finish()
        store.download()
        XCTAssertEqual(store.status, .downloading(0.4))
        try await wait { store.status == .ready }
        XCTAssertEqual(ready, 1)
        XCTAssertNotNil(SpeechModelStore.installedFolder(in: base))
        XCTAssertEqual(SpeechModelStore(base: base, installer: installer, availableCapacity: { _ in nil }).status, .ready)
        store.remove()
        XCTAssertEqual(store.status, .notInstalled)
        XCTAssertNil(SpeechModelStore.installedFolder(in: base))
    }

    func testModelNeedsRoomOnTheDisk() {
        let store = SpeechModelStore(base: root, installer: FakeInstaller(), availableCapacity: { _ in 1_000 })
        store.download()
        guard case .failed = store.status else { return XCTFail("\(store.status)") }
    }

    func testSilenceTheModelFilledInIsDropped() {
        let real = TranscriptionSegment(start: 0, end: 2, text: " Merhaba", avgLogprob: -0.2, noSpeechProb: 0.7)
        let invented = TranscriptionSegment(start: 2, end: 4, text: " Altyazı", avgLogprob: -1.4, noSpeechProb: 0.9)
        let empty = TranscriptionSegment(start: 4, end: 5, text: "  ")
        XCTAssertEqual(WhisperTranscriptionService.phrases(from: [real, invented, empty]).map(\.start), [0])
    }

    func testVoicesAreNumberedInTheOrderTheySpeak() {
        let phrase = LocalRecognizedPhrase(start: 0, end: 4, tokens: [
            .init(text: "Merhaba.", start: 0, end: 1), .init(text: " Selam.", start: 2, end: 3), .init(text: " Başlayalım.", start: 3.2, end: 4)
        ])
        let turns = [SpeakerTurn(speaker: 7, start: 0, end: 1.2), SpeakerTurn(speaker: 2, start: 1.9, end: 4)]
        let segments = SpeakerAttribution.segments(from: [phrase], turns: turns, speaker: .systemAudio)
        XCTAssertEqual(segments.first?.speakerID, "local_system_1")
        XCTAssertEqual(segments.first?.speakerName, "Speaker 1")
        XCTAssertEqual(Set(segments.dropFirst().map(\.speakerID)), ["local_system_2"])
        let one = SpeakerAttribution.segments(from: [phrase], turns: [turns[0]], speaker: .systemAudio)
        XCTAssertEqual(Set(one.map(\.speakerID)), ["local_system"])
    }

    func testProcessingShareOnlyGrows() {
        for uploads in [true, false] {
            var last = -1
            for station in ProcessingShare.steps(uploads: uploads) {
                for part in [0.0, 0.5, 1] {
                    let percent = ProcessingShare.percent(station, stepProgress: part, uploads: uploads)
                    XCTAssertGreaterThanOrEqual(percent, last)
                    last = percent
                }
            }
            XCTAssertEqual(last, 99)
        }
    }

    // MARK: Live lines

    func testLiveLineSettlesInPlaceAndEndsWithTheRecording() async throws {
        let feed = LiveTranscriptFeed(), recognizers = Recognizers()
        var clock: TimeInterval = 100
        let live = LiveTranscription(feed: feed, makeRecognizer: recognizers.make, now: { clock }, restartDelay: .milliseconds(5))
        await live.begin(localeIdentifier: "tr-TR", vocabulary: ["Crenel"], elapsed: 30)
        let lanes = recognizers.started
        XCTAssertEqual(lanes.count, AudioSourceKind.allCases.count)
        clock = 105
        lanes[0].onSegment?("Mer", false)
        try await wait { feed.lines.count == 1 }
        clock = 108
        lanes[0].onSegment?("Merhaba", true)
        try await wait { feed.lines.first?.isFinal == true }
        XCTAssertEqual(feed.lines.map(\.text), ["Merhaba"])
        XCTAssertEqual(feed.lines.first?.offset, 35)
        live.end()
        XCTAssertFalse(feed.isOn)
        XCTAssertTrue(feed.lines.isEmpty)
        lanes[0].onSegment?("Geç", true)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(feed.lines.isEmpty)
    }

    func testRecognizerThatKeepsFailingIsGivenUp() async throws {
        let feed = LiveTranscriptFeed(), recognizers = Recognizers()
        recognizers.failsToStart = true
        let live = LiveTranscription(feed: feed, makeRecognizer: recognizers.make, restartDelay: .milliseconds(1))
        await live.begin(localeIdentifier: "tr-TR", vocabulary: [], elapsed: 0)
        try await wait { feed.note != nil }
        let count = recognizers.all.count
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(recognizers.all.count, count)
        XCTAssertLessThanOrEqual(count, 1 + (LiveTranscription.maximumRestarts + 1) * AudioSourceKind.allCases.count)
    }

    func testUnsupportedLanguageSaysSo() async {
        let feed = LiveTranscriptFeed(), recognizers = Recognizers()
        recognizers.status = .unsupported
        let live = LiveTranscription(feed: feed, makeRecognizer: recognizers.make)
        await live.begin(localeIdentifier: "xx", vocabulary: [], elapsed: 0)
        XCTAssertNotNil(feed.note)
        XCTAssertTrue(recognizers.started.isEmpty)
    }

    /// No language on this Mac: the recording has no live lines, and nothing is fetched.
    func testLiveLinesNeverDownloadALanguage() async {
        let feed = LiveTranscriptFeed(), recognizers = Recognizers()
        recognizers.status = .notInstalled
        let live = LiveTranscription(feed: feed, makeRecognizer: recognizers.make)
        await live.begin(localeIdentifier: "tr-TR", vocabulary: [], elapsed: 0)
        XCTAssertFalse(feed.isOn)
        XCTAssertNil(feed.note)
        XCTAssertTrue(recognizers.started.isEmpty)
        XCTAssertFalse(recognizers.all.contains(where: \.wasAskedToDownload))
    }

    // MARK: Optional downloads

    func testLocalModelsAreOnlyDownloadedOnRequest() async {
        var installs = 0, isHere = false, ready: [LocalModel] = []
        let store = LocalModelStore(sources: [.meetingLanguage: .init(
            status: { isHere ? .ready : .missing },
            install: { progress in installs += 1; progress(0.5); isHere = true }
        )])
        store.onReady = { ready.append($0) }
        await store.refresh()
        await store.refresh()
        XCTAssertEqual(store.statuses[.meetingLanguage], .missing)
        XCTAssertEqual(installs, 0)
        store.download(.meetingLanguage)
        XCTAssertEqual(store.statuses[.meetingLanguage], .downloading(0))
        store.download(.meetingLanguage)
        await store.settle(.meetingLanguage)
        XCTAssertEqual(store.statuses[.meetingLanguage], .ready)
        XCTAssertEqual(installs, 1)
        XCTAssertEqual(ready, [.meetingLanguage])
    }

    func testAFailedDownloadCanBeTriedAgain() async {
        var fails = true
        let store = LocalModelStore(sources: [.speakers: .init(
            status: { fails ? .missing : .ready }, install: { _ in if fails { throw URLError(.notConnectedToInternet) } }
        )])
        await store.refresh()
        store.download(.speakers)
        await store.settle(.speakers)
        await store.refresh()
        XCTAssertEqual(store.statuses[.speakers], .failed)
        fails = false
        store.download(.speakers)
        await store.settle(.speakers)
        XCTAssertEqual(store.statuses[.speakers], .ready)
    }

    func testVoicesAreLeftTogetherWithoutTheSpeakerModel() async throws {
        let models = root.appending(path: "Models", directoryHint: .isDirectory)
        let separator = SpeakerKitSeparator(base: models)
        let turns = try await separator.turns(in: root.appending(path: "missing.m4a"))
        XCTAssertTrue(turns.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.path))
    }

    /// Opt-in: the real 33 MB download, then a run from the files alone.
    func testSpeakerModelInstallsAndRuns() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/Crenel.run-audio-integration-tests"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let audio = root.appending(path: "speech.aiff")
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", audio.path, "The design review moves to Thursday. Please send the budget before lunch."]
        try say.run()
        say.waitUntilExit()
        let separator = SpeakerKitSeparator(base: root.appending(path: "Models", directoryHint: .isDirectory))
        try await separator.install { _ in }
        let isInstalled = await separator.isInstalled
        XCTAssertTrue(isInstalled)
        let turns = try await separator.turns(in: audio)
        XCTAssertFalse(turns.isEmpty)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }
}

@MainActor
private final class Grants {
    var values: [SetupCapability: SetupGrant] = [:]
    var opened: [URL] = []
    var onRequest: (SetupCapability) -> Void = { _ in }
    var system: SetupSystem {
        SetupSystem(grant: { self.values[$0] ?? .notAsked }, request: { self.onRequest($0) }, open: { self.opened.append($0) })
    }
}

private final class FakeInstaller: SpeechModelInstalling, @unchecked Sendable {
    private let lock = NSLock()
    private var finishes = false
    func finish() { lock.withLock { finishes = true } }

    func download(to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        progress(0.4)
        while !lock.withLock({ finishes }) { try await Task.sleep(for: .milliseconds(5)) }
        let folder = base.appending(path: "models/argmaxinc/whisperkit-coreml/model", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func prepare(folder: URL, base: URL) async throws {}
}

@MainActor
private final class Recognizers {
    var all: [FakeRecognizer] = []
    var failsToStart = false
    var status = DictationSpeechAssetStatus.installed
    var started: [FakeRecognizer] { all.filter(\.isStarted) }

    func make() -> any LiveSpeechRecognizing {
        let recognizer = FakeRecognizer(status: status, fails: failsToStart)
        all.append(recognizer)
        return recognizer
    }
}

private final class FakeRecognizer: LiveSpeechRecognizing, @unchecked Sendable {
    var onSegment: (@Sendable (String, Bool) -> Void)?
    private(set) var isStarted = false
    private let status: DictationSpeechAssetStatus
    private let fails: Bool

    init(status: DictationSpeechAssetStatus, fails: Bool) {
        self.status = status
        self.fails = fails
    }

    func start(localeIdentifier: String, vocabulary: [String]) async throws -> AsyncStream<String> {
        if fails { throw CancellationError() }
        isStarted = true
        return AsyncStream { _ in }
    }
    func feed(_ buffer: AVAudioPCMBuffer) throws {}
    func finish() async throws -> String { "" }
    func cancel() async {}
    func assetStatus(localeIdentifier: String) async -> DictationSpeechAssetStatus { status }
    private(set) var wasAskedToDownload = false
    func prepareAssets(localeIdentifier: String, progress: (@Sendable (Double) -> Void)?) async throws { wasAskedToDownload = true }
}
