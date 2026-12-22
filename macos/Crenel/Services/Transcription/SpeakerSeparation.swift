import ArgmaxCore
import Foundation
import SpeakerKit
import WhisperKit

/// One stretch of speech by one voice.
struct SpeakerTurn: Equatable, Sendable {
    let speaker: Int
    let start: TimeInterval
    let end: TimeInterval
}

/// Tells voices apart in a recording, on this Mac.
protocol SpeakerSeparating: Sendable {
    func turns(in audio: URL) async throws -> [SpeakerTurn]
}

/// Pyannote through SpeakerKit. The model (33 MB) is optional: without it the transcript has
/// no separate voices. The audio stays here.
actor SpeakerKitSeparator: SpeakerSeparating {
    private let base: URL

    init(base: URL) { self.base = base }

    static func live() -> SpeakerKitSeparator {
        let root = (try? AppStorageLayout.applicationSupport().root) ?? FileManager.default.temporaryDirectory
        return SpeakerKitSeparator(base: SpeechModelStore.modelsFolder(in: root))
    }

    /// Written after the model has loaded once, so half a download is never used.
    private var marker: URL { base.appending(path: "speakers-ready") }
    private var folder: URL { base.appending(path: "models/argmaxinc/speakerkit-coreml", directoryHint: .isDirectory) }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: marker.path) && FileManager.default.fileExists(atPath: folder.path)
    }

    func install(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // `download: true` would fetch inside the initializer, without progress.
        let request = PyannoteConfig(downloadBase: base.path, download: true, verbose: false, logLevel: .error)
        let diarizer = SpeakerKitDiarizer.pyannote(config: request)
        try await (diarizer as ModelManager).downloadModels { progress($0.fractionCompleted) }
        let installed = try await SpeakerKit(config)
        try await installed.ensureModelsLoaded()
        await installed.unloadModels()
        try Data().write(to: marker)
    }

    /// The files on this Mac and nothing else.
    private var config: PyannoteConfig {
        PyannoteConfig(downloadBase: base.path, modelFolder: folder.path, download: false, verbose: false, logLevel: .error)
    }

    func turns(in audio: URL) async throws -> [SpeakerTurn] {
        guard isInstalled else { return [] }
        let kit = try await SpeakerKit(config)
        let samples = try AudioProcessor.loadAudioAsFloatArray(fromPath: audio.path)
        try Task.checkCancellation()
        let result: DiarizationResult
        do {
            result = try await kit.diarize(audioArray: samples)
        } catch {
            await kit.unloadModels()
            throw error
        }
        await kit.unloadModels()
        return result.segments.compactMap { segment in
            guard let speaker = segment.speaker.speakerId else { return nil }
            return SpeakerTurn(speaker: speaker, start: TimeInterval(segment.startTime), end: TimeInterval(segment.endTime))
        }
    }
}

enum SpeakerAttribution {
    /// Splits recognized words into runs by voice. Voices are numbered in the order they are
    /// first heard. One voice (or none found) keeps the track's own label.
    static func segments(from phrases: [LocalRecognizedPhrase], turns: [SpeakerTurn],
                         speaker track: LocalTranscriptSpeaker) -> [TranscriptSegment] {
        guard Set(turns.map(\.speaker)).count > 1 else {
            return LocalTranscriptAssembler.sentenceSegments(from: phrases, speaker: track)
        }
        let ordered = turns.sorted { $0.start < $1.start }
        var numbers: [Int: Int] = [:]
        var runs: [(voice: Int, phrase: LocalRecognizedPhrase)] = []
        for phrase in phrases {
            for token in phrase.tokens {
                let middle = token.start.map { ($0 + (token.end ?? $0)) / 2 }
                // Words without a time (spaces, punctuation) stay with the word before them.
                let voice = middle.map { closestVoice(to: $0, in: ordered) } ?? runs.last?.voice ?? ordered[0].speaker
                if runs.last?.voice == voice {
                    runs[runs.count - 1].phrase.tokens.append(token)
                    runs[runs.count - 1].phrase.end = max(runs[runs.count - 1].phrase.end, token.end ?? phrase.start)
                } else {
                    let start = token.start ?? phrase.start
                    runs.append((voice, LocalRecognizedPhrase(start: start, end: token.end ?? start, tokens: [token])))
                }
            }
        }
        return runs.flatMap { run -> [TranscriptSegment] in
            let number = numbers[run.voice] ?? numbers.count + 1
            numbers[run.voice] = number
            return LocalTranscriptAssembler.sentenceSegments(
                from: [run.phrase],
                speaker: LocalTranscriptSpeaker(id: "\(track.id)_\(number)", name: "Speaker \(number)")
            )
        }
    }

    private static func closestVoice(to time: TimeInterval, in turns: [SpeakerTurn]) -> Int {
        var best = turns[0].speaker, distance = TimeInterval.infinity
        for turn in turns {
            let gap = max(0, turn.start - time, time - turn.end)
            if gap < distance { best = turn.speaker; distance = gap }
            if gap == 0 { break }
        }
        return best
    }
}
