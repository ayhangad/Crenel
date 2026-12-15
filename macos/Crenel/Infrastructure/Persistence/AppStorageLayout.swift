import Foundation

struct AppStorageLayout: Sendable {
    let root: URL
    let meetings: URL
    let tasks: URL
    let temporary: URL
    let recovery: URL
    let processingQueue: URL

    init(root: URL) {
        self.root = root
        meetings = root.appending(path: "Meetings", directoryHint: .isDirectory)
        tasks = root.appending(path: "Tasks", directoryHint: .isDirectory)
        temporary = root.appending(path: "Temporary", directoryHint: .isDirectory)
        recovery = root.appending(path: "Recovery", directoryHint: .isDirectory)
        processingQueue = root.appending(path: "ProcessingQueue", directoryHint: .isDirectory)
    }

    static var defaultFolderName: String {
        #if DEBUG
        "Crenel Dev"
        #else
        "Crenel"
        #endif
    }

    static func applicationSupport(
        fileManager: FileManager = .default,
        rootOverride: URL? = nil
    ) throws -> AppStorageLayout {
        if let rootOverride {
            return AppStorageLayout(root: rootOverride)
        }

        let applicationSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return AppStorageLayout(
            root: applicationSupport.appending(path: defaultFolderName, directoryHint: .isDirectory)
        )
    }

    func createDirectories(fileManager: FileManager = .default) throws {
        let privateDirectoryAttributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for directory in [root, meetings, tasks, temporary, recovery, processingQueue] {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: privateDirectoryAttributes
            )
            try? fileManager.setAttributes(privateDirectoryAttributes, ofItemAtPath: directory.path)
        }
    }

    static func protectPrivateDirectory(_ url: URL, fileManager: FileManager = .default) {
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    static func writePrivateData(
        _ data: Data,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
