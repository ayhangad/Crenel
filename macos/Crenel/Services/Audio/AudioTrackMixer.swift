@preconcurrency import AVFoundation
import Foundation

protocol AudioTrackMixing: Sendable {
    func mix(tracks: [CapturedAudioTrack], outputURL: URL) async throws -> URL
}

enum AudioMixError: LocalizedError, Equatable {
    case missingSource(AudioSourceKind)
    case unreadableSource(AudioSourceKind)
    case renderFailed
    case invalidOutput

    var errorDescription: String? {
        switch self {
        case .missingSource(let source):
            "\(source.displayName) recording not found."
        case .unreadableSource(let source):
            "Couldn’t read the \(source.displayName) recording."
        case .renderFailed:
            "Couldn’t merge the audio sources."
        case .invalidOutput:
            "The generated M4A file has no valid audio."
        }
    }
}

struct AudioClockDriftPolicy: Equatable, Sendable {
    let minimumDuration: TimeInterval
    let minimumCorrectionFraction: Double
    let maximumCorrectionFraction: Double

    init(
        minimumDuration: TimeInterval = 60,
        minimumCorrectionFraction: Double = 0.000_05,
        maximumCorrectionFraction: Double = 0.02
    ) {
        self.minimumDuration = minimumDuration
        self.minimumCorrectionFraction = minimumCorrectionFraction
        self.maximumCorrectionFraction = maximumCorrectionFraction
    }

    func playbackRate(
        fileDuration: TimeInterval,
        capturedTimelineDuration: TimeInterval?
    ) -> Double {
        guard let capturedTimelineDuration,
              fileDuration >= minimumDuration,
              capturedTimelineDuration >= minimumDuration,
              fileDuration.isFinite,
              capturedTimelineDuration.isFinite,
              fileDuration > 0,
              capturedTimelineDuration > 0 else { return 1 }

        let rate = fileDuration / capturedTimelineDuration
        let correction = abs(rate - 1)
        guard correction >= minimumCorrectionFraction,
              correction <= maximumCorrectionFraction else { return 1 }
        return rate
    }
}

enum AudioSampleLimiter {
    static let ceiling: Float = 0.98

    static func limited(_ sample: Float) -> Float {
        guard sample.isFinite else { return 0 }
        let magnitude = abs(sample)
        guard magnitude > ceiling else { return sample }
        let headroom = 1 - ceiling
        let curve = Float(1 - Foundation.exp(-Double((magnitude - ceiling) / headroom)))
        let limitedMagnitude = min(ceiling + headroom * curve, 0.999)
        return sample < 0 ? -limitedMagnitude : limitedMagnitude
    }

    static func process(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        for channelIndex in 0..<Int(buffer.format.channelCount) {
            let samples = channels[channelIndex]
            for frameIndex in 0..<Int(buffer.frameLength) {
                samples[frameIndex] = limited(samples[frameIndex])
            }
        }
    }
}

