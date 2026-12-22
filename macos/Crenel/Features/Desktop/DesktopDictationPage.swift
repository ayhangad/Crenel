import SwiftUI

/// Dictation: the key you hold, what it typed (copy any line), and the words it should know.
struct DesktopDictationPage: View {
    let actions: DesktopActions
    @ObservedObject var preferences: DesktopPreferencesModel
    let openSettings: (SettingsCategory) -> Void
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var crenelActions
    @State private var copiedEntry: UUID?
    @State private var showCommand = false
    @State private var addingWord = false
    @State private var newTerm = ""
    @FocusState private var termFocused: Bool

    private var trigger: DictationTriggerSettings { preferences.preferences.dictationTrigger }
    private var isToggle: Bool { trigger.mode == .toggle }

    var body: some View {
        DesktopClock { now in
            DrivePage {
                DesktopToolbar(title: "Dictation") {
                    HudIconButton(.sliders, help: "Dictation settings") { openSettings(.dictation) }
                }
                VStack(spacing: 0) {
                    Color.clear.frame(height: 1).driveRule()
                    HStack {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(preferences.preferences.dictationEnabled ? toolbarMeta : "Dictation is off").hud(.title)
                            if let problem = availabilityProblem {
                                Text(problem.message).hud(.meta, Hud.Ink.signal)
                            } else {
                                Text("\(languageTitle) · On this Mac").hud(.meta)
                            }
                        }
                        Spacer()
                        if let problem = availabilityProblem {
                            HudButton(problem.button, kind: .primary, action: problem.action)
                        } else {
                            HudButton(appState.dictationState.isListening ? "Finish" : "Try dictation", glyph: .mic, kind: .primary,
                                      action: crenelActions.dictation.toggleHandsFree)
                        }
                    }.padding(.vertical, 20).driveRule()
                }
                if preferences.preferences.agent.commandModeEnabled && preferences.preferences.dictationEnabled {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Try a voice command").hud(.title)
                        HStack {
                            HudButton("Add a task", glyph: .queue, action: crenelActions.dictation.toggleHandsFree)
                                .help("Say “Add a task” followed by the task")
                            HudButton("Shorten selected text", glyph: .ai) { showCommand.toggle() }
                                .popover(isPresented: $showCommand) {
                                    Text("Select text in its app, then use \(preferences.keyPhrase) and say “Make this shorter.”")
                                        .frame(width: 245).padding(16)
                                }
                        }
                    }
                }
                recent(now: now)
                words
            }
        }
        .task(id: copiedEntry) {
            guard copiedEntry != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copiedEntry = nil
        }
    }

    private var toolbarMeta: String {
        if !preferences.preferences.dictationEnabled { return "Off" }
        return isToggle ? "Press \(preferences.keyPhrase), speak, press again" : "Hold \(preferences.keyPhrase), speak, let go"
    }

    private var languageTitle: String {
        switch preferences.preferences.dictationLanguage {
        case .automatic: "System language"
        case .turkish: "Turkish"
        case .english: "English"
        }
    }

    private var availabilityProblem: (message: String, button: String, action: () -> Void)? {
        switch appState.dictationAvailability {
        case .ready: nil
        case .needsInputMonitoring:
            ("Input Monitoring is off, so Crenel can’t hear the key.", "Allow", crenelActions.dictation.requestInputMonitoring)
        case .disabled:
            preferences.isLoaded && !preferences.preferences.dictationEnabled
                ? ("Dictation is turned off.", "Turn on", { preferences.update { $0.dictationEnabled = true } })
                : nil
        }
    }

    // MARK: Recent

    private func recent(now: Date) -> some View {
        let shown = appState.dictationHistory.prefix(20)
        return VStack(alignment: .leading, spacing: 0) {
            Text("History").font(.system(size: 17, weight: .semibold)).padding(.bottom, 6)
            if appState.dictationHistory.isEmpty {
                HStack {
                    Text("Nothing dictated yet").hudTrimmed(.body, Hud.Ink.ink2)
                    Spacer(minLength: 0)
                }
                .hudRow(.icon)
            }
            ForEach(shown) { entry in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        let when = Calendar.current.isDate(entry.createdAt, inSameDayAs: now)
                            ? DesktopFormat.clock(entry.createdAt) : DesktopFormat.dayGroup(entry.createdAt, now: now)
                        Text("\(place(entry)) · \(when)").hud(.meta)
                        Text(entry.finalText).hud(.read).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    HudIcon(.arrowRight, size: 16).foregroundStyle(Hud.Ink.ink2)
                        .frame(width: 28, height: 28).contentShape(Rectangle()).draggable(entry.finalText)
                        .help("Drag text to insert it in an app").accessibilityLabel("Drag to insert")
                    HudIconButton(copiedEntry == entry.id ? .check : .copy, help: "Copy") {
                        actions.copyText(entry.finalText)
                        copiedEntry = entry.id
                    }
                }.padding(.vertical, 14).driveRule(entry.id != shown.last?.id)
            }
        }
    }

    /// Where the words went: the app they were typed into, or the clipboard.
    private func place(_ entry: DictationHistoryEntry) -> String {
        switch entry.delivery {
        case .none: "Copied"
        case .taskCreated: "Tasks"
        default: entry.appName ?? "Typed"
        }
    }

    // MARK: Words to know

    private var words: some View {
        VStack(alignment: .leading, spacing: Hud.Layout.block) {
            HStack {
                Text("Personal dictionary").font(.system(size: 17, weight: .semibold))
                Spacer()
                HudButton("Add word", glyph: .plus, kind: .ghost) {
                    addingWord = true
                    termFocused = true
                }
            }
            if addingWord {
                HStack(spacing: 6) {
                    TextField("", text: $newTerm, prompt: Text(verbatim: "Crenel, SwiftUI, Ayhan").foregroundStyle(Hud.Ink.ink3))
                        .textFieldStyle(.plain)
                        .hud(.body)
                        .focused($termFocused)
                        .onSubmit(addTerm)
                        .hudField(isFocused: termFocused)
                        .accessibilityLabel("New word")
                    Button(action: addTerm) { HudIcon(.plus, size: 12) }
                        .buttonStyle(HudButtonStyle(kind: .iconFramed, size: .small))
                        .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Add")
                        .accessibilityLabel("Add word")
                }
                .transition(.hudFade)
            }
            if !preferences.preferences.dictationVocabulary.isEmpty {
                DesktopFlow(spacing: 6) {
                    ForEach(preferences.preferences.dictationVocabulary, id: \.self) { term in
                        Button {
                            preferences.update { $0.dictationVocabulary.removeAll { $0 == term } }
                        } label: {
                            DesktopWordChip(term: term)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                        .accessibilityLabel(Text(verbatim: "Remove \(term)"))
                    }
                }
            }
        }
        .hudMove(addingWord)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func addTerm() {
        let terms = newTerm
            .split(separator: ",")
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return }
        preferences.update { preferences in
            for term in terms where !preferences.dictationVocabulary.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) {
                preferences.dictationVocabulary.append(term)
            }
        }
        newTerm = ""
        addingWord = false
    }
}

/// A word chip (`.dchip`): the term and a small × that removes it.
private struct DesktopWordChip: View {
    let term: String
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: term).hud(.meta, Hud.Ink.ink2)
            HudIcon(.close, size: 10).foregroundStyle(isHovering ? Hud.Ink.ink2 : Hud.Ink.ink4)
        }
        .lineLimit(1)
        .padding(.leading, 8)
        .padding(.trailing, 8)
        .frame(height: 22)
        .background(Capsule().fill(Color(white: 1, opacity: isHovering ? 0.09 : 0.06)))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(Hud.Motion.touch, value: isHovering)
    }
}

/// Wrapping rows of chips.
struct DesktopFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for (subview, origin) in zip(subviews, rows.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxWidth = max(maxWidth, x - spacing)
        }
        return (origins, maxWidth, y + rowHeight)
    }
}
