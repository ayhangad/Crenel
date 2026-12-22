import AppKit
import SwiftUI

// MARK: - Window

@MainActor
@Observable
final class AgentWindowVisibility {
    var isVisible = false
}

final class AgentWindowController: NSWindowController, NSWindowDelegate {
    let model: AgentWorkspaceModel
    private let visibility = AgentWindowVisibility()
    static let minimumSize = NSSize(width: 1_000, height: 600)

    init(model: AgentWorkspaceModel, appState: AppState) {
        self.model = model
        let size = NSSize(width: 1_320, height: 800)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Crenel Agent"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(Hud.Layer.window)
        window.contentMinSize = Self.minimumSize
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.setFrameAutosaveName("CrenelAgentWindow")
        let root = AgentWindowHost(visibility: visibility, model: model).environmentObject(appState)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        window.contentView = hosting
        if !window.setFrameUsingName("CrenelAgentWindow") {
            window.setContentSize(size)
            window.center()
        }
        window.delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        visibility.isVisible = true
        window?.presentAsRegularAppWindow()
    }

    func windowWillClose(_ notification: Notification) {
        visibility.isVisible = false
        NSApp.returnToAccessoryIfNoWindows(closing: window)
    }
}

/// Unmounts the workspace while the window is closed so background AppState updates never redraw it.
private struct AgentWindowHost: View {
    let visibility: AgentWindowVisibility
    let model: AgentWorkspaceModel

    var body: some View {
        if visibility.isVisible {
            AgentWorkspaceView(model: model)
        } else {
            Color.clear.background(Hud.Layer.window)
        }
    }
}

extension NSApplication {
    /// Back to a menu-bar app once no Crenel window is left on screen.
    func returnToAccessoryIfNoWindows(closing: NSWindow?) {
        let others = windows.filter { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) && $0.level == .normal }
        if others.isEmpty { setActivationPolicy(.accessory) }
    }
}

// MARK: - Workspace

/// The Agent window: meetings and their chats on the left, the open chat in the middle, the
/// meeting's transcript with its screenshots on the right.
struct AgentWorkspaceView: View {
    @ObservedObject var model: AgentWorkspaceModel
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var meetings: [StoredMeeting] {
        appState.storedMeetings.filter { $0.processingStatus == .completed }
    }

    var body: some View {
        HStack(spacing: 0) {
            AgentSidebar(model: model, meetings: meetings)
                .frame(width: 264)
                .background(Hud.Layer.sidebar)
            Rectangle().fill(Hud.Layer.ring).frame(width: 1)
            main
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Hud.Layer.window)
        }
        .overlay {
            if let url = model.preview {
                AgentImagePreview(url: url) { model.preview = nil }
                    .transition(.hudFade)
            }
        }
        .animation(reduceMotion ? nil : Hud.Motion.touch, value: model.preview)
        .background(Hud.Layer.window)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .task { if !model.isLoaded { await model.load() } }
        .task(id: meetings.first?.id) {
            if model.selectedMeetingID == nil, let first = meetings.first { await model.select(meeting: first.id) }
        }
    }

    @ViewBuilder private var main: some View {
        if model.isLoaded, model.availableTools.isEmpty {
            AgentEmptyState(glyph: .warning, title: "Install Claude Code or Codex",
                            message: "The Agent runs on the coding agent you’re signed in to on this Mac.")
        } else if let meetingID = model.selectedMeetingID, let meeting = meetings.first(where: { $0.id == meetingID }) {
            AgentMeetingPane(model: model, meeting: meeting)
        } else {
            AgentEmptyState(glyph: .transcript, title: "No meeting selected",
                            message: "Meetings with a transcript show up on the left. Pick one to ask about it.")
        }
    }
}

// MARK: - Sidebar

