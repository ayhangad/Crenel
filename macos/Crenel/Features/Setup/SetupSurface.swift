import SwiftUI

/// The first run in the notch. One page connects the calendar; Customize holds the rest.
struct SetupSurface: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var crenelActions
    @ObservedObject var model: SetupModel
    /// When the hero began; fixed in renders.
    @State private var heroStart = Date()
    @FocusState private var keyFocused: Bool

    init(model: SetupModel, heroStart: Date = Date()) {
        self.model = model
        _heroStart = State(initialValue: heroStart)
    }

    var body: some View {
        ZStack(alignment: .top) {
            page.id(pageID)
        }
        .hudPage(pageID)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshGrants()
        }
    }

    private var pageID: String { model.fault == nil ? model.step.rawValue : "fault" }

    @ViewBuilder private var page: some View {
        if let fault = model.fault {
            faultPage(fault)
        } else {
            switch model.step {
            case .welcome: welcome
            case .customize: customize
            case .transcription: transcription
            case .summary: summary
            case .folder: folder
            case .dictation: dictation
            case .done: done
            }
        }
    }

    // MARK: Welcome and done

    private var welcome: some View {
        NotchPage(spacing: 20) {
            hero(title: String(localized: "Welcome to Crenel"),
                 detail: model.calendarGranted
                    ? String(localized: "Your calendar is connected. Your meetings and tasks are ready in the notch.")
                    : String(localized: "Connect your calendar, see your next meeting in the notch and join with one click."))
            NotchControls {
                HudButton("Customize", glyph: .sliders, kind: .ghost) { model.open(.customize) }.padding(.leading, -12)
            } buttons: {
                if !model.calendarGranted { HudButton("Skip", kind: .ghost, action: model.finish) }
                primary(model.calendarGranted ? "Open Today" : model.calendarRefused ? "Calendar settings" : "Connect calendar")
            }
        }
    }

    private var done: some View {
        NotchPage(spacing: 20) {
            hero(title: String(localized: "Crenel is ready"),
                 detail: String(localized: "Move to the notch to see your meetings and tasks."))
            download
            NotchControls { primary("Open Today") }
        }
    }

    private func hero(title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            NotchHero(start: heroStart).padding(.horizontal, -Hud.Layout.rowPad).padding(.top, -8)
            VStack(spacing: 8) {
                Text(verbatim: title).hud(.hero).accessibilityAddTraits(.isHeader)
                Text(verbatim: detail).hud(.meta).multilineTextAlignment(.center).lineSpacing(4)
                    .frame(maxWidth: 260).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Customize

    private var customize: some View {
        NotchPage {
            NotchHeading(String(localized: "Customize"), String(localized: "You can change these later in Settings."))
            VStack(spacing: 0) {
                preference(.waveform, String(localized: "Transcription"), engineName(model.preferences.meetingProcessing.transcription), .transcription)
                preference(.ai, String(localized: "Meeting summary"), providerName(model.provider), .summary)
                preference(.folder, String(localized: "Notes folder"), folderName(model.preferences.notesFolder), .folder)
                preference(.mic, String(localized: "Dictation"),
                           model.dictationReady ? triggerName(model.preferences.dictationTrigger.trigger) : String(localized: "Try"), .dictation)
            }
            download
            footer("Open Today")
        }
    }

    private func preference(_ glyph: HudGlyph, _ title: String, _ value: String, _ step: SetupModel.Step) -> some View {
        NotchLine(glyph, title, size: .preference, action: { model.open(step) }) {
            HStack(spacing: 10) {
                Text(verbatim: value).hud(.meta).lineLimit(1)
                HudIcon(.chevronRight, size: 14).foregroundStyle(Hud.Ink.ink2)
            }
        }
        .accessibilityValue(value)
    }

    // MARK: Choices

    private var transcription: some View {
        let chosen = model.preferences.meetingProcessing.transcription
        return NotchPage {
            NotchHeading(String(localized: "Turn meetings into text"), String(localized: "Dictation always runs on this Mac."))
            VStack(spacing: 0) {
                ForEach(SetupModel.engines, id: \.self) { engine in
                    choice(engine == .onDevice ? .waveform : engine == .whisper ? .download : .globe,
                           engineName(engine), engineDetail(engine), engine == chosen) { model.choose(engine) }
                }
            }
            if model.needsEngineKey { keyField(engineName(chosen)) }
            if chosen.uploadsAudio, !model.needsEngineKey { NotchWord(.good, String(localized: "Key saved in Keychain")) }
            if chosen == .whisper { download }
            if chosen == .onDevice { languageDownload(.meetingLanguage, String(localized: "Optional: Apple’s language isn’t on this Mac")) }
            footer(chosen == .whisper && !appState.speechModelStatus.isBusy && appState.speechModelStatus != .ready
                   ? "Download and use" : "Save")
        }
    }

    private var summary: some View {
        NotchPage {
            NotchHeading(String(localized: "Who should write the summaries?"),
                         String(localized: "Decisions and your own tasks are added to the notes."))
            VStack(spacing: 0) {
                ForEach(SetupModel.summaryProviders, id: \.self) { provider in
                    choice(provider == .onDevice ? .ai : provider.isCloud ? .globe : .agent,
                           providerName(provider), providerDetail(provider), provider == model.provider) { model.choose(provider) }
                }
            }
            if model.needsProviderKey {
                keyField(providerName(model.provider))
            } else if model.provider.isCloud {
                NotchWord(.good, String(localized: "Key saved in Keychain"))
            } else if model.provider.usesLocalCLI {
                if model.missesCLI {
                    NotchWord(.warn, String(localized: "\(providerName(model.provider)) isn’t installed on this Mac"))
                } else {
                    NotchWord(.good, String(localized: "Found on this Mac · Not used for dictation"))
                }
            } else if let problem = model.appleModelProblem {
                NotchWord(.warn, problem)
            }
            footer("Save", disabled: model.missesCLI)
        }
    }

    private var folder: some View {
        let chosen = model.preferences.notesFolder
        return NotchPage {
            NotchHeading(String(localized: "Where should notes be saved?"),
                         String(localized: "A Markdown file is written for every meeting."))
            VStack(spacing: 0) {
                choice(.archive, folderName(nil), String(localized: "Default · Kept with Crenel’s data"), chosen == nil) { model.choose(folder: nil) }
                choice(.transcript, String(localized: "Documents / Meetings"), exampleFile, chosen == SetupModel.documentsFolder) {
                    model.choose(folder: SetupModel.documentsFolder)
                }
                if let custom = model.customFolder {
                    choice(.transcript, folderName(custom), exampleFile, chosen == custom) { model.choose(folder: custom) }
                }
                choice(.folder, String(localized: "Choose a folder…"), String(localized: "An Obsidian vault works too"), false) {
                    Task { await model.pickFolder() }
                }
            }
            footer("Save")
        }
    }

    private func choice(_ glyph: HudGlyph, _ title: String, _ detail: String, _ isChosen: Bool, _ action: @escaping () -> Void) -> some View {
        NotchLine(glyph, title, detail, isChosen: isChosen, action: action) {
            if isChosen { HudIcon(.check, size: 16).foregroundStyle(Hud.Ink.signal) }
        }
    }

    private func keyField(_ name: String) -> some View {
        SecureField("", text: $model.key, prompt: Text("\(name) API key").foregroundStyle(Hud.Ink.ink3))
            .textFieldStyle(.plain)
            .textContentType(.password)
            .hud(.body)
            .focused($keyFocused)
            .hudField(isFocused: keyFocused)
            .onSubmit { Task { await model.advance() } }
            .onAppear { keyFocused = true }
            .accessibilityLabel("\(name) API key")
    }

    // MARK: Dictation

    private var dictation: some View {
        NotchPage {
            NotchHeading(String(localized: "Write by speaking"),
                         String(localized: "Try “Let’s share the design notes with the team tomorrow morning.” The audio stays on this Mac."))
            HStack {
                Text("Dictation key").hud(.meta)
                Spacer()
                HudSegmented(items: SetupModel.triggers.map { ($0, triggerName($0)) }, selection: Binding(
                    get: { model.preferences.dictationTrigger.trigger }, set: { model.choose($0) }
                ))
            }
            NotchWell {
                HStack(spacing: 12) {
                    HudIcon(.mic, size: 16).foregroundStyle(model.trial == .listening ? Hud.Ink.signal : Hud.Ink.ink2)
                    switch model.trial {
                    case .idle: Text("Press \(triggerName(model.preferences.dictationTrigger.trigger)) to try").hud(.meta)
                    case .listening: SetupTrialMeter()
                    case .done: Text("The text is ready").hud(.meta)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 20)
                if model.trial == .listening { SetupTrialWords() }
                if case .done(let text) = model.trial { NotchQuote(text: text) }
            }
            if model.dictationReady {
                NotchWord(.good, String(localized: "Dictation is ready"))
            } else {
                Text("When you try it, macOS asks for the microphone, input monitoring and accessibility, one after another.")
                    .hud(.meta).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            languageDownload(.dictationLanguage, String(localized: "Dictation needs its language on this Mac"))
            footer(trialButton)
        }
    }

    private var trialButton: LocalizedStringKey {
        switch model.trial {
        case .idle: "Try dictation"
        case .listening: "Stop"
        case .done: "Done"
        }
    }

    // MARK: Shared parts

    private func faultPage(_ fault: SetupModel.Fault) -> some View {
        NotchPage(spacing: 20) {
            NotchVerdict(status: fault.kind == .refused ? .off : .err, tint: Hud.Ink.live, title: fault.title, detail: fault.message)
            NotchControls {
                HudButton(model.step == .welcome ? "Open Today" : "Back to choices", kind: .ghost, action: model.dismissFault)
                HudButton(fault.kind == .refused ? "System Settings" : "Try again", key: "↩", kind: .primary) {
                    Task { await model.retry() }
                }
                .hudShortcut(.defaultAction)
            }
        }
    }

    /// The model's progress, wherever a page has room for it.
    @ViewBuilder private var download: some View {
        switch appState.speechModelStatus {
        case .downloading(let fraction): progress(fraction, .busy)
        case .paused(let fraction): progress(fraction, .wait)
        case .preparing: progress(1, .busy)
        case .ready where model.preferences.meetingProcessing.transcription == .whisper && model.step == .transcription:
            NotchWord(.good, String(localized: "Whisper is on this Mac"))
        case .failed(let message) where model.preferences.meetingProcessing.transcription == .whisper:
            NotchWord(.err, message)
        default: EmptyView()
        }
    }

    /// An Apple language that isn't here: offered, never fetched by itself.
    @ViewBuilder private func languageDownload(_ language: LocalModel, _ offer: String) -> some View {
        switch appState.localModels[language] {
        case .missing, .failed:
            HStack {
                NotchWord(.wait, offer)
                Spacer(minLength: 12)
                HudButton("Download", size: .small) { crenelActions.downloadLocalModel(language) }
            }
        case .downloading(let fraction):
            VStack(spacing: 10) {
                NotchWord(.busy, String(localized: "Downloading the language")).frame(maxWidth: .infinity, alignment: .leading)
                NotchTrack(fraction: fraction)
            }
        default: EmptyView()
        }
    }

    private func progress(_ fraction: Double, _ status: HudStatus) -> some View {
        VStack(spacing: 10) {
            HStack {
                NotchWord(status, "Whisper · large-v3-turbo")
                Spacer()
                HudSegmentDigits("\(Int(fraction * 100))", height: 13, color: Hud.Ink.signal)
                Text(verbatim: "%").hud(.meta)
            }
            NotchTrack(fraction: fraction)
        }
        .accessibilityElement(children: .combine)
    }

    private func footer(_ title: LocalizedStringKey, disabled: Bool = false) -> some View {
        NotchControls {
            HudButton("Back", key: "esc", kind: .ghost, action: model.back).hudShortcut(.cancelAction).padding(.leading, -10)
        } buttons: {
            if model.isWorking { HudBusy() }
            primary(title).disabled(disabled || model.isWorking)
        }
    }

    private func primary(_ title: LocalizedStringKey) -> some View {
        HudButton(title, key: "↩", kind: .primary) { Task { await model.advance() } }.hudShortcut(.defaultAction)
    }

    // MARK: Names

    private func engineName(_ engine: MeetingTranscriptionEngine) -> String {
        switch engine {
        case .onDevice: "Apple"
        case .whisper: "Whisper"
        case .deepgram: "Deepgram"
        case .elevenLabs: "ElevenLabs"
        }
    }

    private func engineDetail(_ engine: MeetingTranscriptionEngine) -> String {
        switch engine {
        case .onDevice: String(localized: "Runs on this Mac. Weak in Turkish meetings.")
        case .whisper: String(localized: "On this Mac, Turkish included · \(SpeechModelStore.sizeDescription) download")
        case .deepgram: String(localized: "Nova-3 · Audio is sent to Deepgram.")
        case .elevenLabs: String(localized: "Scribe v2 · Audio is sent to ElevenLabs.")
        }
    }

    private func providerName(_ provider: AgentProviderKind) -> String {
        switch provider {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        default: "Apple"
        }
    }

    private func providerDetail(_ provider: AgentProviderKind) -> String {
        switch provider {
        case .openAI: String(localized: "The text is sent to OpenAI.")
        case .anthropic: String(localized: "The text is sent to Anthropic.")
        case .claudeCode, .codex: String(localized: "Uses the account signed in on this Mac.")
        default: String(localized: "The summary and decisions are written on this Mac.")
        }
    }

    private func folderName(_ path: String?) -> String {
        guard let path else { return String(localized: "Crenel folder") }
        let url = URL(filePath: path)
        return [url.deletingLastPathComponent().lastPathComponent, url.lastPathComponent].joined(separator: " / ")
    }

    private var exampleFile: String {
        String(localized: "\(Date().formatted(.dateTime.day().month(.wide))) · Design review.md")
    }

    private func triggerName(_ trigger: DictationTrigger) -> String {
        switch trigger {
        case .fnHold: "fn"
        case .rightOptionHold: String(localized: "Right ⌥")
        case .rightCommandHold: String(localized: "Right ⌘")
        case .shortcut: trigger.displayName
        }
    }
}

/// Reads the fast telemetry on its own, so the page isn't redrawn with every level.
private struct SetupTrialMeter: View {
    @EnvironmentObject private var appState: AppState
    var body: some View { NotchEarMeter(level: Double(appState.liveTelemetry.dictationLevel), width: 150) }
}

private struct SetupTrialWords: View {
    @EnvironmentObject private var appState: AppState
    var body: some View {
        let text = appState.liveTelemetry.dictationPartialTranscript
        if !text.isEmpty { NotchQuote(text: text) }
    }
}
