import CoreGraphics
import Foundation
import XCTest
@testable import Crenel

final class MeetingAgentLauncherTests: XCTestCase {
    private let claude = URL(filePath: "/opt/homebrew/bin/claude")
    private let codex = URL(filePath: "/opt/homebrew/bin/codex")

    func testChosenProviderWinsAndOtherwiseClaudeCodeComesFirst() {
        let both: (CLIAgentTool) -> URL? = { $0 == .claudeCode ? self.claude : self.codex }
        XCTAssertEqual(MeetingAgentLauncher.resolveTool(preferred: .codex, locate: both)?.tool, .codex)
        XCTAssertEqual(MeetingAgentLauncher.resolveTool(preferred: .claudeCode, locate: both)?.tool, .claudeCode)
        XCTAssertEqual(MeetingAgentLauncher.resolveTool(preferred: .automatic, locate: both)?.tool, .claudeCode)

        let onlyCodex: (CLIAgentTool) -> URL? = { $0 == .codex ? self.codex : nil }
        XCTAssertEqual(MeetingAgentLauncher.resolveTool(preferred: .anthropic, locate: onlyCodex)?.executable, codex)
        XCTAssertNil(MeetingAgentLauncher.resolveTool(preferred: .codex, locate: { _ in nil }))
    }

    func testPromptPointsAtTheFilesInsteadOfCarryingTheTranscript() {
        let folder = URL(filePath: "/Users/me/Library/Application Support/Crenel/Meetings/ABC")
        let prompt = MeetingAgentLauncher.prompt(meetingFolder: folder, title: "Design review", screenshotCount: 2)
        XCTAssertTrue(prompt.contains(folder.path))
        XCTAssertTrue(prompt.contains("meeting.md"))
        XCTAssertTrue(prompt.contains("screenshots/: 2 screenshots"))
        XCTAssertTrue(prompt.contains("asking what I'd like to do"))

        let plain = MeetingAgentLauncher.prompt(meetingFolder: folder, title: "Sync", screenshotCount: 0)
        XCTAssertFalse(plain.contains("screenshots/"))
    }

    func testScriptQuotesEverythingAndStartsTheAgentWithThePrompt() {
        let prompt = "It's \"quoted\" $HOME `ls`"
        let script = MeetingAgentLauncher.script(
            executable: claude,
            workingDirectory: URL(filePath: "/tmp/Application Support/Meetings"),
            prompt: prompt
        )
        XCTAssertTrue(script.hasPrefix("#!/bin/zsh\nrm -f -- \"$0\"\n"))
        XCTAssertTrue(script.contains("cd '/tmp/Application Support/Meetings' || exit 1"))
        XCTAssertTrue(script.contains("exec '/opt/homebrew/bin/claude' 'It'\\''s \"quoted\" $HOME `ls`'"))
    }

    func testScriptRunsInZshAndHandsTheAgentTheExactPrompt() throws {
        // A fake agent that prints its first argument: the shell must pass the prompt unchanged.
        let folder = FileManager.default.temporaryDirectory.appending(path: "AgentLauncher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let agent = folder.appending(path: "agent")
        try Data("#!/bin/sh\nprintf '%s|%s' \"$PWD\" \"$1\" > \"$PWD/out.txt\"\n".utf8).write(to: agent)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: agent.path)
        let prompt = "Line one\nIt's \"two\" $HOME `id`"
        let script = folder.appending(path: "run.command")
        try Data(MeetingAgentLauncher.script(executable: agent, workingDirectory: folder, prompt: prompt).utf8).write(to: script)

        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = [script.path]
        process.environment = ["TERM": "dumb"]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        let output = try String(contentsOf: folder.appending(path: "out.txt"), encoding: .utf8)
        XCTAssertEqual(output, folder.resolvingSymlinksInPath().path + "|" + prompt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: script.path), "the script deletes itself")
    }

    func testDeleteAudioPreferenceDefaultsOffAndOlderDocumentsKeepIt() throws {
        XCTAssertFalse(MeetingProcessingPreferences.default.deletesAudioAfterTranscript)
        let old = try JSONDecoder().decode(MeetingProcessingPreferences.self, from: Data(#"{"transcription":"deepgram"}"#.utf8))
        XCTAssertFalse(old.deletesAudioAfterTranscript)
        var on = MeetingProcessingPreferences()
        on.deletesAudioAfterTranscript = true
        let decoded = try JSONDecoder().decode(MeetingProcessingPreferences.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(decoded.deletesAudioAfterTranscript)
    }

    func testScreenshotStoreNumbersPressesAndDropsMissingFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Screenshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try MeetingScreenshotStore.append([Self.image()], offset: 3_725, to: folder)
        let second = try MeetingScreenshotStore.append([Self.image(), Self.image()], offset: 4, to: folder)
        XCTAssertEqual(first.fileNames, ["001-1-02-05.png"])
        XCTAssertEqual(second.fileNames, ["002-00-04-1.png", "002-00-04-2.png"])
        XCTAssertEqual(MeetingScreenshotStore.load(from: folder).map(\.offset), [4, 3_725])

        try FileManager.default.removeItem(at: folder.appending(path: "screenshots/001-1-02-05.png"))
        XCTAssertEqual(MeetingScreenshotStore.load(from: folder).map(\.offset), [4])
        XCTAssertThrowsError(try MeetingScreenshotStore.append([], offset: 1, to: folder))
    }

    func testScreenshotBeforeAnyoneSpokeGoesUnderTheFirstSegment() {
        let segments = [
            TranscriptSegment(speakerID: "a", startTime: 5, endTime: 9, text: "Hi"),
            TranscriptSegment(speakerID: "b", startTime: 9, endTime: 20, text: "Hello")
        ]
        let shots = [
            MeetingScreenshot(offset: 1, takenAt: .now, fileNames: ["x.png"]),
            MeetingScreenshot(offset: 9, takenAt: .now, fileNames: ["y.png"]),
            MeetingScreenshot(offset: 600, takenAt: .now, fileNames: ["z.png"])
        ]
        let placed = MeetingMarkdownFormatter.placement(of: shots, in: segments)
        XCTAssertEqual(placed[0]?.map(\.fileNames), [["x.png"]])
        XCTAssertEqual(placed[1]?.map(\.fileNames), [["y.png"], ["z.png"]])
    }

    private static func image() -> CGImage {
        let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }
}