private struct AgentSidebar: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meetings: [StoredMeeting]
    @State private var hoveringNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HudIcon(.agent, size: 14).foregroundStyle(Hud.Ink.mark)
                Text("Agent").hudTrimmed(.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 48)
            .padding(.bottom, 14)

            Button {
                guard let meeting = model.selectedMeetingID else { return }
                Task { await model.newChat(for: meeting) }
            } label: {
                HStack(spacing: 8) {
                    HudIcon(.plus, size: 12)
                    Text("New chat").hud(.label, Hud.Ink.ink1)
                    Spacer(minLength: 0)
                    Text(verbatim: "⌘N").hud(.micro, Hud.Ink.ink4)
                }
                .foregroundStyle(Hud.Ink.ink1)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(white: 1, opacity: hoveringNew ? 0.09 : 0.06)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Hud.Layer.ring))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringNew = $0 }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(model.selectedMeetingID == nil || model.availableTools.isEmpty)
            .padding(.horizontal, 10)
            .padding(.bottom, 18)

            Text("Meetings").hudTrimmed(.section)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(meetings) { meeting in
                        AgentMeetingRow(model: model, meeting: meeting)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
        }
    }
}

private struct AgentMeetingRow: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meeting: StoredMeeting
    @State private var hovering = false

    private var isSelected: Bool { model.selectedMeetingID == meeting.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                Task { await model.select(meeting: meeting.id) }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: meeting.title).hud(.body, isSelected ? Hud.Ink.ink1 : Hud.Ink.ink2).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(verbatim: Self.date(meeting.startedAt)).hud(.micro, Hud.Ink.ink3).lineLimit(1)
                        if let count = meeting.screenshots?.count, count > 0 {
                            HudIcon(.screenshot, size: 12).foregroundStyle(Hud.Ink.ink4)
                            Text(verbatim: "\(count)").hud(.micro, Hud.Ink.ink4)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Hud.Ink.quiet : (hovering ? Hud.Ink.hover : .clear)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isSelected {
                ForEach(model.chats(of: meeting.id).reversed()) { chat in
                    AgentChatRow(model: model, chat: chat)
                }
            }
        }
    }

    static func date(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))
        if calendar.isDateInToday(date) { return "Today \(time)" }
        if calendar.isDateInYesterday(date) { return "Yesterday \(time)" }
        return date.formatted(Date.FormatStyle(locale: AppLanguage.locale).weekday(.abbreviated).day().month(.abbreviated)) + " \(time)"
    }
}

