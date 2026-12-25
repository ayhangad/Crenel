import AppKit
import SwiftUI

// Rows added with the Drive v2 design: permissions, the notes folder, the dictation trial
// and access for outside agents.

/// Every permission with where it stands and the one step that changes it.
struct SettingsPermissions: View {
    @Environment(\.crenelActions) private var actions
    @State private var grants: [SetupCapability: SetupGrant] = [:]

    static let listed: [SetupCapability] = [
        .calendar, .reminders, .microphone, .systemAudio, .screenRecording, .accessibility, .inputMonitoring
    ]

    var body: some View {
        SettingsGroup("Permissions") {
            ForEach(Self.listed) { capability in
                SettingsRow(glyph: glyph(capability), title: LocalizedStringKey(capability.title),
                            detail: Text(LocalizedStringKey(capability.detail))) {
                    switch grants[capability] ?? .notAsked {
                    case .granted: HudStatusWord(.ok, "Allowed")
                    case .notAsked:
                        HudStatusWord(.dim, "Not asked")
                        HudButton("Allow", size: .small) { request(capability) }
                            .accessibilityLabel("Allow \(capability.title)")
                    case .blocked:
                        HudStatusWord(.off(), "Off")
                        HudButton("Open Settings", size: .small) { request(capability) }
                            .accessibilityLabel("Open Settings for \(capability.title)")
                    }
                }
            }
        }
        .task {
            // A switch in System Settings doesn't tell the app; look while this is visible.
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func request(_ capability: SetupCapability) { actions.permissions.request(capability) }

    private func refresh() {
        let next = Dictionary(uniqueKeysWithValues: Self.listed.map { capability in
            (capability, actions.permissions.isGranted(capability) ? SetupGrant.granted
                : actions.permissions.isUnasked(capability) ? .notAsked : .blocked)
        })
        if next != grants { grants = next }
    }

    private func glyph(_ capability: SetupCapability) -> HudGlyph {
        switch capability {
        case .calendar: .calendar
        case .reminders: .queue
        case .microphone: .mic
        case .notifications: .bell
        case .systemAudio: .speaker
        case .screenRecording: .screenshot
        case .accessibility: .accessibility
        case .inputMonitoring: .keyboard
        }
    }
}

/// Settings › Data: where the Markdown copies go.
struct NotesFolderRows: View {
    @Binding var path: String?
    @Environment(\.crenelActions) private var actions
    @State private var isCopying = false
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        SettingsRow(glyph: .folder, title: "Notes folder", detail: detail) {
            if path != nil {
                HudButton("Stop", size: .small) { path = nil; message = nil }
                    .accessibilityLabel("Stop copying notes")
            }
            HudButton(path == nil ? "Choose…" : "Change…", size: .small) { choose() }
                .accessibilityLabel("Choose notes folder")
        }
        if path != nil {
            SettingsRow(title: "Earlier notes", detail: Text("Copies the notes written before you chose this folder")) {
                if isCopying { HudSpinner() }
                HudButton("Copy existing notes", size: .small) { copy() }.disabled(isCopying)
            }
        }
        SettingsMessage(message: message, failed: failed)
    }

    private var detail: Text {
        if let path { return Text(verbatim: (path as NSString).abbreviatingWithTildeInPath) }
        return Text("Saves a Markdown copy of every note. An Obsidian vault works too")
    }

    private func choose() {
        Task {
            guard let chosen = await actions.notesFolder.choose() else { return }
            if let problem = actions.notesFolder.problem(chosen) {
                (message, failed) = (problem, true)
            } else {
                path = chosen
                message = nil
            }
        }
    }

    private func copy() {
        isCopying = true
        Task {
            let count = await actions.notesFolder.copyExisting()
            isCopying = false
            (message, failed) = (String(localized: "Notes copied: \(count)"), false)
        }
    }
}

/// Settings › Dictation: says a sentence and shows what was heard; nothing is typed.
struct DictationTrialRow: View {
    @Environment(\.crenelActions) private var actions
    @EnvironmentObject private var appState: AppState
    @State private var isRunning = false
    @State private var heard: String?
    @State private var problem: String?

    private var isListening: Bool { if case .listening = appState.dictationState { true } else { false } }

    var body: some View {
        SettingsRow(title: "Try dictation", detail: Text("Say a sentence. It appears here and is not typed anywhere")) {
            if isRunning, isListening {
                HudStatusWord(.ok, "Listening")
                HudButton("Finish", size: .small, action: actions.dictation.finishTrial)
            } else if isRunning {
                HudSpinner()
                HudButton("Cancel", size: .small, action: end)
            } else {
                HudButton("Try dictation", size: .small, action: start).disabled(appState.meetingFlow.isRecording)
            }
        }
        .onDisappear { if isRunning { end() } }
        if let heard {
            Text(verbatim: heard).hud(.read).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, SettingsLayout.textInset).hudRow(.icon)
        }
        SettingsMessage(message: problem, failed: true)
    }

    private func start() {
        heard = nil
        problem = nil
        isRunning = true
        actions.dictation.startTrial { text, failure in
            guard isRunning else { return }
            heard = text
            problem = failure
            end()
        }
    }

    private func end() {
        isRunning = false
        actions.dictation.endTrial()
    }
}

/// Settings › AI: outside agents reading meetings over MCP. Off until it is turned on.
struct AgentAccessGroup: View {
    @Binding var isOn: Bool
    @Environment(\.crenelActions) private var actions
    @State private var copied: String?
    @State private var confirmsReplacement = false

    var body: some View {
        SettingsGroup("Agent access") {
            SettingsRow(glyph: .agent, title: "MCP server",
                        detail: Text("Agents you connect can read your meetings, never change them")) {
                if isOn {
                    switch actions.agentAccess?.state ?? .off {
                    case .on: HudStatusWord(.ok, "On")
                    case .starting: HudSpinner()
                    case .failed:
                        HudStatusWord(.err, "Not running")
                        HudButton("Try again", size: .small) { actions.agentAccess?.retry() }
                    case .off: EmptyView()
                    }
                }
                SettingsToggle("MCP server", isOn: $isOn)
            }
            if isOn, let access = actions.agentAccess {
                if case .failed(let message) = access.state { SettingsMessage(message: message, failed: true) }
                if access.state == .on {
                    SettingsRow(title: "Claude Code", detail: Text("Copies one command. Paste it into Terminal")) {
                        copyButton("Copy command", id: "claude") { await access.claudeCommand() }
                    }
                    SettingsRow(title: "Other agents", detail: Text(verbatim: AgentAccess.address)) {
                        copyButton("Copy address", id: "address") { AgentAccess.address }
                        copyButton("Copy token", id: "token") { await access.token() }
                    }
                    SettingsRow(title: "New token", detail: Text("Agents connected with the old one lose access")) {
                        HudButton("Replace…", kind: .danger, size: .small) { confirmsReplacement = true }
                    }
                }
            }
        }
        .alert("Replace the access token?", isPresented: $confirmsReplacement) {
            Button("Cancel", role: .cancel) {}
            Button("Replace", role: .destructive) { Task { await actions.agentAccess?.replaceToken() } }
        } message: {
            Text("Every connected agent stops reading until you connect it again.")
        }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func copyButton(_ title: LocalizedStringKey, id: String, text: @escaping () async -> String?) -> some View {
        HudButton(copied == id ? "Copied" : title, size: .small) {
            Task {
                guard let text = await text() else { return }
                let item = NSPasteboardItem()
                item.setString(text, forType: .string)
                // Clipboard managers skip secrets marked this way.
                if id != "address" { item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([item])
                copied = id
            }
        }
    }
}
