import Foundation
import SwiftUI

/// The Agent window's state: which meeting and chat are open, the chats of each meeting,
/// and the turns running. Turns keep running when you switch chats.
@MainActor
final class AgentWorkspaceModel: ObservableObject {
    struct Dependencies {
        var store: AgentChatStore
        var runner: any AgentChatRunning = CLIAgentChatRunner()
        var meetingFolder: (UUID) async -> URL
        var loadPreferences: () async -> AgentPreferences
        var locate: @Sendable (CLIAgentTool) -> URL? = { CLIToolLocator.locate($0) }
        var codexModels: () async -> [AgentModelOption] = { await AgentModelCatalog.codexModels() }
        var loadTranscription: (UUID) async -> StoredTranscription? = { _ in nil }
        var openInTerminal: (AgentChat) -> Void = { _ in }
        var revealFolder: (UUID) -> Void = { _ in }
    }

    @Published var selectedMeetingID: UUID?
    @Published private(set) var chats: [UUID: [AgentChat]] = [:]
    @Published private var selectedChats: [UUID: UUID] = [:]
    @Published private(set) var running: Set<UUID> = []
    @Published private(set) var tools: [CLIAgentTool: URL] = [:]
    @Published private(set) var codexModels: [AgentModelOption] = []
    @Published private(set) var isLoaded = false
    @Published var drafts: [UUID: String] = [:]
    /// Screenshots waiting to go with the next message, per chat.
    @Published var draftAttachments: [UUID: [String]] = [:]
    /// The transcript beside the chat.
    @Published var showsTranscript = true
    /// A screenshot shown over the whole window.
    @Published var preview: URL?
    private var transcriptions: [UUID: StoredTranscription] = [:]

    private let dependencies: Dependencies
    private var preferences = AgentPreferences.default
    private var tasks: [UUID: Task<Void, Never>] = [:]

    init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    // MARK: Reading

    var selectedChatID: UUID? {
        get { selectedMeetingID.flatMap { selectedChats[$0] } }
        set { if let meeting = selectedMeetingID { selectedChats[meeting] = newValue } }
    }

    var selectedChat: AgentChat? {
        guard let meeting = selectedMeetingID, let id = selectedChats[meeting] else { return nil }
        return chats[meeting]?.first { $0.id == id }
    }

    func chats(of meetingID: UUID) -> [AgentChat] { chats[meetingID] ?? [] }

    var availableTools: [CLIAgentTool] { CLIAgentTool.allCases.filter { tools[$0] != nil } }

    func modelOptions(for tool: CLIAgentTool) -> [AgentModelOption] {
        AgentModelCatalog.options(for: tool, codex: codexModels)
    }

    // MARK: Loading

    func load() async {
        preferences = await dependencies.loadPreferences()
        let locate = dependencies.locate
        tools = await Task.detached(priority: .userInitiated) {
            var found: [CLIAgentTool: URL] = [:]
            for tool in CLIAgentTool.allCases { found[tool] = locate(tool) }
            return found
        }.value
        if tools[.codex] != nil { codexModels = await dependencies.codexModels() }
        isLoaded = true
    }

    /// Settings changed: new chats use the new defaults.
    func reloadPreferences() async {
        preferences = await dependencies.loadPreferences()
    }

    func select(meeting meetingID: UUID) async {
        selectedMeetingID = meetingID
        await loadChats(for: meetingID)
    }

    private func loadChats(for meetingID: UUID) async {
        if chats[meetingID] == nil {
            let saved = await dependencies.store.chats(for: meetingID)
            if chats[meetingID] == nil { chats[meetingID] = saved }
        }
        if selectedChats[meetingID] == nil { selectedChats[meetingID] = chats[meetingID]?.last?.id }
    }

    func currentChat(for meetingID: UUID) -> AgentChat? {
        chats[meetingID]?.first { $0.id == selectedChats[meetingID] }
    }

    func choose(_ chat: AgentChat) {
        selectedChats[chat.meetingID] = chat.id
    }

    /// Opening notes may prepare a local draft. A turn only starts on explicit send.
    func prepareComposer(for meetingID: UUID, fresh: Bool = false) async {
        if !isLoaded { await load() }
        await loadChats(for: meetingID)
        guard let tool = defaultTool, fresh || currentChat(for: meetingID) == nil else { return }
        if let empty = chats[meetingID]?.last(where: {
            $0.messages.isEmpty && (drafts[$0.id] ?? "").isEmpty &&
                (draftAttachments[$0.id] ?? []).isEmpty && !running.contains($0.id)
        }) {
            choose(empty)
            return
        }
        let chat = AgentChat(meetingID: meetingID, tool: tool, model: defaultModel(for: tool))
        chats[meetingID, default: []].append(chat)
        choose(chat)
    }

