import Foundation
import XCTest
@testable import Crenel

final class AgentChatTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "AgentChat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Arguments

    func testClaudeTurnReadsOnlyAndStartsThenResumesItsSession() {
        let folder = URL(filePath: "/tmp/m")
        var turn = AgentChatTurn(tool: .claudeCode, model: "sonnet", sessionID: "abc", resumes: false,
                                 meetingFolder: folder, prompt: "hi")
        let first = turn.arguments
        XCTAssertEqual(Array(first.prefix(5)), ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"])
        XCTAssertEqual(value(after: "--model", in: first), "sonnet")
        XCTAssertEqual(value(after: "--tools", in: first), "Read,Glob,Grep")
        XCTAssertEqual(value(after: "--allowedTools", in: first), "Read,Glob,Grep")
        XCTAssertEqual(value(after: "--setting-sources", in: first), "")
        XCTAssertTrue(first.contains("--strict-mcp-config"))
        XCTAssertEqual(value(after: "--session-id", in: first), "abc")
        XCTAssertFalse(first.contains("--resume"))

        turn.resumes = true
        XCTAssertEqual(value(after: "--resume", in: turn.arguments), "abc")
        XCTAssertFalse(turn.arguments.contains("--session-id"))
    }

    func testCodexTurnRunsReadOnlyWithImagesFirstAndResumesItsThread() {
        let folder = URL(filePath: "/tmp/m")
        var turn = AgentChatTurn(tool: .codex, model: "gpt-6.2-sol", sessionID: nil, resumes: false,
                                 meetingFolder: folder, prompt: "hi",
                                 images: [URL(filePath: "/tmp/m/screenshots/001.png")])
        let first = turn.arguments
        XCTAssertEqual(first.first, "exec")
        XCTAssertEqual(value(after: "--sandbox", in: first), "read-only")
        XCTAssertEqual(value(after: "-m", in: first), "gpt-6.2-sol")
        XCTAssertTrue(first.contains("--ignore-user-config") && first.contains("--ignore-rules") && first.contains("--json"))
        XCTAssertTrue(first.contains("--image=/tmp/m/screenshots/001.png"))
        XCTAssertEqual(first.last, "-")

        turn.sessionID = "thread-1"
        turn.resumes = true
        turn.images = []
        let next = turn.arguments
        XCTAssertEqual(Array(next.prefix(2)), ["exec", "resume"])
        XCTAssertTrue(next.contains(#"sandbox_mode="read-only""#))
        XCTAssertEqual(Array(next.suffix(2)), ["thread-1", "-"])
        XCTAssertFalse(next.contains { $0.hasPrefix("--image") })

        // A screenshot attached to a later message goes with that turn.
        turn.images = [URL(filePath: "/tmp/m/screenshots/002.png")]
        XCTAssertEqual(Array(turn.arguments.suffix(3)), ["--image=/tmp/m/screenshots/002.png", "thread-1", "-"])
    }

    func testAttachmentsTravelWithTheMessageAndNameTheFiles() throws {
        XCTAssertEqual(AgentWorkspaceModel.prompt("What's this?", attachments: []), "What's this?")
        let prompt = AgentWorkspaceModel.prompt("", attachments: ["001.png", "002.png"])
        XCTAssertTrue(prompt.contains("screenshots/001.png, screenshots/002.png"))
        XCTAssertEqual(AgentChatMessage.screenshotReferences(in: "See screenshots/001-00-12.png and `screenshots/001-00-12.png`, then screenshots/x.png."),
                       ["001-00-12.png", "x.png"])
        let old = try JSONDecoder().decode(AgentChatMessage.self, from: Data(#"{"id":"\#(UUID().uuidString)","role":"user","text":"hi","steps":[],"createdAt":0}"#.utf8))
        XCTAssertEqual(old.attachments, [])
    }

    // MARK: Streams

    func testClaudeStreamBecomesSessionStepsAndText() {
        let lines = [
            #"{"type":"system","subtype":"init","session_id":"s-1","tools":["Read"]}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/x/meeting.md"}}]}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{"}}}"#,
            #"{"type":"result","subtype":"success","is_error":false,"result":"Hello","session_id":"s-1"}"#,
            "not json"
        ]
        let events = lines.flatMap(ClaudeStreamParser.events(from:))
        XCTAssertEqual(events, [.session("s-1"), .step("Read meeting.md"), .textBreak, .text("Hel")])
        XCTAssertEqual(ClaudeStreamParser.events(from: #"{"type":"result","is_error":true,"result":"Not logged in"}"#),
                       [.failed("Not logged in")])
    }

    func testCodexStreamBecomesThreadStepsAndMessages() {
        let lines = [
            #"{"type":"thread.started","thread_id":"t-1"}"#,
            #"{"type":"turn.started"}"#,
            #"{"type":"item.started","item":{"id":"item_0","type":"command_execution","command":"/bin/zsh -lc 'cat meeting.md'","status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"item_0","type":"command_execution","command":"/bin/zsh -lc 'cat meeting.md'"}}"#,
            #"{"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"banana"}}"#,
            #"{"type":"turn.completed","usage":{}}"#
        ]
        XCTAssertEqual(lines.flatMap(CodexStreamParser.events(from:)),
                       [.session("t-1"), .step("Ran cat meeting.md"), .textBreak, .text("banana")])
        XCTAssertEqual(CodexStreamParser.events(from: #"{"type":"turn.failed","error":{"message":"usage limit"}}"#),
                       [.failed("usage limit")])
    }

    func testRunnerStreamsAFakeToolsLinesAndReportsAFailedExit() async throws {
        let tool = root.appending(path: "fake-claude")
        let script = """
        #!/bin/sh
        read prompt
        printf '%s\\n' '{"type":"system","subtype":"init","session_id":"s-9"}'
        printf '%s' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'
        printf '%s' "$prompt"
        printf '%s\\n' '"}}}'
        exit 3
        """
        try Data(script.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let turn = AgentChatTurn(tool: .claudeCode, model: "sonnet", sessionID: "s-9", resumes: false,
                                 meetingFolder: root, prompt: "ping\n")
        var events: [AgentChatEvent] = []
        for await event in CLIAgentChatRunner().run(turn, executable: tool) { events.append(event) }
        XCTAssertEqual(Array(events.prefix(2)), [.session("s-9"), .text("ping")])
        XCTAssertEqual(events.count, 3)
        if case .failed = events.last {} else { XCTFail("a non-zero exit is reported") }
    }

    // MARK: Models

    func testCodexCatalogKeepsListedModelsInOrderAndDefaultsToTheNewestSol() {
        let json = #"""
        {"models":[
          {"slug":"gpt-6.2-astra","display_name":"GPT-6.2-Astra","visibility":"list","priority":2},
          {"slug":"hidden","display_name":"Hidden","visibility":"hide","priority":0},
          {"slug":"gpt-6.2-sol","display_name":"GPT-6.2-Sol","visibility":"list","priority":1},
          {"slug":"gpt-6.1-sol","display_name":"GPT-6.1-Sol","visibility":"list","priority":5}
        ]}
        """#
        let models = AgentModelCatalog.parseCodexCatalog(Data(json.utf8))
        XCTAssertEqual(models.map(\.id), ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-sol"])
        XCTAssertEqual(AgentModelCatalog.defaultCodexModel(in: models), "gpt-6.2-sol")
        XCTAssertEqual(AgentModelCatalog.resolvedModel(for: .codex, saved: nil, codex: models), "gpt-6.2-sol")
        XCTAssertEqual(AgentModelCatalog.resolvedModel(for: .codex, saved: "gpt-6.2-astra", codex: models), "gpt-6.2-astra")
        XCTAssertEqual(AgentModelCatalog.resolvedModel(for: .codex, saved: "gone", codex: models), "gpt-6.2-sol")
        XCTAssertEqual(AgentModelCatalog.resolvedModel(for: .claudeCode, saved: nil, codex: []), "sonnet")
        XCTAssertEqual(AgentModelCatalog.resolvedModel(for: .claudeCode, saved: "opus", codex: []), "opus")
    }

    func testAgentPreferencesKeepModelChoicesAndSummariesUseSonnetByDefault() throws {
        XCTAssertEqual(AgentPreferences.default.modelID(for: .claudeCode), "sonnet")
        XCTAssertNil(AgentPreferences.default.modelID(for: .codex))
        var preferences = AgentPreferences()
        preferences.claudeCodeModelID = "opus"
        preferences.codexModelID = "gpt-6.2-astra"
        let decoded = try JSONDecoder().decode(AgentPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(decoded.modelID(for: .claudeCode), "opus")
        XCTAssertEqual(decoded.modelID(for: .codex), "gpt-6.2-astra")
        let old = try JSONDecoder().decode(AgentPreferences.self, from: Data(#"{"provider":"codex"}"#.utf8))
        XCTAssertNil(old.codexModelID)
    }

    // MARK: Store

    func testChatsAreSavedInTheirMeetingFolderAndNeverIntoAMissingMeeting() async throws {
        let meetings = root.appending(path: "Meetings")
        let meetingID = UUID()
        try FileManager.default.createDirectory(at: meetings.appending(path: meetingID.uuidString), withIntermediateDirectories: true)
        let store = AgentChatStore(meetingsDirectory: { meetings })
        let older = AgentChat(meetingID: meetingID, tool: .claudeCode, model: "sonnet", createdAt: Date(timeIntervalSince1970: 1))
        let newer = AgentChat(meetingID: meetingID, tool: .codex, model: "gpt-6.2-sol", createdAt: Date(timeIntervalSince1970: 2),
                              messages: [AgentChatMessage(role: .user, text: "Hi")])
        try await store.save(newer)
        try await store.save(older)
        let loaded = await store.chats(for: meetingID)
        XCTAssertEqual(loaded.map(\.id), [older.id, newer.id])
        XCTAssertEqual(loaded.last?.messages.first?.text, "Hi")

        try await store.delete(older)
        let afterDelete = await store.chats(for: meetingID)
        XCTAssertEqual(afterDelete.map(\.id), [newer.id])

        let orphan = AgentChat(meetingID: UUID(), tool: .claudeCode, model: "sonnet")
        try await store.save(orphan)
        XCTAssertFalse(FileManager.default.fileExists(atPath: meetings.appending(path: orphan.meetingID.uuidString).path))
    }

    func testChatTitleComesFromTheFirstQuestion() {
        XCTAssertEqual(AgentChat.title(for: "  Who owns the launch?\nmore"), "Who owns the launch?")
        XCTAssertEqual(AgentChat.title(for: String(repeating: "a", count: 60)).count, 48)
        XCTAssertEqual(AgentChat.title(for: "  "), AgentChat.untitled)
    }

    // MARK: Workspace

    @MainActor
    func testEmbeddedChatKeepsDraftAndAttachmentsPerMeetingWithoutStartingATurn() async throws {
        let meetings = root.appending(path: "Meetings")
        let runner = ScriptedRunner()
        let model = AgentWorkspaceModel(.init(
            store: AgentChatStore(meetingsDirectory: { meetings }), runner: runner,
            meetingFolder: { meetings.appending(path: $0.uuidString) },
            loadPreferences: { .default }, locate: { URL(filePath: "/usr/bin/\($0.rawValue)") }, codexModels: { [] }
        ))
        let a = UUID(), b = UUID()
        await model.prepareComposer(for: a)
        let draft = try XCTUnwrap(model.currentChat(for: a))
        model.drafts[draft.id] = "Check this slide"
        model.attach("001.png", to: draft.id)
        await model.prepareComposer(for: b)
        await model.prepareComposer(for: a)
        XCTAssertNil(model.selectedMeetingID)
        XCTAssertTrue(runner.turns.isEmpty)
        XCTAssertEqual(model.currentChat(for: a)?.id, draft.id)
        XCTAssertEqual(model.drafts[draft.id], "Check this slide")
        XCTAssertEqual(model.draftAttachments[draft.id], ["001.png"])
        let other = try XCTUnwrap(model.currentChat(for: b))
        XCTAssertNotEqual(draft.id, other.id)
        XCTAssertNil(model.draftAttachments[other.id])
        XCTAssertNil(model.drafts[other.id])
        await model.prepareComposer(for: a, fresh: true)
        let fresh = try XCTUnwrap(model.currentChat(for: a))
        XCTAssertNotEqual(fresh.id, draft.id)
        XCTAssertNil(model.drafts[fresh.id])
        XCTAssertEqual(model.drafts[draft.id], "Check this slide")
        XCTAssertTrue(runner.turns.isEmpty)
    }

    @MainActor
    func testOpeningAMeetingStartsAChatThatReadsFirstThenResumesItsSession() async throws {
        let meetings = root.appending(path: "Meetings")
        let meetingID = UUID()
        let folder = meetings.appending(path: meetingID.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let runner = ScriptedRunner()
        let model = AgentWorkspaceModel(AgentWorkspaceModel.Dependencies(
            store: AgentChatStore(meetingsDirectory: { meetings }),
            runner: runner,
            meetingFolder: { _ in folder },
            loadPreferences: { AgentPreferences(provider: .codex) },
            locate: { URL(filePath: "/usr/bin/\($0.rawValue)") },
            codexModels: { [AgentModelOption(id: "gpt-6.2-sol", title: "GPT-6.2-Sol")] }
        ))

        await model.open(meeting: meetingID)
        try await waitUntil { model.running.isEmpty && runner.turns.count == 1 }
        let chat = try XCTUnwrap(model.selectedChat)
        XCTAssertEqual(chat.tool, .codex)
        XCTAssertEqual(chat.model, "gpt-6.2-sol")
        XCTAssertEqual(chat.sessionID, "session-1")
        XCTAssertEqual(chat.messages.map(\.role), [.context, .assistant])
        XCTAssertEqual(chat.messages.last?.text, "What would you like to do?")
        XCTAssertEqual(chat.messages.last?.steps, ["Read meeting.md"])
        XCTAssertFalse(runner.turns[0].resumes)
        XCTAssertTrue(runner.turns[0].prompt.contains("Read meeting.md"))

        model.drafts[chat.id] = "List the decisions"
        model.send(in: chat.id)
        try await waitUntil { runner.turns.count == 2 && model.running.isEmpty }
        XCTAssertTrue(runner.turns[1].resumes)
        XCTAssertEqual(runner.turns[1].sessionID, "session-1")
        XCTAssertEqual(model.selectedChat?.title, "List the decisions")
        XCTAssertFalse(model.canChangeTool(try XCTUnwrap(model.selectedChat)))

        // Saved: a fresh window finds the same chat.
        try await Task.sleep(for: .milliseconds(100))
        let reloaded = await AgentChatStore(meetingsDirectory: { meetings }).chats(for: meetingID)
        XCTAssertEqual(reloaded.first?.messages.count, 4)
    }

    @MainActor
    func testAskOnAScreenshotStartsTheMessageWithIt() async throws {
        let meetings = root.appending(path: "Meetings")
        let meetingID = UUID()
        try FileManager.default.createDirectory(at: meetings.appending(path: meetingID.uuidString), withIntermediateDirectories: true)
        let model = AgentWorkspaceModel(AgentWorkspaceModel.Dependencies(
            store: AgentChatStore(meetingsDirectory: { meetings }),
            runner: ScriptedRunner(),
            meetingFolder: { meetings.appending(path: $0.uuidString) },
            loadPreferences: { AgentPreferences() },
            locate: { URL(filePath: "/usr/bin/\($0.rawValue)") },
            codexModels: { [] }
        ))
        await model.open(meeting: meetingID)
        let chatID = try XCTUnwrap(model.selectedChatID)
        model.askAbout(screenshot: "001-01-35.png", at: 95)
        model.askAbout(screenshot: "001-01-35.png", at: 95)
        XCTAssertEqual(model.draftAttachments[chatID], ["001-01-35.png"])
        model.detach("001-01-35.png", from: chatID)
        XCTAssertEqual(model.draftAttachments[chatID], [])
    }

    func testTheEarTapAreaLeavesAHoleForTheScreenshotButton() {
        let shape = NotchEarTapShape(height: 32, holes: [CGRect(x: 200, y: 5, width: 30, height: 22)])
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 300, height: 60))
        XCTAssertTrue(path.contains(CGPoint(x: 50, y: 16), eoFill: true))
        XCTAssertFalse(path.contains(CGPoint(x: 215, y: 16), eoFill: true), "a click on the button doesn't open the panel")
        XCTAssertFalse(path.contains(CGPoint(x: 50, y: 50), eoFill: true))
    }

    // MARK: Markdown

    func testMarkdownBlocks() {
        let blocks = AgentMarkdownBlock.parse("""
        ## Decisions
        - Ship **Friday**
          - with docs
        1. Ece owns it

        > quoted
        ![Screenshot · 00:12](screenshots/001.png)
        ```
        let x = 1
        ```
        Plain line
        """)
        XCTAssertEqual(blocks, [
            .heading(2, "Decisions"),
            .item("•", "Ship **Friday**", 0),
            .item("•", "with docs", 1),
            .item("1.", "Ece owns it", 0),
            .quote("quoted"),
            .image(alt: "Screenshot · 00:12", path: "screenshots/001.png"),
            .code("let x = 1"),
            .paragraph("Plain line")
        ])
    }

    // MARK: Helpers

    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    @MainActor
    private func waitUntil(_ condition: @escaping () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("timed out")
    }
}

/// Answers every turn with a step and a line of text, and records what it was asked.
private final class ScriptedRunner: AgentChatRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var _turns: [AgentChatTurn] = []
    var turns: [AgentChatTurn] { lock.lock(); defer { lock.unlock() }; return _turns }

    func run(_ turn: AgentChatTurn, executable: URL) -> AsyncStream<AgentChatEvent> {
        lock.lock(); _turns.append(turn); let count = _turns.count; lock.unlock()
        return AsyncStream { continuation in
            if count == 1 {
                continuation.yield(.session("session-1"))
                continuation.yield(.step("Read meeting.md"))
                continuation.yield(.textBreak)
                continuation.yield(.text("What would you like to do?"))
            } else {
                continuation.yield(.text("Ship on Friday."))
            }
            continuation.finish()
        }
    }
}
