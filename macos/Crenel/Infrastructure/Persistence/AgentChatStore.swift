import Foundation

/// Chats live inside their meeting's folder (`chats/<id>.json`), so deleting a meeting or its
/// retention clean-up takes them along.
actor AgentChatStore {
    private let meetingsDirectory: @Sendable () async -> URL
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(meetingsDirectory: @escaping @Sendable () async -> URL) {
        self.meetingsDirectory = meetingsDirectory
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    private func folder(for meetingID: UUID) async -> URL {
        await meetingsDirectory()
            .appending(path: meetingID.uuidString, directoryHint: .isDirectory)
            .appending(path: "chats", directoryHint: .isDirectory)
    }

    /// Oldest first, the order of the tabs. Unreadable files are skipped.
    func chats(for meetingID: UUID) async -> [AgentChat] {
        let folder = await folder(for: meetingID)
        let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(AgentChat.self, from: Data(contentsOf: $0)) }
            .filter { $0.meetingID == meetingID && $0.schemaVersion == AgentChat.currentSchemaVersion }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func save(_ chat: AgentChat) async throws {
        let folder = await folder(for: chat.meetingID)
        // Only into a meeting that still exists.
        guard fileManager.fileExists(atPath: folder.deletingLastPathComponent().path) else { return }
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(chat).write(to: folder.appending(path: "\(chat.id.uuidString).json"), options: .atomic)
    }

    func delete(_ chat: AgentChat) async throws {
        let url = await folder(for: chat.meetingID).appending(path: "\(chat.id.uuidString).json")
        if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
    }
}
