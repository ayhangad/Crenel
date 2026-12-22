import Combine
import Foundation
import WhisperKit

/// Where the local Whisper model stands.
enum SpeechModelStatus: Equatable, Sendable {
    case notInstalled
    /// 0…1.
    case downloading(Double)
    case paused(Double)
    /// Downloaded; macOS is compiling it for this Mac.
    case preparing
    case ready
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .downloading, .preparing: true
        default: false
        }
    }

    var fraction: Double {
        switch self {
        case .downloading(let value), .paused(let value): value
        case .preparing, .ready: 1
        case .notInstalled, .failed: 0
        }
    }
}

/// Fetches and prepares the model files; replaced in tests.
protocol SpeechModelInstalling: Sendable {
    func download(to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    /// Loads the model once so its first meeting doesn't wait for compilation or the tokenizer.
    func prepare(folder: URL, base: URL) async throws
}

struct WhisperModelInstaller: SpeechModelInstalling {
    static let variant = "openai_whisper-large-v3-v20240930_turbo"

    func download(to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await WhisperKit.download(variant: Self.variant, downloadBase: base) { progress($0.fractionCompleted) }
    }

    func prepare(folder: URL, base: URL) async throws {
        let kit = try await WhisperKit(WhisperKitConfig(
            downloadBase: base, modelFolder: folder.path, verbose: false, logLevel: .error,
            prewarm: true, load: true, download: false
        ))
        await kit.unloadModels()
    }
}

/// The one local Whisper model: downloads in the background, can be paused and picked up
/// again, and says when it is ready. Audio never leaves the Mac; only model files arrive.
@MainActor
final class SpeechModelStore: ObservableObject {
    nonisolated static let sizeDescription = "1.6 GB"
    nonisolated static let requiredDiskSpace: Int64 = 4_000_000_000

    @Published private(set) var status: SpeechModelStatus
    /// Called once a download has finished and the model can be used.
    var onReady: () -> Void = {}

    private let base: URL
    private let installer: any SpeechModelInstalling
    private let availableCapacity: (URL) -> Int64?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(base: URL, installer: any SpeechModelInstalling = WhisperModelInstaller(),
         availableCapacity: @escaping (URL) -> Int64? = {
             try? $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
         }) {
        self.base = base
        self.installer = installer
        self.availableCapacity = availableCapacity
        status = Self.installedFolder(in: base) == nil ? .notInstalled : .ready
    }

    static func live() -> SpeechModelStore {
        let root = (try? AppStorageLayout.applicationSupport().root) ?? FileManager.default.temporaryDirectory
        return SpeechModelStore(base: Self.modelsFolder(in: root))
    }

    nonisolated static func modelsFolder(in root: URL) -> URL {
        root.appending(path: "Models", directoryHint: .isDirectory)
    }

    private nonisolated static func marker(in base: URL) -> URL { base.appending(path: "whisper-ready") }

    /// Present from the start of a download until it finishes or is paused.
    private nonisolated static func running(in base: URL) -> URL { base.appending(path: "whisper-downloading") }

    /// Crenel quit in the middle of a download: it goes on by itself.
    func resumeIfInterrupted() {
        guard status == .notInstalled, FileManager.default.fileExists(atPath: Self.running(in: base).path) else { return }
        download()
    }

    /// The usable model's folder. The marker is written only after the model has loaded once,
    /// so a half-finished download is never picked up.
    nonisolated static func installedFolder(in base: URL) -> URL? {
        guard let path = try? String(contentsOf: marker(in: base), encoding: .utf8) else { return nil }
        let folder = base.appending(path: path, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    /// Starts, or goes on from where it was paused.
    func download() {
        guard !status.isBusy, status != .ready else { return }
        do {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        } catch {
            status = .failed(String(localized: "The model folder couldn’t be created."))
            return
        }
        if let capacity = availableCapacity(base), capacity < Self.requiredDiskSpace {
            status = .failed(String(localized: "Whisper needs 4 GB of free disk space while it installs."))
            return
        }
        try? Data().write(to: Self.running(in: base))
        let start = status.fraction
        status = .downloading(start)
        generation += 1
        let run = generation
        task = Task { [base, installer, weak self] in
            do {
                let folder = try await installer.download(to: base) { fraction in
                    Task { @MainActor in self?.progressed(to: fraction, run: run) }
                }
                try Task.checkCancellation()
                guard self?.advance(to: .preparing, run: run) == true else { return }
                try await installer.prepare(folder: folder, base: base)
                try Task.checkCancellation()
                try Self.relativePath(of: folder, in: base).write(to: Self.marker(in: base), atomically: true, encoding: .utf8)
                try? FileManager.default.removeItem(at: Self.running(in: base))
                if self?.advance(to: .ready, run: run) == true { self?.onReady() }
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.persistenceFailed(operation: "download-speech-model", error: error)
                _ = self?.advance(to: .failed(String(localized: "Check your connection. The download continues where it stopped.")), run: run)
            }
        }
    }

    func pause() {
        guard case .downloading(let fraction) = status else { return }
        cancel()
        status = .paused(fraction)
    }

    /// Deletes the model files Crenel downloaded.
    func remove() {
        cancel()
        try? FileManager.default.removeItem(at: Self.marker(in: base))
        try? FileManager.default.removeItem(at: base.appending(path: "models/argmaxinc/whisperkit-coreml", directoryHint: .isDirectory))
        status = .notInstalled
    }

    private func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        try? FileManager.default.removeItem(at: Self.running(in: base))
    }

    private func progressed(to fraction: Double, run: Int) {
        guard run == generation, case .downloading(let shown) = status else { return }
        // Hundreds of updates a second arrive; the views need one per percent.
        let value = min(1, max(shown, fraction))
        if value - shown >= 0.005 || value == 1 { status = .downloading(value) }
    }

    private func advance(to next: SpeechModelStatus, run: Int) -> Bool {
        guard run == generation else { return false }
        status = next
        return true
    }

    private nonisolated static func relativePath(of folder: URL, in base: URL) -> String {
        let root = base.standardizedFileURL.path, path = folder.standardizedFileURL.path
        return path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path
    }
}
