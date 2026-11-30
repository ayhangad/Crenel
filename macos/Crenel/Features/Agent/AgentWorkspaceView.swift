import AppKit
import SwiftUI

// MARK: - Window

final class AgentWindowController: NSWindowController, NSWindowDelegate {
    let model: AgentWorkspaceModel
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
        let hosting = NSHostingView(rootView: AgentWorkspaceView(model: model).environmentObject(appState))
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
        window?.presentAsRegularAppWindow()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.returnToAccessoryIfNoWindows(closing: window)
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

/// The Agent window: meetings and their chats on the left; the open chat's tabs, model and
/// conversation on the right.
struct AgentWorkspaceView: View {
    @ObservedObject var model: AgentWorkspaceModel
    @EnvironmentObject private var appState: AppState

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
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.preview)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HudIcon(.spark, size: 14, solid: true).foregroundStyle(Hud.Ink.mark)
                Text("Agent").hudTrimmed(.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 46)
            .padding(.bottom, 18)

            Text("Meetings · \(meetings.count)").hudTrimmed(.section)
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
                HStack(spacing: 10) {
                    HudIcon(isSelected ? .chevronDown : .chevronRight, size: 11).foregroundStyle(Hud.Ink.ink3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: meeting.title).hud(.body, isSelected ? Hud.Ink.ink1 : Hud.Ink.ink2).lineLimit(1)
                        Text(verbatim: Self.date(meeting.startedAt)).hud(.micro, Hud.Ink.ink3).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    let count = model.chats(of: meeting.id).count
                    if count > 0 { Text(verbatim: "\(count)").hud(.micro, Hud.Ink.ink3) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Hud.Ink.quiet : (hovering ? Hud.Ink.hover : .clear)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }

            if isSelected {
                ForEach(model.chats(of: meeting.id).reversed()) { chat in
                    AgentChatRow(model: model, chat: chat)
                }
                Button {
                    Task { await model.newChat(for: meeting.id) }
                } label: {
                    HStack(spacing: 8) {
                        HudIcon(.plus, size: 11)
                        Text("New chat").hud(.meta, Hud.Ink.ink3)
                    }
                    .foregroundStyle(Hud.Ink.ink3)
                    .padding(.leading, 30)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.availableTools.isEmpty)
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

    private var isSelected: Bool { model.selectedChatID == chat.id }

    var body: some View {
        Button {
            model.selectedChatID = chat.id
        } label: {
            HStack(spacing: 8) {
                if model.running.contains(chat.id) {
                    HudLamp(.teal, loop: .pulse).frame(width: 11)
                } else {
                    HudIcon(.transcript, size: 11).foregroundStyle(isSelected ? Hud.Ink.ink2 : Hud.Ink.ink4)
                }
                Text(verbatim: chat.title).hud(.meta, isSelected ? Hud.Ink.ink1 : Hud.Ink.ink2).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 30)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Hud.Ink.selected : (hovering ? Hud.Ink.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Delete chat", role: .destructive) { model.delete(chat) }
        }
    }
}

// MARK: - Meeting pane

private struct AgentMeetingPane: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meeting: StoredMeeting
    @State private var folder: URL?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                AgentTabBar(model: model, meetingID: meeting.id)
                Rectangle().fill(Hud.Layer.ring).frame(height: 1)
                if let chat = model.selectedChat {
                    AgentConversation(model: model, chat: chat, folder: folder)
                } else {
                    AgentEmptyState(glyph: .spark, title: "Ask about this meeting",
                                    message: "Start a chat: the agent reads the transcript and screenshots first.") {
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
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.showsTranscript)
        .task(id: meeting.id) { folder = await model.folder(of: meeting.id) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: meeting.title).hudTrimmed(.hero).truncationMode(.tail)
                HStack(spacing: 6) {
                    HudChip(AgentMeetingRow.date(meeting.startedAt), style: .tag) { HudIcon(.calendar, size: 11) }
                    HudChip(DesktopFormat.minutes(meeting.duration), style: .tag) { HudIcon(.clock, size: 11) }
                    if let count = meeting.screenshots?.count, count > 0 {
                        HudChip("\(count) screenshot\(count == 1 ? "" : "s")", style: .tag) { HudIcon(.screenshot, size: 11) }
                    }
                }
            }
            Spacer(minLength: 12)
            HudIconButton(.transcript, framed: true, small: true, isOn: model.showsTranscript,
                          help: model.showsTranscript ? "Hide transcript" : "Show transcript") {
                model.showsTranscript.toggle()
            }
            if let chat = model.selectedChat {
                AgentModelPicker(model: model, chat: chat)
                Menu {
                    Button("Open in Terminal") { model.openInTerminal(chat) }
                    Button("Show meeting folder") { model.revealFolder(meeting.id) }
                    Divider()
                    Button("Delete chat", role: .destructive) { model.delete(chat) }
                } label: {
                    HudIcon(.more, size: 14)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(HudButtonStyle(kind: .iconFramed, size: .small))
                .fixedSize()
                .help("More")
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .padding(.bottom, 16)
    }
}

private struct AgentModelPicker: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat

    var body: some View {
        HStack(spacing: 6) {
            if model.canChangeTool(chat), model.availableTools.count > 1 {
                HudSelect(selection: Binding(get: { chat.tool }, set: { model.setTool($0, for: chat.id) }),
                          options: model.availableTools.map { ($0, $0.displayName) })
                    .accessibilityLabel("Agent")
            } else {
                Text(verbatim: chat.tool.displayName).hud(.label, Hud.Ink.ink3)
                    .padding(.horizontal, 4)
            }
            let options = model.modelOptions(for: chat.tool)
            if options.isEmpty {
                Text(verbatim: chat.model).hud(.label, Hud.Ink.ink2)
            } else {
                HudSelect(selection: Binding(get: { chat.model }, set: { model.setModel($0, for: chat.id) }),
                          options: Self.withCurrent(options, chat.model).map { ($0.id, $0.title) })
                    .help("Model for the next message")
                    .accessibilityLabel("Model")
            }
        }
    }

    /// A model saved in an older chat stays listed even after it left the catalog.
    static func withCurrent(_ options: [AgentModelOption], _ current: String) -> [AgentModelOption] {
        options.contains { $0.id == current } || current.isEmpty ? options : options + [AgentModelOption(id: current, title: current)]
    }
}

private struct AgentTabBar: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meetingID: UUID

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(model.chats(of: meetingID)) { chat in
                    AgentTab(model: model, chat: chat)
                }
                Button {
                    Task { await model.newChat(for: meetingID) }
                } label: {
                    HudIcon(.plus, size: 12).foregroundStyle(Hud.Ink.ink3).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New chat")
                .disabled(model.availableTools.isEmpty)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
    }
}

private struct AgentTab: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat
    @State private var hovering = false

