import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The `screenshots` folder of a recording: PNG files plus `screenshots.json`, the list that
/// ties each press to its time. It lives in the capture folder while recording and is copied
/// whole into the meeting's folder when the recording is saved.
enum MeetingScreenshotStore {
    static let folderName = "screenshots"
    static let indexFileName = "screenshots.json"

    enum StoreError: Error, Equatable {
        case noImages
        case encodingFailed
    }

    /// Writes one press (one PNG per display) and appends it to the index.
    @discardableResult
    static func append(
        _ images: [CGImage],
        offset: TimeInterval,
        takenAt: Date = Date(),
        to recordingDirectory: URL,
        fileManager: FileManager = .default
    ) throws -> MeetingScreenshot {
        guard !images.isEmpty else { throw StoreError.noImages }
        let folder = recordingDirectory.appending(path: folderName, directoryHint: .isDirectory)
        try fileManager.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var index = load(from: recordingDirectory, fileManager: fileManager)
        let maxExisting = (try? fileManager.contentsOfDirectory(atPath: folder.path))?
            .compactMap { name -> Int? in
                guard let prefix = name.split(separator: "-", maxSplits: 1).first else { return nil }
                return Int(prefix)
            }
            .max() ?? 0
        let number = max(index.count, maxExisting) + 1
        let stamp = TranscriptTextFormatter.timestamp(max(0, offset)).replacingOccurrences(of: ":", with: "-")
        var fileNames: [String] = []
        for (displayIndex, image) in images.enumerated() {
            let suffix = images.count > 1 ? "-\(displayIndex + 1)" : ""
            let name = String(format: "%03d", number) + "-\(stamp)\(suffix).png"
            let fileURL = folder.appending(path: name)
            try writePNG(image, to: fileURL)
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            fileNames.append(name)
        }
        let screenshot = MeetingScreenshot(offset: max(0, offset), takenAt: takenAt, fileNames: fileNames)
        index.append(screenshot)
        try AppStorageLayout.writePrivateData(
            encoder.encode(index),
            to: folder.appending(path: indexFileName),
            fileManager: fileManager
        )
        return screenshot
    }

    /// The presses saved in a recording or meeting folder, oldest first. Entries whose files
    /// are gone are dropped.
    static func load(from directory: URL, fileManager: FileManager = .default) -> [MeetingScreenshot] {
        let folder = directory.appending(path: folderName, directoryHint: .isDirectory)
        guard let data = try? Data(contentsOf: folder.appending(path: indexFileName)),
              let index = try? decoder.decode([MeetingScreenshot].self, from: data) else { return [] }
        return index.compactMap { shot in
            let files = shot.fileNames.filter { name in
                URL(fileURLWithPath: name).lastPathComponent == name
                    && fileManager.fileExists(atPath: folder.appending(path: name).path)
            }
            guard !files.isEmpty else { return nil }
            var kept = shot
            kept.fileNames = files
            return kept
        }
        .sorted { $0.offset < $1.offset }
    }

    /// Copies the folder from a recording into a meeting being saved. Returns the presses
    /// copied, or nil when there were none.
    static func copy(from source: URL, to destination: URL, fileManager: FileManager = .default) throws -> [MeetingScreenshot]? {
        let shots = load(from: source, fileManager: fileManager)
        guard !shots.isEmpty else { return nil }
        try fileManager.copyItem(
            at: source.appending(path: folderName, directoryHint: .isDirectory),
            to: destination.appending(path: folderName, directoryHint: .isDirectory)
        )
        return shots
    }

    static func combine(
        _ sources: [(URL, TimeInterval)],
        into directory: URL,
        fileManager: FileManager = .default
    ) throws {
        var index: [MeetingScreenshot] = []
        let folder = directory.appending(path: folderName, directoryHint: .isDirectory)
        for (part, source) in sources.enumerated() {
            for var shot in load(from: source.0, fileManager: fileManager) {
                try fileManager.createDirectory(
                    at: folder,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                shot.offset += source.1
                shot.fileNames = try shot.fileNames.map { name in
                    let newName = "part-\(part + 1)-\(name)"
                    let original = source.0.appending(path: folderName).appending(path: name)
                    let destination = folder.appending(path: newName)
                    try fileManager.copyItem(at: original, to: destination)
                    try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
                    return newName
                }
                index.append(shot)
            }
        }
        if !index.isEmpty {
            try AppStorageLayout.writePrivateData(
                encoder.encode(index),
                to: folder.appending(path: indexFileName),
                fileManager: fileManager
            )
        }
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw StoreError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw StoreError.encodingFailed }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
