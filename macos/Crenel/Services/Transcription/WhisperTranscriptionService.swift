import Foundation
import WhisperKit

/// Meeting transcription with Whisper large-v3-turbo on this Mac. The microphone and the
/// call are read as separate tracks when they are still there, and voices in the call are
/// told apart when a separator is given.
actor WhisperTranscriptionService: TranscriptionServicing {
    nonisolated let capabilities = TranscriptionServiceCapabilities(
        supportedFileExtensions: ["m4a", "wav", "caf", "aiff", "aif", "aac", "mp3"],
        maximumFileSizeBytes: Int64.max,
        supportsDiarization: true,
        supportsAutomaticLanguageDetection: true
    )

    private let base: URL
    private let separator: (any SpeakerSeparating)?

    init(base: URL, separator: (any SpeakerSeparating)? = nil) {
        self.base = base
        self.separator = separator
    }

    static func live(separator: (any SpeakerSeparating)?) -> WhisperTranscriptionService {
        let root = (try? AppStorageLayout.applicationSupport().root) ?? FileManager.default.temporaryDirectory
        return WhisperTranscriptionService(base: SpeechModelStore.modelsFolder(in: root), separator: separator)
    }

    func transcribe(_ request: TranscriptionRequest, uploadProgress: @escaping TranscriptionUploadProgress) async throws -> TranscriptionResult {
        try TranscriptionFileValidator().validate(request: request, capabilities: capabilities)
        // The queue waits for the model; this only covers files removed by hand meanwhile.
        guard let folder = SpeechModelStore.installedFolder(in: base) else { throw TranscriptionServiceError.providerUnavailable }
        let kit = try await WhisperKit(WhisperKitConfig(
            downloadBase: base, modelFolder: folder.path, verbose: false, logLevel: .error, load: true, download: false
        ))
        do {
            let result = try await transcribe(request, with: kit, progress: uploadProgress)
            await kit.unloadModels()
            return result
        } catch {
            await kit.unloadModels()
            throw error
        }
    }

    private func transcribe(_ request: TranscriptionRequest, with kit: WhisperKit,
                            progress: @escaping TranscriptionUploadProgress) async throws -> TranscriptionResult {
        let sources = LocalMeetingTranscriptionService.trackSources(for: request.audioFileURL)
        let offsets = LocalMeetingTranscriptionService.trackTimeOffsets(for: request.audioFileURL, sources: sources)
        var language = request.languageCode.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 }
        var tracks: [[TranscriptSegment]] = []
        progress(0)
        for (index, source) in sources.enumerated() {
            try Task.checkCancellation()
            let count = Double(sources.count)
            let ticker = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    progress(min(0.99, (Double(index) + kit.progress.fractionCompleted) / count))
                }
            }
            defer { ticker.cancel() }
            let options = DecodingOptions(
                task: .transcribe, language: language, usePrefillPrompt: true, detectLanguage: language == nil,
                skipSpecialTokens: true, wordTimestamps: true, chunkingStrategy: .vad
            )
            let results = try await kit.transcribe(
                audioPath: source.url.path,
                audioInputOptions: AudioInputOptions(audioLoadingMode: .incremental),
                decodeOptions: options
            )
            try Task.checkCancellation()
            let phrases = Self.phrases(from: results.flatMap(\.segments))
            if language == nil, !phrases.isEmpty { language = results.first?.language }
            var turns: [SpeakerTurn] = []
            if request.requestsDiarization, source.speaker != .microphone, !phrases.isEmpty, let separator {
                // Names are a help, not a condition: without them the words still count.
                turns = (try? await separator.turns(in: source.url)) ?? []
                try Task.checkCancellation()
            }
            let offset = offsets[source.url.standardizedFileURL] ?? 0
            tracks.append(LocalTranscriptAssembler.shifted(
                SpeakerAttribution.segments(from: phrases, turns: turns, speaker: source.speaker), by: offset
            ))
        }
        progress(1)
        return TranscriptionResult(
            transcript: LocalTranscriptAssembler.transcript(from: LocalTranscriptAssembler.merge(tracks), languageCode: language)
        )
    }

    /// Whisper invents text over silence; such segments carry a high no-speech score and a
    /// low confidence together.
    static func phrases(from segments: [TranscriptionSegment]) -> [LocalRecognizedPhrase] {
        segments.compactMap { segment in
            guard !(segment.noSpeechProb > 0.6 && segment.avgLogprob < -1) else { return nil }
            let words = segment.words ?? []
            let tokens = words.isEmpty
                ? [LocalTimedToken(text: segment.text, start: TimeInterval(segment.start), end: TimeInterval(segment.end))]
                : words.map { LocalTimedToken(text: $0.word, start: TimeInterval($0.start), end: TimeInterval($0.end)) }
            guard tokens.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
            return LocalRecognizedPhrase(start: TimeInterval(segment.start), end: TimeInterval(segment.end), tokens: tokens)
        }
    }
}