    private var isSelected: Bool { model.selectedChatID == chat.id }

    var body: some View {
        Button {
            model.selectedChatID = chat.id
        } label: {
            HStack(spacing: 7) {
                if model.running.contains(chat.id) {
                    HudLamp(.teal, loop: .pulse)
                }
                Text(verbatim: chat.title).hud(.label, isSelected ? Hud.Ink.ink1 : Hud.Ink.ink3).lineLimit(1)
                    .frame(maxWidth: 180)
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Hud.Ink.selected : (hovering ? Hud.Ink.hover : .clear)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Hud.Layer.ring : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { Button("Delete chat", role: .destructive) { model.delete(chat) } }
    }
}

// MARK: - Conversation

private struct AgentConversation: View {
    @ObservedObject var model: AgentWorkspaceModel
    let chat: AgentChat
    let folder: URL?
    @FocusState private var focused: Bool

    private var isRunning: Bool { model.running.contains(chat.id) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(chat.messages) { message in
                            AgentMessageView(message: message, folder: folder,
                                             isLive: isRunning && message.id == chat.messages.last(where: { $0.role == .assistant })?.id,
                                             onOpenImage: { model.preview = $0 })
                                .id(message.id)
                        }
                        if isRunning, chat.messages.last?.role != .assistant {
                            AgentThinking().id("thinking")
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .frame(maxWidth: 760)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.automatic)
                .onChange(of: chat.messages.last?.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: chat.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            composer
        }
        .onAppear { focused = true }
    }

    private var draft: Binding<String> {
        Binding(get: { model.drafts[chat.id] ?? "" }, set: { model.drafts[chat.id] = $0 })
    }

    private var canSend: Bool {
        !isRunning && !(model.drafts[chat.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("", text: draft, prompt: Text(isRunning ? "Working…" : "Ask about this meeting").foregroundStyle(Hud.Ink.ink3),
                          axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Hud.font(13.5, .regular))
                    .foregroundStyle(Hud.Ink.ink1)
                    .lineLimit(1...8)
                    .focused($focused)
                    .onSubmit { model.send(in: chat.id) }
                    .padding(.vertical, 6)
                    .accessibilityLabel("Message")
                if isRunning {
                    sendButton(glyph: .stop, help: "Stop", enabled: true) { model.stop(chat.id) }
                } else {
                    sendButton(glyph: .arrowRight, help: "Send (↩)", enabled: canSend) { model.send(in: chat.id) }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 1, opacity: focused ? 0.07 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(white: 1, opacity: focused ? 0.12 : 0.07)))

            HStack(spacing: 6) {
                HudIcon(.shield, size: 10)
                Text("\(chat.tool.displayName) · \(AgentModelCatalog.title(of: chat.model, tool: chat.tool, codex: model.codexModels)) · reads this meeting’s files only · ⌥↩ new line")
                    .hud(.micro, Hud.Ink.ink4)
                    .lineLimit(1)
            }
            .foregroundStyle(Hud.Ink.ink4)
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 32)
        .padding(.bottom, 20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
    }

    private func sendButton(glyph: HudGlyph, help: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HudIcon(glyph, size: 13)
                .rotationEffect(glyph == .arrowRight ? .degrees(-90) : .zero)
                .foregroundStyle(enabled ? Hud.Ink.onKey : Hud.Ink.ink3)
                .frame(width: 30, height: 30)
                .background(Circle().fill(enabled ? Hud.Ink.ink1 : Color(white: 1, opacity: 0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }
}

private struct AgentMessageView: View {
    let message: AgentChatMessage
    let folder: URL?
    let isLive: Bool
    var onOpenImage: (URL) -> Void = { _ in }

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(verbatim: message.text)
                    .font(Hud.font(13.5, .regular))
                    .foregroundStyle(Hud.Ink.ink1)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 1, opacity: 0.08)))
            }
        case .assistant:
            HStack(alignment: .top, spacing: 12) {
                HudIcon(.spark, size: 13, solid: true)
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
                    }
                }
                .padding(.top, 3)
            }
        case .context:
            HStack(spacing: 8) {
                Rectangle().fill(Hud.Layer.ring).frame(height: 1)
                HudIcon(.transcript, size: 11)
                Text(verbatim: message.text).hud(.micro, Hud.Ink.ink3).fixedSize()
                Rectangle().fill(Hud.Layer.ring).frame(height: 1)
            }
            .foregroundStyle(Hud.Ink.ink3)
        case .error:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HudStatusShape(.err)
                Text(verbatim: message.text).hud(.meta, Hud.Ink.danger).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 36)
        }
    }
}

private struct AgentSteps: View {
    let steps: [String]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    HudIcon(expanded ? .chevronDown : .chevronRight, size: 10)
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
            }
        }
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
