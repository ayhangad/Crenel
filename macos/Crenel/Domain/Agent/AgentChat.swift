import Foundation

/// One conversation about a meeting in the Agent window. Stored as
/// `Meetings/<meeting>/chats/<id>.json`, so it goes when the meeting is deleted.
struct AgentChat: Identifiable, Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion = Self.currentSchemaVersion
    let id: UUID
    let meetingID: UUID
    var title: String
    /// Claude Code or Codex. Fixed once the first answer arrives: a session can't move tools.
    var tool: CLIAgentTool
    /// What `--model` / `-m` gets: a Claude alias ("sonnet") or a Codex slug.
    var model: String
    /// Claude Code's session id or Codex's thread id; nil until the tool started one.
    var sessionID: String?
    var createdAt: Date
    var updatedAt: Date
    var messages: [AgentChatMessage]

    init(
        id: UUID = UUID(),
        meetingID: UUID,
        title: String = AgentChat.untitled,
        tool: CLIAgentTool,
        model: String,
        sessionID: String? = nil,
        createdAt: Date = Date(),
        messages: [AgentChatMessage] = []
    ) {
        self.id = id
        self.meetingID = meetingID
        self.title = title
        self.tool = tool
        self.model = model
        self.sessionID = sessionID
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.messages = messages
    }

    static let untitled = "New chat"

    /// The first question, shortened, names the chat.
    static func title(for question: String) -> String {
        let line = question.split(whereSeparator: \.isNewline).first.map(String.init) ?? question
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return untitled }
        return trimmed.count > 48 ? String(trimmed.prefix(47)) + "…" : trimmed
    }
}

struct AgentChatMessage: Identifiable, Codable, Equatable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
        /// Crenel's own line: "Shared meeting.md and 3 screenshots".
        case context
        case error
    }

    let id: UUID
    var role: Role
    var text: String
    /// What the agent did on the way ("Read meeting.md").
    var steps: [String]
    var createdAt: Date

    init(id: UUID = UUID(), role: Role, text: String, steps: [String] = [], createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.steps = steps
        self.createdAt = createdAt
    }
}

extension CLIAgentTool: Codable {
    var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }
}
