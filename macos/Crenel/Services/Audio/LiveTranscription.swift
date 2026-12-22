@preconcurrency import AVFoundation
import Foundation

/// A capture source that can hand out a copy of what it records. The copy is best effort:
/// a slow listener loses words on screen, never audio in the file.
protocol LiveAudioProviding: AnyObject {
    func setLiveAudio(_ handler: LiveAudioHandler?)
}

typealias LiveAudioHandler = @Sendable (AudioSourceKind, AVAudioPCMBuffer) -> Void

/// The recognizer one lane talks to. `LocalSpeechTranscriber` in the app, a fake in tests.
protocol LiveSpeechRecognizing: DictationTranscribing, DictationSpeechAssetManaging {
    /// Each result as it arrives: the words, and whether they are settled.
    var onSegment: (@Sendable (String, Bool) -> Void)? { get set }
}

/// Writes down the running recording on this Mac, one recognizer per source, and shows the
/// lines in a `LiveTranscriptFeed`. Nothing here can stop or change the recording: audio
/// arrives as copies, and every failure ends as a note next to the empty lines.
@MainActor
final class LiveTranscription {
    private struct Lane {
        let id = UUID()
        let recognizer: any LiveSpeechRecognizing
        /// The line still being spoken: it keeps its identity and its start until it settles.
        var open: (id: UUID, offset: TimeInterval)?
        var restarts = 0
    }

    private let feed: LiveTranscriptFeed
    private let makeRecognizer: () -> any LiveSpeechRecognizing
    private let now: () -> TimeInterval
    private let restartDelay: Duration
    private let inlet = Inlet()
    private var lanes: [AudioSourceKind: Lane] = [:]
    private var startedAt: TimeInterval = 0
    private var locale = ""
    private var vocabulary: [String] = []
    private var session: UUID?

    static let maximumRestarts = 5

    init(
        feed: LiveTranscriptFeed,
        makeRecognizer: @escaping () -> any LiveSpeechRecognizing = { LocalSpeechTranscriber(isLongForm: true) },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        restartDelay: Duration = .seconds(2)
    ) {
        self.feed = feed
        self.makeRecognizer = makeRecognizer
        self.now = now
        self.restartDelay = restartDelay
    }

    /// Give this to the recording's sources. Callable from any thread.
    var handler: LiveAudioHandler {
        { [inlet] kind, buffer in inlet.push(kind, buffer) }
    }

    /// `elapsed` is how long the recording has been running already.
    func begin(localeIdentifier: String, vocabulary: [String], elapsed: TimeInterval) async {
        end()
        let session = UUID()
        self.session = session
        startedAt = now() - elapsed
        locale = localeIdentifier
        self.vocabulary = vocabulary
        feed.begin()

        let probe = makeRecognizer()
        switch await probe.assetStatus(localeIdentifier: localeIdentifier) {
        case .unsupported:
            guard self.session == session else { return }
            feed.say(String(localized: "This Mac can’t write this language live. The full transcript comes after the recording."))
            return
        case .notInstalled, .downloading:
            // The language is an optional download in Settings. Without it there are no
            // live lines, and nothing in the notch asks for them.
            guard self.session == session else { return }
            end()
            return
        case .installed:
            break
        }
        guard self.session == session else { return }
        feed.say(nil)
        for kind in AudioSourceKind.allCases {
            await open(kind, session: session, restarts: 0)
        }
    }

    func end() {
        session = nil
        inlet.close()
        let recognizers = lanes.values.map(\.recognizer)
        lanes = [:]
        feed.end()
        guard !recognizers.isEmpty else { return }
        Task { for recognizer in recognizers { await recognizer.cancel() } }
    }

    private static var unavailable: String {
        String(localized: "Live lines aren’t available right now. The full transcript comes after the recording.")
    }

    private func open(_ kind: AudioSourceKind, session: UUID, restarts: Int) async {
        guard self.session == session else { return }
        var lane = Lane(recognizer: makeRecognizer())
        lane.restarts = restarts
        let id = lane.id
        lane.recognizer.onSegment = { [weak self] text, isFinal in
            Task { @MainActor in self?.heard(text, isFinal: isFinal, kind: kind, lane: id) }
        }
        lanes[kind] = lane
        do {
            _ = try await lane.recognizer.start(localeIdentifier: locale, vocabulary: vocabulary)
        } catch {
            if lanes[kind]?.id == id { lost(kind, lane: id) }
            return
        }
        guard self.session == session, lanes[kind]?.id == id else {
            await lane.recognizer.cancel()
            return
        }
        inlet.open(kind, into: lane.recognizer) { [weak self] in
            Task { @MainActor in self?.lost(kind, lane: id) }
        }
    }

    private func heard(_ text: String, isFinal: Bool, kind: AudioSourceKind, lane id: UUID) {
        guard var lane = lanes[kind], lane.id == id else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let line = lane.open ?? (UUID(), max(0, now() - startedAt))
        lane.open = isFinal ? nil : line
        lanes[kind] = lane
        feed.receive(LiveTranscriptLine(
            id: line.0, source: kind == .microphone ? .microphone : .systemAudio,
            offset: line.1, text: words, isFinal: isFinal
        ))
    }

    /// A recognizer that fell behind or failed is replaced, a few times at most.
    private func lost(_ kind: AudioSourceKind, lane id: UUID) {
        guard let session, let lane = lanes[kind], lane.id == id else { return }
        inlet.close(kind)
        lanes[kind] = nil
        Task { await lane.recognizer.cancel() }
        guard lane.restarts < Self.maximumRestarts else {
            if lanes.isEmpty { feed.say(Self.unavailable) }
            return
        }
        Task { [weak self, restartDelay] in
            try? await Task.sleep(for: restartDelay)
            await self?.open(kind, session: session, restarts: lane.restarts + 1)
        }
    }
}

/// Carries buffers from the capture queues to the recognizers on a queue of its own, so
/// converting audio never runs where audio is captured.
private final class Inlet: @unchecked Sendable {
    private struct Route {
        let recognizer: any DictationTranscribing
        let onFailure: @Sendable () -> Void
    }

    private let queue = DispatchQueue(label: "gad.Crenel.audio.live", qos: .utility)
    /// Touched on `queue` only.
    private var routes: [AudioSourceKind: Route] = [:]
    private let lock = NSLock()
    private var waiting = 0
    /// About five seconds of two sources. Past it the newest audio is skipped.
    private static let capacity = 512

    func open(_ kind: AudioSourceKind, into recognizer: any DictationTranscribing,
              onFailure: @escaping @Sendable () -> Void) {
        queue.async { self.routes[kind] = Route(recognizer: recognizer, onFailure: onFailure) }
    }

    func close(_ kind: AudioSourceKind) { queue.async { self.routes[kind] = nil } }
    func close() { queue.async { self.routes = [:] } }

    func push(_ kind: AudioSourceKind, _ buffer: AVAudioPCMBuffer) {
        let hasRoom = lock.withLock {
            guard waiting < Self.capacity else { return false }
            waiting += 1
            return true
        }
        guard hasRoom else { return }
        queue.async {
            self.lock.withLock { self.waiting -= 1 }
            guard let route = self.routes[kind] else { return }
            do { try route.recognizer.feed(buffer) } catch {
                self.routes[kind] = nil
                route.onFailure()
            }
        }
    }
}