private struct AgentChatRow: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat
    @State private var hovering = false
    @State private var pendingDelete = false

    private var isSelected: Bool { model.selectedChatID == chat.id }

    var body: some View {
        Button {
            model.selectedChatID = chat.id
        } label: {
            HStack(spacing: 8) {
                Group {
                    if model.running.contains(chat.id) {
                        HudLamp(.teal, loop: .pulse)
                    } else {
                        Capsule().fill(isSelected ? Hud.Ink.ink2 : Hud.Ink.ink5).frame(width: 2, height: 12)
                    }
                }
                .frame(width: 10)
                Text(verbatim: chat.title).hud(.meta, isSelected ? Hud.Ink.ink1 : Hud.Ink.ink2).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Hud.Ink.selected : (hovering ? Hud.Ink.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("Open in Terminal") { model.openInTerminal(chat) }
            Divider()
            Button("Delete chat", role: .destructive) { pendingDelete = true }
        }
        .alert("Delete chat?", isPresented: $pendingDelete) {
            Button("Delete", role: .destructive) { model.delete(chat) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("“\(chat.title)” will be deleted permanently.")
        }
    }
}

// MARK: - Meeting pane

private struct AgentMeetingPane: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meeting: StoredMeeting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var folder: URL?
    @State private var chatPendingDeletion: AgentChat?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar
                Rectangle().fill(Hud.Layer.ring).frame(height: 1)
                if let chat = model.selectedChat {
                    AgentConversation(model: model, chat: chat, meeting: meeting, folder: folder)
                } else {
                    AgentEmptyState(glyph: .agent, title: "Ask about this meeting",
                                    message: "The agent reads the transcript and screenshots first, then asks what you need.") {
                        HudButton("New chat", glyph: .plus, kind: .primary) { Task { await model.newChat(for: meeting.id) } }
                            .disabled(model.availableTools.isEmpty)
                    }
                }
            }
            if model.showsTranscript {
                Rectangle().fill(Hud.Layer.ring).frame(width: 1)
                AgentTranscriptPanel(model: model, meeting: meeting, folder: folder)
                    .frame(width: 330)
                    .background(Hud.Layer.sheet)
                    .transition(.hudFade)
            }
        }
        .animation(reduceMotion ? nil : Hud.Motion.move, value: model.showsTranscript)
        .task(id: meeting.id) { folder = await model.folder(of: meeting.id) }
        .alert(
            "Delete chat?",
            isPresented: Binding(get: { chatPendingDeletion != nil }, set: { if !$0 { chatPendingDeletion = nil } }),
            presenting: chatPendingDeletion
        ) { chat in
            Button("Delete", role: .destructive) { model.delete(chat) }
            Button("Cancel", role: .cancel) {}
        } message: { chat in
            Text("“\(chat.title)” will be deleted permanently.")
        }
    }

    /// One line: the chat's name (its menu), the meeting it's about, the transcript switch.
    private var topBar: some View {
        HStack(spacing: 10) {
            if let chat = model.selectedChat {
                Menu {
                    Button("New chat") { Task { await model.newChat(for: meeting.id) } }
                    Button("Open in Terminal") { model.openInTerminal(chat) }
                    Button("Show meeting folder") { model.revealFolder(meeting.id) }
                    Divider()
                    Button("Delete chat", role: .destructive) { chatPendingDeletion = chat }
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: chat.title).hud(.label, Hud.Ink.ink1).lineLimit(1)
                        HudIcon(.chevronDown, size: 12).foregroundStyle(Hud.Ink.ink3)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .fixedSize()
            }
            Text(verbatim: meeting.title).hud(.meta, Hud.Ink.ink3).lineLimit(1)
            Spacer(minLength: 12)
            HudIconButton(.transcript, small: true, isOn: model.showsTranscript,
                          help: model.showsTranscript ? "Hide transcript" : "Show transcript") {
                model.showsTranscript.toggle()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .frame(height: 52)
    }
}

// MARK: - Conversation

struct DriveChat: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meeting: StoredMeeting
    /// nil inside a page with its own way back.
    var close: (() -> Void)?
    @State private var folder: URL?
    @State private var deleting: AgentChat?
    @Environment(\.hudRelief) private var inNotch

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(model.chats(of: meeting.id).reversed()) { chat in
                        Button(chat.title) { model.choose(chat) }
                    }
                } label: {
                    HStack {
                        Text(model.currentChat(for: meeting.id)?.title ?? "New chat").hud(.label).lineLimit(1)
                        HudIcon(.chevronDown, size: 12)
                    }
                }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
                Spacer(minLength: 0)
                HudIconButton(.plus, help: "New chat") {
                    Task { await model.prepareComposer(for: meeting.id, fresh: true) }
                }
                Menu {
                    Button("Show meeting folder") { model.revealFolder(meeting.id) }
                    if let chat = model.currentChat(for: meeting.id) {
                        Button("Open in Terminal") { model.openInTerminal(chat) }
                        Button("Delete chat", role: .destructive) { deleting = chat }
                    }
                } label: { HudIcon(.more) }
                    .menuStyle(.button).menuIndicator(.hidden).buttonStyle(HudButtonStyle(kind: .icon))
                if let close { HudIconButton(.close, help: "Close chat", action: close) }
            }.padding(.horizontal, 14).frame(height: 52)
            if inNotch, let chat = deleting {
                HudConfirm(question: String(localized: "Delete this chat permanently?"), action: "Delete") { deleting = nil } onConfirm: {
                    deleting = nil
                    model.delete(chat)
                    Task { await model.prepareComposer(for: meeting.id) }
                }
                .padding(.horizontal, 14).padding(.bottom, 10).transition(.hudFade)
            }
            if let chat = model.currentChat(for: meeting.id) {
                AgentConversation(model: model, chat: chat, meeting: meeting, folder: folder)
                    .id(chat.id)
            } else if model.isLoaded && model.availableTools.isEmpty {
                AgentEmptyState(glyph: .agent, title: "Install Claude Code or Codex",
                                message: "Sign in to one of these tools on this Mac to ask about this meeting.")
            } else { Spacer(); HudSpinner(); Spacer() }
        }
        .hudMove(deleting?.id)
        .background(Hud.Layer.sheet)
        .task(id: meeting.id) {
            folder = await model.folder(of: meeting.id)
            await model.prepareComposer(for: meeting.id)
        }
        .overlay {
            if let folder, let url = model.preview,
               url.standardizedFileURL == AgentImageCache.screenshotURL(url.lastPathComponent, in: folder).standardizedFileURL {
                AgentImagePreview(url: url) { model.preview = nil }
            }
        }
        .alert("Delete chat?", isPresented: Binding(get: { deleting != nil && !inNotch }, set: { if !$0 { deleting = nil } }), presenting: deleting) { chat in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                model.delete(chat)
                Task { await model.prepareComposer(for: meeting.id) }
            }
        }
    }
}

