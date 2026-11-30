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
    /// Screenshots attached to the message, as file names in `screenshots/`.
    var attachments: [String]
    var createdAt: Date

    init(id: UUID = UUID(), role: Role, text: String, steps: [String] = [], attachments: [String] = [], createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.steps = steps
        self.attachments = attachments
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey { case id, role, text, steps, attachments, createdAt }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(Role.self, forKey: .role)
        text = try container.decode(String.self, forKey: .text)
        steps = try container.decodeIfPresent([String].self, forKey: .steps) ?? []
        attachments = try container.decodeIfPresent([String].self, forKey: .attachments) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    /// Screenshot files a text points at: `screenshots/001-00-12.png`, in order, once each.
    static func screenshotReferences(in text: String) -> [String] {
        var seen = Set<String>()
        return text.matches(of: /screenshots\/([A-Za-z0-9._-]+\.png)/).compactMap { match in
            let name = String(match.1)
            return seen.insert(name).inserted ? name : nil
        }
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