    /// "Continue in Agent": the meeting's latest chat, or a new one that starts reading.
    func open(meeting meetingID: UUID) async {
        if !isLoaded { await load() }
        await select(meeting: meetingID)
        if let draft = currentChat(for: meetingID), draft.messages.isEmpty {
            startTurn(chatID: draft.id, meetingID: meetingID, prompt: AgentChatTurn.opening(screenshotCount: (await screenshots(of: meetingID)).count))
        } else if chats(of: meetingID).isEmpty { await newChat(for: meetingID) }
    }

    // MARK: Chats

    var defaultTool: CLIAgentTool? {
        if preferences.provider == .codex, tools[.codex] != nil { return .codex }
        if preferences.provider == .claudeCode, tools[.claudeCode] != nil { return .claudeCode }
        return availableTools.first
    }

    func defaultModel(for tool: CLIAgentTool) -> String {
        let saved = tool == .claudeCode ? preferences.claudeCodeModelID : preferences.codexModelID
        return AgentModelCatalog.resolvedModel(for: tool, saved: saved, codex: codexModels)
    }

    func newChat(for meetingID: UUID) async {
        guard let tool = defaultTool else { return }
        await loadChats(for: meetingID)
        var chat = AgentChat(meetingID: meetingID, tool: tool, model: defaultModel(for: tool))
        let folder = await dependencies.meetingFolder(meetingID)
        let count = MeetingScreenshotStore.load(from: folder).count
        let shared = count > 0 ? "Shared meeting.md and \(count) screenshot\(count == 1 ? "" : "s")" : "Shared meeting.md"
        chat.messages.append(AgentChatMessage(role: .context, text: shared))
        chats[meetingID, default: []].append(chat)
        selectedMeetingID = meetingID
        selectedChats[meetingID] = chat.id
        persist(chat)
        startTurn(chatID: chat.id, meetingID: meetingID, prompt: AgentChatTurn.opening(screenshotCount: count))
    }