private struct AgentConversation: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat
    let meeting: StoredMeeting
    let folder: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isRunning: Bool { model.running.contains(chat.id) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(chat.messages) { message in
                            AgentMessageView(
                                message: message, meeting: meeting, folder: folder,
                                isLive: isRunning && message.id == chat.messages.last(where: { $0.role == .assistant })?.id,
                                onOpenImage: { model.preview = $0 }
                            )
                            .id(message.id)
                        }
                        if isRunning, chat.messages.last?.role != .assistant {
                            AgentThinking().id("thinking")
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.automatic)
                .overlay {
                    if chat.messages.isEmpty {
                        // Gives way when an open list leaves it no room.
                        ViewThatFits(in: .vertical) {
                            HudIcon(.agent, size: 34).foregroundStyle(Hud.Ink.ink3.opacity(0.25)).padding(8)
                            Color.clear.frame(height: 0)
                        }
                    }
                }
                .onChange(of: chat.messages.last?.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: chat.messages.count) { _, _ in
                    if reduceMotion {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    } else {
                        withAnimation(Hud.Motion.move) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            AgentComposer(model: model, chat: chat, meeting: meeting, folder: folder)
        }
    }
}

/// The message box: attached screenshots on top, the text, and one line of controls under
/// it — screenshots on the left; the model and send on the right.
private struct AgentComposer: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat
    let meeting: StoredMeeting
    let folder: URL?
    @FocusState private var focused: Bool
    private var draft: String { model.drafts[chat.id] ?? "" }
    @State private var showsScreenshots = false
    @State private var showsModels = false
    /// In the notch the lists open inside the message box.
    @Environment(\.hudRelief) private var inNotch

    private var isRunning: Bool { model.running.contains(chat.id) }
    private var attachments: [String] { model.draftAttachments[chat.id] ?? [] }

    private var canSend: Bool {
        !isRunning && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private func sendCurrent() {
        model.send(in: chat.id)
    }

    var body: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                if inNotch, showsModels { modelMenu.transition(.hudFade) }
                if inNotch, showsScreenshots {
                    AgentScreenshotPicker(model: model, chatID: chat.id, meetingID: meeting.id, folder: folder).transition(.hudFade)
                }
                if !attachments.isEmpty, let folder {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(attachments, id: \.self) { name in
                                AgentAttachmentTile(url: AgentImageCache.screenshotURL(name, in: folder),
                                                    onOpen: { model.preview = AgentImageCache.screenshotURL(name, in: folder) },
                                                    onRemove: { model.detach(name, from: chat.id) })
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                TextField("", text: Binding(get: { draft }, set: { model.drafts[chat.id] = $0 }),
                          prompt: Text(isRunning ? "Working…" : "Ask about this meeting").foregroundStyle(Hud.Ink.ink3),
                          axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Hud.font(13.5, .regular))
                    .foregroundStyle(Hud.Ink.ink1)
                    .lineLimit(1...8)
                    .focused($focused)
                    .onSubmit(sendCurrent)
                    .accessibilityLabel("Message")

                HStack(spacing: 6) {
                    Button { showsScreenshots.toggle(); showsModels = false } label: {
                        HStack(spacing: 6) {
                            HudIcon(.screenshot, size: 14)
                            if let count = meeting.screenshots?.count, count > 0 {
                                Text(verbatim: "\(count)").hud(.micro, Hud.Ink.ink3)
                            }
                        }
                        .foregroundStyle(Hud.Ink.ink2)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(Capsule().fill(Color(white: 1, opacity: showsScreenshots ? 0.1 : 0.0)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Attach a screenshot from this meeting")
                    .disabled((meeting.screenshots ?? []).isEmpty)
                    .popover(isPresented: Binding(get: { showsScreenshots && !inNotch }, set: { showsScreenshots = $0 }), arrowEdge: .bottom) {
                        AgentScreenshotPicker(model: model, chatID: chat.id, meetingID: meeting.id, folder: folder)
                    }

                    Spacer(minLength: 8)

                    AgentModelPill(tool: chat.tool,
                                   title: AgentModelCatalog.title(of: chat.model, tool: chat.tool, codex: model.codexModels),
                                   isOpen: showsModels) { showsModels.toggle(); showsScreenshots = false }
                        .popover(isPresented: Binding(get: { showsModels && !inNotch }, set: { showsModels = $0 }), arrowEdge: .bottom) { modelMenu }

                    if isRunning {
                        sendButton(glyph: .stop, help: "Stop", enabled: true) { model.stop(chat.id) }
                    } else {
                        sendButton(glyph: .arrowRight, help: "Send (↩)", enabled: canSend, action: sendCurrent)
                    }
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(focused ? Hud.Ink.hover : Hud.Ink.field))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(white: 1, opacity: focused ? 0.13 : 0.08)))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .hudMove(showsModels)
            .hudMove(showsScreenshots)
            .hudMove(attachments)
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 14)
        .padding(.bottom, 18)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)

    }

    private var modelMenu: some View {
        AgentModelMenu(
            tools: model.availableTools,
            tool: chat.tool,
            canChangeTool: model.canChangeTool(chat),
            models: model.modelOptions(for: chat.tool),
            selected: chat.model,
            onTool: { model.setTool($0, for: chat.id) },
            onModel: { model.setModel($0, for: chat.id); showsModels = false }
        )
    }

    private func sendButton(glyph: HudGlyph, help: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HudIcon(glyph, size: 12)
                .rotationEffect(glyph == .arrowRight ? .degrees(-90) : .zero)
                .foregroundStyle(enabled ? Hud.Ink.onKey : Hud.Ink.ink3)
                .frame(width: 28, height: 28)
                .background(Circle().fill(enabled ? Hud.Ink.ink1 : Color(white: 1, opacity: 0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }
}

// MARK: - Model picker

/// The model in the message box: "Sonnet ⌄", with the tool it runs on in small.
struct AgentModelPill: View {
    let tool: CLIAgentTool
    let title: String
    var isOpen = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(verbatim: title).hud(.label, Hud.Ink.ink1).lineLimit(1)
                Text(verbatim: tool.displayName).hud(.micro, Hud.Ink.ink3).lineLimit(1)
                HudIcon(.chevronDown, size: 12).foregroundStyle(Hud.Ink.ink3)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(Color(white: 1, opacity: isOpen ? 0.1 : (hovering ? 0.07 : 0))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Model")
        .accessibilityLabel("Model: \(title), \(tool.displayName)")
    }
}

/// The model list: the agent on top (while it can still change), then each model with what
/// it's good at, the chosen one ticked.
struct AgentModelMenu: View {
    var tools: [CLIAgentTool]
    var tool: CLIAgentTool
    var canChangeTool: Bool
    var models: [AgentModelOption]
    var selected: String
    var onTool: (CLIAgentTool) -> Void = { _ in }
    let onModel: (String) -> Void
    @Environment(\.hudRelief) private var inNotch

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if tools.count > 1 {
                HStack(spacing: 4) {
                    ForEach(tools, id: \.self) { option in
                        Button { onTool(option) } label: {
                            Text(verbatim: option.displayName)
                                .hud(.label, option == tool ? Hud.Ink.ink1 : Hud.Ink.ink3)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(option == tool ? Color(white: 1, opacity: 0.1) : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canChangeTool && option != tool)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 1, opacity: 0.05)))
                .padding(8)
                if !canChangeTool {
                    Text("This chat stays on \(tool.displayName). Start a new chat to switch.")
                        .hud(.micro, Hud.Ink.ink3)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                Rectangle().fill(Hud.Layer.ring).frame(height: 1)
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(models) { option in
                        AgentModelRow(option: option, isSelected: option.id == selected) { onModel(option.id) }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: inNotch ? 150 : 340)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: inNotch ? nil : 300)
        .background(inNotch ? .clear : Hud.Layer.sheet)
        .preferredColorScheme(.dark)
    }
}

private struct AgentModelRow: View {
    let option: AgentModelOption
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: option.title).hud(.body, Hud.Ink.ink1)
                    if let detail = option.detail {
                        Text(verbatim: detail).hud(.micro, Hud.Ink.ink3).lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    HudIcon(.check, size: 12).foregroundStyle(Hud.Ink.ink1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Hud.Ink.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The meeting's screenshots to attach: a grid, each with its time.
private struct AgentScreenshotPicker: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chatID: UUID
    let meetingID: UUID
    let folder: URL?
    @State private var shots: [(name: String, offset: TimeInterval)] = []
    @Environment(\.hudRelief) private var inNotch

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Attach a screenshot").hud(.label, Hud.Ink.ink2)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                    ForEach(shots, id: \.name) { shot in
                        let attached = (model.draftAttachments[chatID] ?? []).contains(shot.name)
                        Button {
                            if attached { model.detach(shot.name, from: chatID) } else { model.attach(shot.name, to: chatID) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                if let folder {
                                    AgentThumbnailImage(url: AgentImageCache.screenshotURL(shot.name, in: folder))
                                        .frame(width: 120, height: 75)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(attached ? Hud.Ink.ok : Hud.Layer.ring, lineWidth: attached ? 2 : 1))
                                }
                                Text(verbatim: TranscriptTextFormatter.timestamp(shot.offset)).hud(.micro, attached ? Hud.Ink.ok : Hud.Ink.ink3)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: inNotch ? 130 : 280)
        }
        .padding(inNotch ? 0 : 12)
        .frame(width: inNotch ? nil : 280)
        .background(inNotch ? .clear : Hud.Layer.sheet)
        .preferredColorScheme(.dark)
        .task { shots = await model.screenshots(of: meetingID) }
    }
}

// MARK: - Messages

private struct AgentMessageView: View {
    let message: AgentChatMessage
    let meeting: StoredMeeting
    let folder: URL?
    let isLive: Bool
    var onOpenImage: (URL) -> Void = { _ in }

    var body: some View {
        switch message.role {
        case .user:
            VStack(alignment: .trailing, spacing: 8) {
                if !message.attachments.isEmpty, let folder {
                    thumbnails(message.attachments, folder: folder, size: CGSize(width: 168, height: 105))
                }
                if !message.text.isEmpty {
                    Text(verbatim: message.text)
                        .font(Hud.font(13.5, .regular))
                        .foregroundStyle(Hud.Ink.ink1)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 1, opacity: 0.08)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 80)
        case .assistant:
            HStack(alignment: .top, spacing: 12) {
                HudIcon(.agent, size: 14)
                    .foregroundStyle(isLive ? Hud.Ink.mark : Hud.Ink.ink3)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color(white: 1, opacity: 0.05)))
                VStack(alignment: .leading, spacing: 10) {
                    if !message.steps.isEmpty {
                        AgentSteps(steps: message.steps)
                    }
                    if message.text.isEmpty, isLive {
                        AgentThinking(inline: true)
                    } else {
                        AgentMarkdownView(text: message.text, folder: folder, onOpenImage: onOpenImage)
                        let mentioned = mentionedScreenshots
                        if !mentioned.isEmpty, let folder {
                            thumbnails(mentioned, folder: folder, size: CGSize(width: 200, height: 125))
                        }
                        if !isLive, !message.text.isEmpty {
                            HStack(spacing: 6) {
                                AgentCopyChip(text: message.text, label: "Copy reply")
                            }
                        }
                    }
                }
                .padding(.top, 3)
            }
        case .context:
            if message.text == "Stopped" {
                Text("Stopped").hud(.micro, Hud.Ink.ink3).frame(maxWidth: .infinity)
            } else {
                contextCard
            }
        case .error:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HudStatusShape(.err)
                Text(verbatim: message.text).hud(.meta, Hud.Ink.danger).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 36)
        }
    }

    /// What the agent got: the notes and every screenshot, as tiles.
    private var contextCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HudIcon(.transcript, size: 12).foregroundStyle(Hud.Ink.ink3)
                Text("Shared with the agent").hud(.micro, Hud.Ink.ink3)
                Text(verbatim: "meeting.md").hud(.micro, Hud.Ink.ink2)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 1, opacity: 0.06)))
                Spacer(minLength: 0)
            }
            let names = (meeting.screenshots ?? []).flatMap(\.fileNames)
            if !names.isEmpty, let folder {
                ScrollView(.horizontal, showsIndicators: false) {
                    thumbnails(names, folder: folder, size: CGSize(width: 112, height: 70))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 1, opacity: 0.03)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Hud.Layer.ring))
    }

    /// Screenshots the answer names without showing them as images.
    private var mentionedScreenshots: [String] {
        let shown = Set(AgentMarkdownBlock.cachedParse(message.text).compactMap { block -> String? in
            if case .image(_, let path) = block { return URL(fileURLWithPath: path).lastPathComponent }
            return nil
        })
        let known = Set((meeting.screenshots ?? []).flatMap(\.fileNames))
        return AgentChatMessage.screenshotReferences(in: message.text).filter { !shown.contains($0) && known.contains($0) }
    }

    private func thumbnails(_ names: [String], folder: URL, size: CGSize) -> some View {
        HStack(spacing: 8) {
            ForEach(names, id: \.self) { name in
                let url = AgentImageCache.screenshotURL(name, in: folder)
                Button { onOpenImage(url) } label: {
                    AgentThumbnailImage(url: url)
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(white: 1, opacity: 0.08)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(AgentPressStyle())
                .help("Open large")
            }
        }
    }
}