actor AudioTrackMixer: AudioTrackMixing {
    private let outputSampleRate = 48_000.0
    private let maximumFrameCount: AVAudioFrameCount = 4_096
    private let driftPolicy: AudioClockDriftPolicy

    init(driftPolicy: AudioClockDriftPolicy = AudioClockDriftPolicy()) {
        self.driftPolicy = driftPolicy
    }

    func mix(tracks: [CapturedAudioTrack], outputURL: URL) async throws -> URL {
        let sources = try loadSources(from: tracks)
        try Task.checkCancellation()
        try? FileManager.default.removeItem(at: outputURL)

        do {
            try render(sources: sources, outputURL: outputURL)
            try await validateOutput(at: outputURL)
            return outputURL
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    /// Concatenate on decoded sample boundaries, independently of the wall clock
    /// between meetings. These offsets also drive screenshot and interruption links.
    func concatenate(_ urls: [URL], output: URL) async throws -> (offsets: [TimeInterval], duration: TimeInterval) {
        guard urls.count >= 2, !urls.contains(output) else { throw AudioMixError.invalidOutput }
        var duration: TimeInterval = 0
        let sources = try urls.map { url -> SourceAudio in
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0, file.processingFormat.sampleRate > 0 else { throw AudioMixError.invalidOutput }
            let capture = CapturedAudioTrack(source: .systemAudio, fileURL: url, firstSampleTime: nil)
            let source = SourceAudio(capture: capture, file: file, offset: duration)
            duration += Double(file.length) / file.processingFormat.sampleRate
            return source
        }
        try render(sources: sources, outputURL: output, unityGain: true)
        try await validateOutput(at: output)
        return (sources.map(\.offset), duration)
    }

    // Reconnected taps may have different sample rates. Rebuild one system track
    // on the original host clock, leaving silence during the missing interval.
    func joinSystemSegments(_ segments: [CapturedAudioTrack], outputURL: URL) async throws -> CapturedAudioTrack {
        guard let first = segments.first, let origin = first.firstSampleTime,
              segments.allSatisfy({ $0.source == .systemAudio }) else { throw AudioMixError.invalidOutput }
        if segments.count == 1, first.fileURL == outputURL { return first }
        let sources = try segments.map { segment -> SourceAudio in
            guard let start = segment.firstSampleTime, start >= origin else { throw AudioMixError.invalidOutput }
            let file = try AVAudioFile(forReading: segment.fileURL)
            guard file.length > 0 else { throw AudioMixError.unreadableSource(.systemAudio) }
            return SourceAudio(capture: segment, file: file, offset: start - origin)
        }
        let temporary = outputURL.deletingLastPathComponent().appending(path: "joined-\(UUID()).m4a")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try render(sources: sources, outputURL: temporary, unityGain: true)
        try await validateOutput(at: temporary)
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: outputURL.path) {
            _ = try FileManager.default.replaceItemAt(outputURL, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: outputURL)
        }
        return CapturedAudioTrack(source: .systemAudio, fileURL: outputURL, firstSampleTime: origin,
                                  lastSampleTime: segments.last?.lastSampleTime)
    }

    private func loadSources(from captures: [CapturedAudioTrack]) throws -> [SourceAudio] {
        var result: [SourceAudio] = []
        let earliestSampleTime = captures.compactMap(\.firstSampleTime).min() ?? 0

        var rawFiles: [(capture: CapturedAudioTrack, file: AVAudioFile, duration: TimeInterval)] = []
        for source in AudioSourceKind.allCases {
            guard let capture = captures.first(where: { $0.source == source }) else {
                throw AudioMixError.missingSource(source)
            }

            let file: AVAudioFile
            do {
                file = try AVAudioFile(forReading: capture.fileURL)
            } catch {
                throw AudioMixError.unreadableSource(source)
            }
            guard file.length > 0, file.processingFormat.sampleRate > 0 else {
                throw AudioMixError.unreadableSource(source)
            }
            let duration = Double(file.length) / file.processingFormat.sampleRate
            rawFiles.append((capture, file, duration))
        }

        let maxTrackDuration = rawFiles.map(\.duration).max() ?? 0
        // If one device reports 0-based timestamps while the other reports host uptime,
        // the difference would span hours or days; clamp bogus cross-epoch offsets to 0.
        let maxPlausibleOffset = max(60.0, maxTrackDuration + 60.0)
        for item in rawFiles {
            let rawOffset = max(0, (item.capture.firstSampleTime ?? earliestSampleTime) - earliestSampleTime)
            let safeOffset = rawOffset <= maxPlausibleOffset ? rawOffset : 0
            result.append(SourceAudio(
                capture: item.capture,
                file: item.file,
                offset: safeOffset
            ))
        }
        return result
    }

    private func render(sources: [SourceAudio], outputURL: URL, unityGain: Bool = false) throws {
        let engine = AVAudioEngine()
        let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: outputSampleRate,
            channels: 2,
            interleaved: false
        )!
        var players: [AVAudioPlayerNode] = []
        var totalDuration: TimeInterval = 0

        for source in sources {
            let player = AVAudioPlayerNode()
            player.volume = unityGain ? 1 : volume(for: source.capture.source)
            engine.attach(player)
            let fileDuration = Double(source.file.length) / source.file.processingFormat.sampleRate
            let playbackRate = driftPolicy.playbackRate(
                fileDuration: fileDuration,
                capturedTimelineDuration: source.capturedTimelineDuration
            )
            if playbackRate == 1 {
                engine.connect(player, to: engine.mainMixerNode, format: source.file.processingFormat)
            } else {
                let timePitch = AVAudioUnitTimePitch()
                timePitch.rate = Float(playbackRate)
                engine.attach(timePitch)
                engine.connect(player, to: timePitch, format: source.file.processingFormat)
                engine.connect(
                    timePitch,
                    to: engine.mainMixerNode,
                    format: source.file.processingFormat
                )
            }
            let startTime = AVAudioTime(
                sampleTime: AVAudioFramePosition(source.offset * source.file.processingFormat.sampleRate),
                atRate: source.file.processingFormat.sampleRate
            )
            player.scheduleFile(source.file, at: startTime)
            players.append(player)

            let sourceDuration = fileDuration / playbackRate
            totalDuration = max(totalDuration, source.offset + sourceDuration)
        }

        do {
            try engine.enableManualRenderingMode(
                .offline,
                format: outputFormat,
                maximumFrameCount: maximumFrameCount
            )
            defer {
                players.forEach { $0.stop() }
                engine.stop()
                engine.disableManualRenderingMode()
            }
            engine.prepare()
            try engine.start()
            players.forEach { $0.play() }

            let totalFrames = AVAudioFramePosition(ceil(totalDuration * outputSampleRate))
            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: outputSampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 160_000
            ]
            let outputFile = try AVAudioFile(forWriting: outputURL, settings: outputSettings)
            let buffer = AVAudioPCMBuffer(
                pcmFormat: engine.manualRenderingFormat,
                frameCapacity: engine.manualRenderingMaximumFrameCount
            )!
            var stalledRenderCount = 0

            while engine.manualRenderingSampleTime < totalFrames {
                try Task.checkCancellation()
                let remaining = totalFrames - engine.manualRenderingSampleTime
                let frames = AVAudioFrameCount(min(remaining, AVAudioFramePosition(buffer.frameCapacity)))

                switch try engine.renderOffline(frames, to: buffer) {
                case .success:
                    AudioSampleLimiter.process(buffer)
                    try outputFile.write(from: buffer)
                    stalledRenderCount = 0
                case .cannotDoInCurrentContext, .insufficientDataFromInputNode:
                    stalledRenderCount += 1
                    if stalledRenderCount > 100 {
                        throw AudioMixError.renderFailed
                    }
                case .error:
                    throw AudioMixError.renderFailed
                @unknown default:
                    throw AudioMixError.renderFailed
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AudioMixError {
            throw error
        } catch {
            throw AudioMixError.renderFailed
        }
    }

    private func validateOutput(at url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        guard !tracks.isEmpty, duration.isNumeric, duration.seconds > 0 else {
            throw AudioMixError.invalidOutput
        }
    }

    private func volume(for source: AudioSourceKind) -> Float {
        switch source {
        case .microphone: 0.85
        case .systemAudio: 0.65
        }
    }
}

private struct SourceAudio {
    let capture: CapturedAudioTrack
    let file: AVAudioFile
    let offset: TimeInterval

    var capturedTimelineDuration: TimeInterval? {
        guard let firstSampleTime = capture.firstSampleTime,
              let lastSampleTime = capture.lastSampleTime,
              lastSampleTime > firstSampleTime else { return nil }
        return lastSampleTime - firstSampleTime
    }
}
