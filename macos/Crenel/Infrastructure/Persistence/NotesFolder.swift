import CryptoKit
import Foundation

/// Keeps a readable copy of every note in the folder the user chose. Crenel's own files
/// stay the source; a copy the user has edited is never overwritten and never deleted.
actor NotesFolder {
    private struct Copy: Codable, Equatable {
        var path: String
        var digest: String
    }

    private let ledgerURL: URL
    private let locale: Locale
    private var folder: URL?
    private var ledger: [UUID: Copy]?

    init(ledgerURL: URL, locale: Locale = .current) {
        self.ledgerURL = ledgerURL
        self.locale = locale
    }

    static func live() -> NotesFolder {
        let root = (try? AppStorageLayout.applicationSupport().root) ?? FileManager.default.temporaryDirectory
        return NotesFolder(ledgerURL: root.appending(path: "notes-folder.json"))
    }

    func use(_ path: String?) {
        folder = path.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// Writes or refreshes the meeting's copy. Returns the file, or nil when there is no
    /// folder or the user has changed the copy.
    @discardableResult
    func save(_ markdown: String, for meeting: StoredMeeting) throws -> URL? {
        guard let folder else { return nil }
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var copies = load()
        let data = Data(markdown.utf8)
        var target = folder.appending(path: Self.fileName(for: meeting, locale: locale))

        if let previous = copies[meeting.id] {
            let old = URL(filePath: previous.path)
            let isHere = old.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
            if isHere, let existing = try? Data(contentsOf: old) {
                // Edited since: it is the user's text now.
                guard Self.digest(existing) == previous.digest else { return nil }
                if old.standardizedFileURL == target.standardizedFileURL {
                    try data.write(to: old, options: .atomic)
                } else {
                    target = Self.free(target)
                    try data.write(to: target, options: .atomic)
                    try manager.removeItem(at: old)
                }
                copies[meeting.id] = Copy(path: target.path, digest: Self.digest(data))
                try store(copies)
                return target
            }
        }
        target = Self.free(target)
        try data.write(to: target, options: .atomic)
        copies[meeting.id] = Copy(path: target.path, digest: Self.digest(data))
        try store(copies)
        return target
    }

    func fileURL(for meetingID: UUID) -> URL? {
        load()[meetingID].map { URL(filePath: $0.path) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// "21 December · Design review.md"
    static func fileName(for meeting: StoredMeeting, locale: Locale = .current) -> String {
        let day = meeting.startedAt.formatted(.dateTime.day().month(.wide).locale(locale))
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|#^[]").union(.controlCharacters).union(.newlines)
        let title = meeting.title.components(separatedBy: forbidden).joined(separator: " ")
            .split(separator: " ").joined(separator: " ").prefix(90)
        return "\(day) · \(title.isEmpty ? "Crenel" : String(title)).md"
    }

    /// What stops Crenel from writing there; nil when it can. Creates the folder.
    static func problem(with path: String) -> String? {
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let probe = folder.appending(path: ".crenel-\(UUID().uuidString)")
            try Data().write(to: probe)
            try FileManager.default.removeItem(at: probe)
            return nil
        } catch {
            return String(localized: "Allow access to the folder or choose another one. Notes stay in Crenel meanwhile.")
        }
    }

    private static func free(_ url: URL) -> URL {
        let folder = url.deletingLastPathComponent(), base = url.deletingPathExtension().lastPathComponent
        var candidate = url, number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appending(path: "\(base) \(number).md")
            number += 1
        }
        return candidate
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func load() -> [UUID: Copy] {
        if let ledger { return ledger }
        let stored = (try? Data(contentsOf: ledgerURL)).flatMap { try? JSONDecoder().decode([UUID: Copy].self, from: $0) } ?? [:]
        ledger = stored
        return stored
    }

    private func store(_ copies: [UUID: Copy]) throws {
        ledger = copies
        try JSONEncoder().encode(copies).write(to: ledgerURL, options: .atomic)
    }
}