/// A tile that lifts a little on hover and press.
struct AgentPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AgentPressBody(configuration: configuration)
    }
}

private struct AgentPressBody: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        configuration.label
            .shadow(color: .black.opacity(hovering ? 0.45 : 0), radius: 10, y: 4)
            .onHover { hovering = $0 }
            .hudTouch(hovering: hovering, pressed: configuration.isPressed, gives: true)
    }
}

private struct AgentSteps: View {
    let steps: [String]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    HudIcon(expanded ? .chevronDown : .chevronRight, size: 12)
                    Text(steps.count == 1 ? steps[0] : "\(steps.last ?? "") · \(steps.count) steps").hud(.micro, Hud.Ink.ink3)
                        .lineLimit(1)
                }
                .foregroundStyle(Hud.Ink.ink3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(steps.count == 1)
            if expanded {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    Text(verbatim: step).hud(.micro, Hud.Ink.ink4).padding(.leading, 16).lineLimit(1)
                }
                .transition(.hudFade)
            }
        }
        .hudMove(expanded)
    }
}

private struct AgentThinking: View {
    var inline = false

    var body: some View {
        HStack(spacing: 8) {
            HudSpinner()
            Text("Reading and thinking…").hud(.meta, Hud.Ink.ink3)
        }
        .padding(.leading, inline ? 0 : 36)
    }
}

private struct AgentEmptyState<Action: View>: View {
    let glyph: HudGlyph
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: 14) {
            HudIcon(glyph, size: 22).foregroundStyle(Hud.Ink.ink3)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color(white: 1, opacity: 0.05)))
            Text(title).hud(.title)
            Text(message).hud(.meta, Hud.Ink.ink3).multilineTextAlignment(.center).frame(maxWidth: 340)
            action()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension AgentEmptyState where Action == EmptyView {
    init(glyph: HudGlyph, title: LocalizedStringKey, message: LocalizedStringKey) {
        self.init(glyph: glyph, title: title, message: message) { EmptyView() }
    }
}
