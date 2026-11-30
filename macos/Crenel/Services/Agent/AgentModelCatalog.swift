import Foundation

/// A model the user can pick for Claude Code or Codex.
struct AgentModelOption: Identifiable, Hashable, Sendable {
    /// What the tool's `--model` / `-m` gets.
    let id: String
    let title: String
    var detail: String?
}

/// The models offered for each tool, always the newest. Claude Code's aliases resolve to the
/// latest model of each family on Anthropic's side; Codex lists its own catalog
/// (`codex debug models`), which Codex keeps current.
enum AgentModelCatalog {
    static let claudeDefault = "sonnet"

    static let claude: [AgentModelOption] = [
        AgentModelOption(id: "sonnet", title: "Sonnet", detail: "Latest · fast and capable"),
        AgentModelOption(id: "opus", title: "Opus", detail: "Latest · most capable"),
        AgentModelOption(id: "fable", title: "Fable", detail: "Latest · frontier"),
        AgentModelOption(id: "haiku", title: "Haiku", detail: "Latest · quickest")
    ]

    static func options(for tool: CLIAgentTool, codex: [AgentModelOption]) -> [AgentModelOption] {
        tool == .claudeCode ? claude : codex
    }

    /// The saved choice when it is still offered, otherwise the default: Sonnet, or the
    /// newest Sol.
    static func resolvedModel(for tool: CLIAgentTool, saved: String?, codex: [AgentModelOption]) -> String {
        let options = options(for: tool, codex: codex)
        if let saved, !saved.isEmpty, options.isEmpty || options.contains(where: { $0.id == saved }) { return saved }
        switch tool {
        case .claudeCode: return claudeDefault
        case .codex: return defaultCodexModel(in: codex) ?? saved ?? ""
        }
    }

    /// The first Sol in Codex's order (its newest), else Codex's first model.
    static func defaultCodexModel(in options: [AgentModelOption]) -> String? {
        options.first { $0.id.lowercased().contains("sol") }?.id ?? options.first?.id
    }

    static func title(of model: String, tool: CLIAgentTool, codex: [AgentModelOption]) -> String {
        options(for: tool, codex: codex).first { $0.id == model }?.title ?? model
    }

    // MARK: Codex

    /// Models Codex lists to people, in Codex's own order (newest first).
    static func parseCodexCatalog(_ data: Data) -> [AgentModelOption] {
        struct Catalog: Decodable {
            struct Model: Decodable {
                let slug: String
                let display_name: String?
                let description: String?
                let visibility: String?
                let priority: Int?
            }
            let models: [Model]
        }
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return [] }
        return catalog.models
            .filter { ($0.visibility ?? "list") == "list" }
            .sorted { ($0.priority ?? .max) < ($1.priority ?? .max) }
            .map { AgentModelOption(id: $0.slug, title: $0.display_name ?? $0.slug, detail: $0.description) }
    }

    private static let cache = CodexCache()

    /// Asks Codex for its catalog once per launch; falls back to the file Codex caches it in.
    static func codexModels(
        runner: any CLIProcessRunning = FoundationCLIProcessRunner(),
        locate: @Sendable (CLIAgentTool) -> URL? = { CLIToolLocator.locate($0) },
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> [AgentModelOption] {
        if let cached = await cache.value, !cached.isEmpty { return cached }
        var models: [AgentModelOption] = []
        if let executable = locate(.codex) {
            let folder = FileManager.default.temporaryDirectory
            if let result = try? await runner.run(executable: executable, arguments: ["debug", "models"],
                                                  standardInput: "", workingDirectory: folder, timeout: 20),
               result.exitCode == 0 {
                models = parseCodexCatalog(Data(result.standardOutput.utf8))
            }
        }
        if models.isEmpty, let data = try? Data(contentsOf: home.appending(path: ".codex/models_cache.json")) {
            models = parseCodexCatalog(data)
        }
        if !models.isEmpty { await cache.store(models) }
        return models
    }

    private actor CodexCache {
        var value: [AgentModelOption]?
        func store(_ models: [AgentModelOption]) { value = models }
    }
}
