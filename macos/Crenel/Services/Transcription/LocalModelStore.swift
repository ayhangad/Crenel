import Foundation

/// The small downloads that let Crenel work without a service. Every one is optional and
/// starts only when the user asks for it; Whisper has its own store.
enum LocalModel: CaseIterable, Hashable, Sendable {
    /// Apple's language for meeting transcripts.
    case meetingLanguage
    /// Apple's language for the live lines.
    case liveLanguage
    /// Apple's language for dictation.
    case dictationLanguage
    /// Tells the voices on a call apart.
    case speakers
}

enum LocalModelStatus: Equatable, Sendable {
    /// Not looked at yet.
    case unknown
    /// Apple has no such language on this Mac.
    case unsupported
    case missing
    case downloading(Double)
    case ready
    case failed

    init(_ status: DictationSpeechAssetStatus) {
        self = switch status {
        case .unsupported: .unsupported
        case .installed: .ready
        // macOS may be fetching it for another app; Crenel's own downloads show progress.
        case .notInstalled, .downloading: .missing
        }
    }

    var needsDownload: Bool { self == .missing || self == .failed }
}

@MainActor
final class LocalModelStore {
    struct Source {
        var status: @MainActor () async -> LocalModelStatus
        var install: @MainActor (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Void
    }

    private(set) var statuses: [LocalModel: LocalModelStatus] = [:] {
        didSet { if statuses != oldValue { onChange(statuses) } }
    }
    var onChange: ([LocalModel: LocalModelStatus]) -> Void = { _ in }
    /// Called when a download the user started has finished.
    var onReady: (LocalModel) -> Void = { _ in }

    private let sources: [LocalModel: Source]
    private var tasks: [LocalModel: Task<Void, Never>] = [:]

    init(sources: [LocalModel: Source]) { self.sources = sources }

    /// Looks at what is on this Mac. Never downloads.
    func refresh() async {
        for model in LocalModel.allCases { await refresh(model) }
    }

    @discardableResult
    func refresh(_ model: LocalModel) async -> LocalModelStatus {
        guard let source = sources[model] else { return .unknown }
        if tasks[model] == nil {
            let status = await source.status()
            // A download may have started meanwhile, or failed: its word stays until it is there.
            if tasks[model] == nil, !(statuses[model] == .failed && status == .missing) { statuses[model] = status }
        }
        return statuses[model] ?? .unknown
    }

    /// Only ever called from a button.
    func download(_ model: LocalModel) {
        guard let source = sources[model], tasks[model] == nil, statuses[model] != .ready else { return }
        statuses[model] = .downloading(0)
        tasks[model] = Task { [weak self] in
            var failed = false
            do {
                try await source.install { fraction in
                    Task { @MainActor in self?.progressed(model, to: fraction) }
                }
            } catch {
                failed = true
                AppLogger.persistenceFailed(operation: "download-local-model", error: error)
            }
            guard let self else { return }
            self.tasks[model] = nil
            self.statuses[model] = failed ? .failed : await source.status()
            if self.statuses[model] == .ready { self.onReady(model) }
            // Two features may share one language.
            await self.refresh()
        }
    }

    /// Waits for a running download; for tests.
    func settle(_ model: LocalModel) async { await tasks[model]?.value }

    private func progressed(_ model: LocalModel, to fraction: Double) {
        guard case .downloading(let shown) = statuses[model] else { return }
        let value = min(1, max(shown, fraction))
        if value - shown >= 0.01 { statuses[model] = .downloading(value) }
    }
}
