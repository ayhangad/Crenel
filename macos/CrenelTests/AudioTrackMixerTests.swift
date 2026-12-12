import AVFoundation
import Foundation
import XCTest
@testable import Crenel

@MainActor
final class AudioTrackMixerTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appending(path: "AudioTrackMixerTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testMixesSourcesWithTimestampOffsetIntoReadableM4A() async throws {
        let microphoneURL = temporaryDirectory.appending(path: "microphone.m4a")
        let systemURL = temporaryDirectory.appending(path: "system.m4a")
        try makeTone(at: microphoneURL, duration: 0.25, frequency: 440)
        try makeTone(at: systemURL, duration: 0.25, frequency: 660)
        let outputURL = temporaryDirectory.appending(path: "recording.m4a")
        let mixer = AudioTrackMixer()

        _ = try await mixer.mix(
            tracks: [
                CapturedAudioTrack(source: .microphone, fileURL: microphoneURL, firstSampleTime: 10),
                CapturedAudioTrack(source: .systemAudio, fileURL: systemURL, firstSampleTime: 10.1)
            ],
            outputURL: outputURL
        )

        let asset = AVURLAsset(url: outputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(audioTracks.count, 1)
        XCTAssertGreaterThan(duration, 0.30)
        XCTAssertLessThan(duration, 0.50)
    }

    func testMissingSourceDoesNotLeavePartialOutput() async {
        let microphoneURL = temporaryDirectory.appending(path: "microphone.m4a")
        let outputURL = temporaryDirectory.appending(path: "recording.m4a")
        XCTAssertNoThrow(try makeTone(at: microphoneURL, duration: 0.1, frequency: 440))

        do {
            _ = try await AudioTrackMixer().mix(
                tracks: [CapturedAudioTrack(
                    source: .microphone,
                    fileURL: microphoneURL,
                    firstSampleTime: 1
                )],
                outputURL: outputURL
            )
            XCTFail("Mix should fail")
        } catch let error as AudioMixError {
            XCTAssertEqual(error, .missingSource(.systemAudio))
            XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMicrophoneWriterNormalizesBluetoothRateAndFormatChanges() async throws {
        let outputURL = temporaryDirectory.appending(path: "microphone-normalized.m4a")
        let writer = SampleBufferAudioWriter(outputURL: outputURL, source: .microphone)

        for index in 0..<4 {
            let sampleRate = index < 2 ? 24_000.0 : 48_000.0
            let buffer = makeToneBuffer(
                sampleRate: sampleRate,
                duration: 0.1,
                frequency: 440
            )
            writer.append(
                buffer,
                presentationTime: CMTime(
                    seconds: 10 + (Double(index) * 0.1),
                    preferredTimescale: 48_000
                ),
                microphoneGateState: .open
            )
        }

        let firstSampleTime = try await writer.finish()
        let file = try AVAudioFile(forReading: outputURL)
        let asset = AVURLAsset(url: outputURL)
        let duration = try await asset.load(.duration).seconds

        XCTAssertEqual(try XCTUnwrap(firstSampleTime), 10, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(writer.lastSampleTime), 10.4, accuracy: 0.001)
        XCTAssertEqual(file.fileFormat.sampleRate, 48_000, accuracy: 0.1)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
        XCTAssertGreaterThan(duration, 0.35)
        XCTAssertLessThan(duration, 0.50)
        XCTAssertGreaterThan(file.length, 0)
    }

    func testClockDriftPolicyCorrectsOnlyBoundedLongRunningDrift() {
        let policy = AudioClockDriftPolicy()

        XCTAssertEqual(
            policy.playbackRate(
                fileDuration: 3_603.6,
                capturedTimelineDuration: 3_600
            ),
            1.001,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            policy.playbackRate(fileDuration: 30.1, capturedTimelineDuration: 30),
            1
        )
        XCTAssertEqual(
            policy.playbackRate(fileDuration: 3_700, capturedTimelineDuration: 3_600),
            1
        )
    }

    func testSoftLimiterPreservesNormalSamplesAndBoundsHotMixes() {
        XCTAssertEqual(AudioSampleLimiter.limited(0.5), 0.5)
        XCTAssertEqual(AudioSampleLimiter.limited(-0.5), -0.5)
        XCTAssertLessThanOrEqual(AudioSampleLimiter.limited(1.5), 0.999)
        XCTAssertGreaterThanOrEqual(AudioSampleLimiter.limited(-1.5), -0.999)
        XCTAssertEqual(AudioSampleLimiter.limited(.infinity), 0)
    }

    func testMixerAppliesTimestampBasedDriftCorrectionToRenderedDuration() async throws {
        let microphoneURL = temporaryDirectory.appending(path: "drift-microphone.m4a")
        let systemURL = temporaryDirectory.appending(path: "drift-system.m4a")
        try makeTone(at: microphoneURL, duration: 0.5, frequency: 440)
        try makeTone(at: systemURL, duration: 0.5, frequency: 660)
        let outputURL = temporaryDirectory.appending(path: "drift-recording.m4a")
        let mixer = AudioTrackMixer(driftPolicy: AudioClockDriftPolicy(minimumDuration: 0))

        _ = try await mixer.mix(
            tracks: [
                CapturedAudioTrack(
                    source: .microphone,
                    fileURL: microphoneURL,
                    firstSampleTime: 10,
                    lastSampleTime: 10.51
                ),
                CapturedAudioTrack(
                    source: .systemAudio,
                    fileURL: systemURL,
                    firstSampleTime: 10,
                    lastSampleTime: 10.51
                )
            ],
            outputURL: outputURL
        )

        let duration = try await AVURLAsset(url: outputURL).load(.duration).seconds
        XCTAssertGreaterThan(duration, 0.505)
        XCTAssertLessThan(duration, 0.54)
    }

    func testCombineMakesNewChronologicalAudioAndShiftsHistoryWithoutChangingOriginals() async throws {
        let repository = FileMeetingRepository(rootURL: temporaryDirectory)
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        var originals: [StoredMeeting] = []
        var contents: [Data] = []
        for i in 0..<2 {
            let directory = temporaryDirectory.appending(path: "input-\(i)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "sample.m4a")
            try makeTone(at: url, duration: 0.5, frequency: i == 0 ? 440 : 880)
            let time = start.addingTimeInterval(Double(i) * 600)
            var session = RecordingSession(startedAt: time, endedAt: time.addingTimeInterval(1), audioFileURL: url)
            session.intervals = [.init(kind: i == 0 ? .pause : .microphone, start: 0.1, end: 0.2)]
            let original = try await repository.saveCapture(RecordingCaptureResult(session: session, tracks: []))
            originals.append(original)
            contents.append(try Data(contentsOf: url))
        }
        let combined = try await repository.combineRecordings(ids: originals.reversed().map(\.id),
                                                              title: "Full meeting", event: nil)
        XCTAssertEqual(combined.title, "Full meeting")
        XCTAssertEqual(combined.startedAt, start)
        XCTAssertEqual(combined.duration, 1, accuracy: 0.08)
        XCTAssertEqual(combined.intervals?.map(\.kind), [.pause, .microphone])
        XCTAssertEqual(combined.intervals?.last?.start ?? 0, 0.6, accuracy: 0.05)
        let file = try AVAudioFile(forReading: await repository.audioFileURL(for: combined))
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        for (i, original) in originals.enumerated() {
            file.framePosition = AVAudioFramePosition((Double(i) * 0.5 + 0.16) * format.sampleRate)
            try file.read(into: buffer)
            let samples = try XCTUnwrap(buffer.floatChannelData)[0]
            let crossings = (1..<Int(buffer.frameLength)).filter { samples[$0 - 1] < 0 && samples[$0] >= 0 }
            XCTAssertEqual(crossings.count, i == 0 ? 44 : 88, accuracy: 3)
            let saved = try Data(contentsOf: await repository.audioFileURL(for: original))
            XCTAssertEqual(saved, contents[i])
        }
        do {
            _ = try await repository.combineRecordings(ids: [combined.id, combined.id], title: "Bad", event: nil)
            XCTFail("Duplicate selections must be rejected")
        } catch RecordingEditError.invalidSelection {}
        let all = try await repository.loadAll()
        XCTAssertEqual(all.count, 3)
    }

    func testMicrophonePauseAndDeviceLossLeaveSilenceOnTheOriginalTimeline() async throws {
        let url = temporaryDirectory.appending(path: "mic-gap.m4a")
        let writer = SampleBufferAudioWriter(outputURL: url, source: .microphone)
        for (second, state) in [(0.0, MeetingMicrophoneState.open), (0.25, .closed), (1.0, .open)] {
            writer.append(makeToneBuffer(sampleRate: 48000, duration: 0.25, frequency: 440),
                          presentationTime: CMTime(seconds: second, preferredTimescale: 48000),
                          microphoneGateState: state)
        }
        _ = try await writer.finish()
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048))
        for offset in [0.1, 0.35, 0.75, 1.1] {
            file.framePosition = AVAudioFramePosition(offset * 48000)
            try file.read(into: buffer)
            let channel = try XCTUnwrap(buffer.floatChannelData)[0]
            let peak = (0..<Int(buffer.frameLength)).map { abs(channel[$0]) }.max() ?? 0
            if offset < 0.25 || offset >= 1 { XCTAssertGreaterThan(peak, 0.05) }
            else { XCTAssertLessThan(peak, 0.001) }
        }
    }

    func testReconnectedAudioRetainsBothTonesAndHostClockGap() async throws {
        let first = temporaryDirectory.appending(path: "system-audio.m4a")
        let second = temporaryDirectory.appending(path: "system-part-1.m4a")
        try makeTone(at: first, duration: 0.25, frequency: 440)
        try makeTone(at: second, duration: 0.25, frequency: 660, sampleRate: 24_000)
        let segments = [
            CapturedAudioTrack(source: .systemAudio, fileURL: first, firstSampleTime: 10, lastSampleTime: 10.25),
            CapturedAudioTrack(source: .systemAudio, fileURL: second, firstSampleTime: 11, lastSampleTime: 11.25)
        ]
        let joined = try await AudioTrackMixer().joinSystemSegments(segments, outputURL: first)
        XCTAssertEqual(joined.firstSampleTime, 10)
        XCTAssertEqual(joined.lastSampleTime, 11.25)
        let file = try AVAudioFile(forReading: joined.fileURL)
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048))
        func peak(at offset: Double) throws -> Float {
            file.framePosition = AVAudioFramePosition(offset * format.sampleRate)
            try file.read(into: buffer)
            let samples = try XCTUnwrap(buffer.floatChannelData)[0]
            return (0..<Int(buffer.frameLength)).map { abs(samples[$0]) }.max() ?? 0
        }
        XCTAssertGreaterThan(try peak(at: 0.1), 0.05)
        XCTAssertLessThan(try peak(at: 0.6), 0.001)
        XCTAssertGreaterThan(try peak(at: 1.1), 0.05)
    }

    private func makeTone(at url: URL, duration: TimeInterval, frequency: Double, sampleRate: Double = 48_000) throws {
        try autoreleasepool {
            let buffer = makeToneBuffer(
                sampleRate: sampleRate,
                duration: duration,
                frequency: frequency
            )

            let file = try AVAudioFile(
                forWriting: url,
                settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: sampleRate < 44_100 ? 48_000 : 96_000
                ]
            )
            try file.write(from: buffer)
        }
    }

    private func makeToneBuffer(
        sampleRate: Double,
        duration: TimeInterval,
        frequency: Double
    ) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]
        for frame in 0..<Int(frameCount) {
            samples[frame] = Float(sin(2 * .pi * frequency * Double(frame) / sampleRate) * 0.2)
        }
        return buffer
    }
}