    func send(in chatID: UUID) {
        guard let meetingID = meeting(of: chatID), !running.contains(chatID) else { return }
        let text = (drafts[chatID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = draftAttachments[chatID] ?? []
        guard !text.isEmpty || !attachments.isEmpty else { return }
        drafts[chatID] = ""
        draftAttachments[chatID] = []
        mutate(chatID) { chat in
            if chat.title == AgentChat.untitled { chat.title = AgentChat.title(for: text.isEmpty ? "Screenshots" : text) }
            chat.messages.append(AgentChatMessage(role: .user, text: text, attachments: attachments))
        }
        startTurn(chatID: chatID, meetingID: meetingID, prompt: Self.prompt(text, attachments: attachments),
                  attachments: attachments)
    }

    func stop(_ chatID: UUID) {
        tasks[chatID]?.cancel()
    }

    func delete(_ chat: AgentChat) {
        stop(chat.id)
        drafts[chat.id] = nil
        draftAttachments[chat.id] = nil
        chats[chat.meetingID]?.removeAll { $0.id == chat.id }
        if selectedChats[chat.meetingID] == chat.id { selectedChats[chat.meetingID] = chats[chat.meetingID]?.last?.id }
        let store = dependencies.store
        Task { try? await store.delete(chat) }
    }

    /// The tool can change until a session exists; the model any time (it applies from the
    /// next message).
    func canChangeTool(_ chat: AgentChat) -> Bool { chat.sessionID == nil && !running.contains(chat.id) }

    func setTool(_ tool: CLIAgentTool, for chatID: UUID) {
        mutate(chatID) { chat in
            guard chat.sessionID == nil, chat.tool != tool else { return }
            chat.tool = tool
            chat.model = defaultModel(for: tool)
        }
        if let chat = chat(chatID) { persist(chat) }
    }

    func setModel(_ model: String, for chatID: UUID) {
        mutate(chatID) { $0.model = model }
        if let chat = chat(chatID) { persist(chat) }
    }

    func folder(of meetingID: UUID) async -> URL { await dependencies.meetingFolder(meetingID) }

    func transcription(of meetingID: UUID) async -> StoredTranscription? {
        if let cached = transcriptions[meetingID] { return cached }
        let loaded = await dependencies.loadTranscription(meetingID)
        if let loaded { transcriptions[meetingID] = loaded }
        return loaded
    }

    /// "Ask" on a screenshot: it goes with the open chat's next message.
    func askAbout(screenshot fileName: String, at offset: TimeInterval) {
        guard let chatID = selectedChatID else { return }
        attach(fileName, to: chatID)
    }

    func attach(_ fileName: String, to chatID: UUID) {
        var list = draftAttachments[chatID] ?? []
        if !list.contains(fileName) { list.append(fileName) }
        draftAttachments[chatID] = list
    }

    func detach(_ fileName: String, from chatID: UUID) {
        draftAttachments[chatID]?.removeAll { $0 == fileName }
    }

    /// The meeting's screenshot files with their times, oldest first.
    func screenshots(of meetingID: UUID) async -> [(name: String, offset: TimeInterval)] {
        let folder = await dependencies.meetingFolder(meetingID)
        return MeetingScreenshotStore.load(from: folder).flatMap { shot in shot.fileNames.map { ($0, shot.offset) } }
    }

    /// The prompt for a message with screenshots: they're named so the agent opens them.
    nonisolated static func prompt(_ text: String, attachments: [String]) -> String {
        guard !attachments.isEmpty else { return text }
        let files = attachments.map { "screenshots/\($0)" }.joined(separator: ", ")
        let body = text.isEmpty ? "Look at these screenshots." : text
        return body + "\n\n(Attached screenshot\(attachments.count == 1 ? "" : "s"): \(files). Open and look at \(attachments.count == 1 ? "it" : "them").)"
    }
    func openInTerminal(_ chat: AgentChat) { dependencies.openInTerminal(chat) }
    func revealFolder(_ meetingID: UUID) { dependencies.revealFolder(meetingID) }

    // MARK: Turns

    private func startTurn(chatID: UUID, meetingID: UUID, prompt: String, attachments: [String] = []) {
        guard let chat = chat(chatID) else { return }
        guard let executable = tools[chat.tool] else {
            mutate(chatID) { $0.messages.append(AgentChatMessage(role: .error, text: "\(chat.tool.displayName) isn’t installed on this Mac.")) }
            return
        }
        let assistant = AgentChatMessage(role: .assistant, text: "")
        mutate(chatID) { $0.messages.append(assistant) }
        running.insert(chatID)
        let runner = dependencies.runner
        let folderFor = dependencies.meetingFolder
        tasks[chatID] = Task { [weak self] in
            let folder = await folderFor(meetingID)
            let resumes = chat.sessionID != nil
            var images: [URL] = []
            if chat.tool == .codex {
                let shots = folder.appending(path: MeetingScreenshotStore.folderName)
                if !resumes {
                    images = MeetingScreenshotStore.load(from: folder).flatMap { shot in shot.fileNames.map { shots.appending(path: $0) } }
                    images = Array(images.prefix(12))
                } else {
                    images = attachments.map { shots.appending(path: $0) }
                }
            }
            let turn = AgentChatTurn(
                tool: chat.tool, model: chat.model,
                sessionID: chat.sessionID ?? (chat.tool == .claudeCode ? UUID().uuidString.lowercased() : nil),
                resumes: resumes, meetingFolder: folder, prompt: prompt, images: images
            )
            for await event in runner.run(turn, executable: executable) {
                guard let self else { return }
                self.apply(event, to: chatID, message: assistant.id)
            }
            guard let self else { return }
            self.finishTurn(chatID: chatID, message: assistant.id, cancelled: Task.isCancelled)
        }
    }

    private func apply(_ event: AgentChatEvent, to chatID: UUID, message: UUID) {
        mutate(chatID) { chat in
            guard let index = chat.messages.firstIndex(where: { $0.id == message }) else { return }
            switch event {
            case .session(let id):
                chat.sessionID = id
            case .text(let text):
                chat.messages[index].text += text
            case .textBreak:
                if !chat.messages[index].text.isEmpty, !chat.messages[index].text.hasSuffix("\n\n") {
                    chat.messages[index].text += "\n\n"
                }
            case .step(let step):
                if chat.messages[index].steps.last != step { chat.messages[index].steps.append(step) }
            case .failed(let reason):
                chat.messages.append(AgentChatMessage(role: .error, text: reason))
            }
        }
    }

    private func finishTurn(chatID: UUID, message: UUID, cancelled: Bool) {
        running.remove(chatID)
        tasks[chatID] = nil
        mutate(chatID) { chat in
            guard let index = chat.messages.firstIndex(where: { $0.id == message }) else { return }
            chat.messages[index].text = chat.messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if cancelled { chat.messages.append(AgentChatMessage(role: .context, text: "Stopped")) }
            if chat.messages[index].text.isEmpty, chat.messages[index].steps.isEmpty { chat.messages.remove(at: index) }
        }
        if let chat = chat(chatID) { persist(chat) }
    }

    // MARK: Helpers

    private func meeting(of chatID: UUID) -> UUID? {
        chats.first { $0.value.contains { $0.id == chatID } }?.key
    }

    private func chat(_ chatID: UUID) -> AgentChat? {
        guard let meeting = meeting(of: chatID) else { return nil }
        return chats[meeting]?.first { $0.id == chatID }
    }

    private func mutate(_ chatID: UUID, _ change: (inout AgentChat) -> Void) {
        guard let meeting = meeting(of: chatID),
              let index = chats[meeting]?.firstIndex(where: { $0.id == chatID }) else { return }
        var chat = chats[meeting]![index]
        change(&chat)
        chat.updatedAt = Date()
        chats[meeting]![index] = chat
    }

    private var lastSave: Task<Void, Never>?

    /// Saves in order, so an older snapshot never lands after a newer one.
    private func persist(_ chat: AgentChat) {
        let store = dependencies.store
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            try? await store.save(chat)
        }
    }
}
