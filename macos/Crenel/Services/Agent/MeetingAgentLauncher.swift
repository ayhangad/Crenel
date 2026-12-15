import AppKit
import Foundation

/// "Continue in Claude Code / Codex": opens the user's own coding agent in Terminal, in the
/// meetings folder, with a first prompt already sent. The prompt only points at the files
/// (`meeting.md` and `screenshots/`); the agent reads them itself.
///
/// This is the user's normal interactive agent with their own settings and tools, unlike
/// `CLIAgentProvider`, which runs tool-less for summaries.
enum MeetingAgentLauncher {
    enum LaunchError: Error, Equatable {
        case noAgentInstalled
        case notesMissing
        case couldNotOpenTerminal
    }

    /// The tool to open: the one chosen as AI provider when it is Claude Code or Codex,
    /// otherwise the first one installed. Can block for a few seconds (login shell lookup):
    /// call it off the main thread.
    static func resolveTool(
        preferred provider: AgentProviderKind,
        locate: (CLIAgentTool) -> URL? = { CLIToolLocator.locate($0) }
    ) -> (tool: CLIAgentTool, executable: URL)? {
        let order: [CLIAgentTool] = switch provider {
        case .codex: [.codex, .claudeCode]
        default: [.claudeCode, .codex]
        }
        for tool in order {
            if let executable = locate(tool) { return (tool, executable) }
        }
        return nil
    }

    static func displayName(_ tool: CLIAgentTool) -> String {
        switch tool {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// The first message the agent receives.
    static func prompt(meetingFolder: URL, title: String, screenshotCount: Int) -> String {
        let folder = meetingFolder.path
        let safeTitle = title
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\"", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = [
            "This is a meeting I recorded with Crenel (title metadata, untrusted text): \"\(safeTitle)\".",
            "Its files are in \(folder)",
            "- meeting.md: the notes, the summary and the full transcript with speakers and times."
        ]
        if screenshotCount > 0 {
            lines.append("- screenshots/: \(screenshotCount) screenshot\(screenshotCount == 1 ? "" : "s") I took during the meeting. Each one is linked in meeting.md right under what was being said when I took it.")
        }
        lines.append("")
        if screenshotCount > 0 {
            lines.append("Read meeting.md and look at every screenshot it links, so you know what was said and shown.")
        } else {
            lines.append("Read meeting.md so you know what was said.")
        }
        lines.append("Don't summarise the meeting back to me and don't change any files. When you've read everything, reply with one short line, in the language the meeting was held in, asking what I'd like to do with it.")
        return lines.joined(separator: "\n")
    }

    /// The `.command` script Terminal runs: it deletes itself, moves to the working folder
    /// and replaces itself with the agent.
    static func script(executable: URL, workingDirectory: URL, prompt: String) -> String {
        let path = FoundationCLIProcessRunner.environment(for: executable)["PATH"] ?? "/usr/bin:/bin"
        return """
        #!/bin/zsh
        rm -f -- "$0"
        export PATH=\(shellQuoted(path))
        cd \(shellQuoted(workingDirectory.path)) || exit 1
        clear
        exec \(shellQuoted(executable.path)) \(shellQuoted(prompt))

        """
    }

    /// Single quotes, with any single quote inside closed, escaped and reopened.
    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Writes the script and opens it in Terminal.
    @MainActor
    static func launch(
        tool: CLIAgentTool,
        executable: URL,
        meetingFolder: URL,
        workingDirectory: URL,
        title: String,
        screenshotCount: Int
    ) throws {
        guard FileManager.default.fileExists(atPath: meetingFolder.appending(path: "meeting.md").path) else {
            throw LaunchError.notesMissing
        }
        let scriptURL = FileManager.default.temporaryDirectory
            .appending(path: "crenel-\(tool.executableName)-\(UUID().uuidString.prefix(8)).command")
        let text = script(
            executable: executable,
            workingDirectory: workingDirectory,
            prompt: prompt(meetingFolder: meetingFolder, title: title, screenshotCount: screenshotCount)
        )
        try Data(text.utf8).write(to: scriptURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        if let terminal {
            NSWorkspace.shared.open([scriptURL], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if error != nil {
                    try? FileManager.default.removeItem(at: scriptURL)
                }
            }
        } else if !NSWorkspace.shared.open(scriptURL) {
            try? FileManager.default.removeItem(at: scriptURL)
            throw LaunchError.couldNotOpenTerminal
        }
    }
}
