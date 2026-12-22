import Foundation

/// The first run, inside the notch: connect the calendar and start. Everything else has a
/// working default and sits behind Customize. Also opened from Settings.
@MainActor
final class SetupModel: ObservableObject {
    enum Step: String, CaseIterable, Sendable {
        case welcome, customize, transcription, summary, folder, dictation, done
    }

    /// Something a step couldn't do, in its place.
    struct Fault: Equatable {
        enum Kind { case refused, failed }
        var kind: Kind
        var title: String
        var message: String
    }

    enum Trial: Equatable { case idle, listening, done(String) }

    /// Who writes the summary, as listed.
    static let summaryProviders: [AgentProviderKind] = [.onDevice, .openAI, .anthropic, .claudeCode, .codex]
    static let engines: [MeetingTranscriptionEngine] = [.onDevice, .whisper, .deepgram, .elevenLabs]
    static let triggers: [DictationTrigger] = [.fnHold, .rightOptionHold, .rightCommandHold]

    /// Everything the pages reach outside themselves for.
    struct Actions {
        var load: () async -> CrenelPreferences = { .default }
        var save: (CrenelPreferences) async -> SettingsActionResult = { _ in .succeeded() }
        var isGranted: (SetupCapability) -> Bool = { _ in false }
        var obtain: (SetupCapability, NotchAccessRequest.Reason, Bool) async -> Bool = { _, _, _ in false }
        /// A key for this engine is in Keychain.
        var hasEngineKey: (MeetingTranscriptionEngine) async -> Bool = { _ in false }
        /// Checks the key with the provider, then saves it. Returns what went wrong.
        var saveEngineKey: (MeetingTranscriptionEngine, String) async -> String? = { _, _ in nil }
        var hasProviderKey: (AgentProviderKind) async -> Bool = { _ in false }
        var saveProviderKey: (AgentProviderKind, String) async -> String? = { _, _ in nil }
        var findsCLI: (CLIAgentTool) async -> Bool = { _ in false }
        /// Why Apple's model can't be used on this Mac; nil when it can.
        var onDeviceProblem: () async -> String? = { nil }
        var chooseFolder: () async -> String? = { nil }
        /// Creates the folder and checks that Crenel may write there.
        var folderProblem: (String) async -> String? = { _ in nil }
        var downloadSpeechModel: () -> Void = {}
        /// Starts or stops listening; the words come back through `trialEnded`.
        var startTrial: () -> Void = {}
        var stopTrial: () -> Void = {}
        /// Setup is over; `ready` flashes the notch.
        var finish: () -> Void = {}
    }

    @Published private(set) var step: Step
    @Published private(set) var fault: Fault?
    @Published var preferences: CrenelPreferences
    @Published var key = ""
    @Published private(set) var isWorking = false
    @Published private(set) var trial: Trial = .idle
    @Published private(set) var calendarGranted = false
    @Published private(set) var calendarRefused = false
    @Published private(set) var dictationReady = false
    @Published private(set) var knownKeys: Set<String> = []
    @Published private(set) var foundCLIs: Set<CLIAgentTool> = []
    @Published private(set) var appleModelProblem: String?
    /// A folder picked by hand, listed under the two standard ones.
    @Published private(set) var customFolder: String?

    private let actions: Actions
    private var saved: CrenelPreferences

    init(step: Step = .welcome, preferences: CrenelPreferences = .default, actions: Actions = Actions()) {
        self.step = step
        self.preferences = preferences
        self.actions = actions
        saved = preferences
        customFolder = Self.custom(preferences.notesFolder)
        refreshGrants()
    }

    /// Fills in what is stored on this Mac.
    func load() async {
        preferences = await actions.load()
        saved = preferences
        customFolder = Self.custom(preferences.notesFolder)
        refreshGrants()
        for engine in Self.engines where engine.uploadsAudio {
            if await actions.hasEngineKey(engine) { knownKeys.insert(engine.rawValue) }
        }
        for provider in Self.summaryProviders where provider.isCloud {
            if await actions.hasProviderKey(provider) { knownKeys.insert(provider.rawValue) }
        }
        appleModelProblem = await actions.onDeviceProblem()
        for tool in CLIAgentTool.allCases where await actions.findsCLI(tool) { foundCLIs.insert(tool) }
    }

    func refreshGrants() {
        calendarGranted = actions.isGranted(.calendar)
        if calendarGranted { calendarRefused = false }
        dictationReady = Self.speechOrder.allSatisfy(actions.isGranted)
    }

    // MARK: Moving

    func open(_ step: Step) {
        fault = nil
        key = ""
        self.step = step
        refreshGrants()
    }

    func back() {
        preferences = saved
        if trial == .listening { actions.stopTrial() }
        trial = .idle
        open(step == .customize ? .welcome : .customize)
    }

    func finish() { actions.finish() }

    /// The footer's main button.
    func advance() async {
        guard !isWorking else { return }
        switch step {
        case .welcome:
            if calendarGranted { finish() } else { await connectCalendar(direct: calendarRefused) }
        case .customize, .done:
            finish()
        case .transcription: await saveTranscription()
        case .summary: await saveSummary()
        case .folder: await saveFolder()
        case .dictation:
            switch trial {
            case .idle: await startTrial()
            case .listening: actions.stopTrial()
            case .done: await save()
            }
        }
    }

    /// The fault page's main button.
    func retry() async {
        let refused = fault?.kind == .refused
        fault = nil
        switch step {
        case .welcome where refused: await connectCalendar(direct: true)
        case .dictation: await startTrial(direct: refused)
        default: break
        }
    }

    /// Leaves the fault without fixing it.
    func dismissFault() {
        if step == .welcome { return finish() }
        preferences = saved
        open(.customize)
    }

    // MARK: Calendar

    private func connectCalendar(direct: Bool) async {
        let granted = await actions.obtain(.calendar, .calendar, direct)
        refreshGrants()
        if granted { return finish() }
        calendarRefused = true
        fault = Fault(kind: .refused, title: String(localized: "Calendar is off"),
                      message: String(localized: "Events won’t appear in Today until it is on."))
    }

    // MARK: Transcription

    var needsEngineKey: Bool {
        let engine = preferences.meetingProcessing.transcription
        return engine.uploadsAudio && !knownKeys.contains(engine.rawValue)
    }

    func choose(_ engine: MeetingTranscriptionEngine) {
        preferences.meetingProcessing.transcription = engine
        key = ""
        fault = nil
    }

    private func saveTranscription() async {
        let engine = preferences.meetingProcessing.transcription
        if needsEngineKey {
            guard await verify({ [actions, key] in await actions.saveEngineKey(engine, key) }) else { return }
            knownKeys.insert(engine.rawValue)
        }
        if engine == .whisper { actions.downloadSpeechModel() }
        await save()
    }

    // MARK: Summary

    var provider: AgentProviderKind {
        let stored = preferences.agent.provider
        return Self.summaryProviders.contains(stored) ? stored : .onDevice
    }

    var needsProviderKey: Bool { provider.isCloud && !knownKeys.contains(provider.rawValue) }

    /// Claude Code or Codex was chosen but isn't on this Mac.
    var missesCLI: Bool {
        guard let tool = CLIAgentTool.allCases.first(where: { $0.kind == provider }) else { return false }
        return !foundCLIs.contains(tool)
    }

    func choose(_ provider: AgentProviderKind) {
        preferences.agent.provider = provider
        preferences.meetingProcessing.summary = .agent
        key = ""
        fault = nil
    }

    private func saveSummary() async {
        let provider = provider
        if needsProviderKey {
            guard await verify({ [actions, key] in await actions.saveProviderKey(provider, key) }) else { return }
            knownKeys.insert(provider.rawValue)
        }
        preferences.agent.provider = provider
        preferences.meetingProcessing.summary = .agent
        await save()
    }

    // MARK: Folder

    static var documentsFolder: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appending(path: String(localized: "Meetings"), directoryHint: .isDirectory).path
    }

    private static func custom(_ folder: String?) -> String? {
        folder.flatMap { $0 == documentsFolder ? nil : $0 }
    }

    func choose(folder: String?) {
        preferences.notesFolder = folder
        fault = nil
    }

    func pickFolder() async {
        guard let path = await actions.chooseFolder() else { return }
        customFolder = Self.custom(path)
        preferences.notesFolder = path
    }

    private func saveFolder() async {
        if let folder = preferences.notesFolder {
            isWorking = true
            let problem = await actions.folderProblem(folder)
            isWorking = false
            if let problem {
                fault = Fault(kind: .failed, title: String(localized: "Crenel can’t save there"), message: problem)
                return
            }
        }
        await save()
    }

    // MARK: Dictation

    /// The order dictation asks in: hear, notice the key, type.
    static let speechOrder: [SetupCapability] = [.microphone, .inputMonitoring, .accessibility]

    func choose(_ trigger: DictationTrigger) {
        preferences.dictationTrigger.trigger = trigger
    }

    func startTrial(direct: Bool = false) async {
        guard trial != .listening else { return }
        for capability in Self.speechOrder where !actions.isGranted(capability) {
            guard await actions.obtain(capability, .dictation, direct) else {
                refreshGrants()
                fault = Fault(kind: .refused, title: String(localized: "\(capability.title) is off"),
                              message: String(localized: "You can set up dictation later in Settings."))
                return
            }
        }
        refreshGrants()
        // The chosen key has to work during the trial, so it is saved first.
        _ = await actions.save(preferences)
        saved = preferences
        trial = .listening
        actions.startTrial()
    }

    /// What the trial heard; nil when it heard nothing or couldn't listen.
    func trialEnded(_ text: String?, problem: String? = nil) {
        guard step == .dictation else { return }
        if let text, !text.isEmpty {
            trial = .done(text)
        } else {
            trial = .idle
            fault = Fault(kind: .failed, title: String(localized: "Dictation didn’t start"),
                          message: problem ?? String(localized: "No speech was heard. Try once more."))
        }
    }

    /// The key was pressed instead of the button.
    func trialBegan() {
        guard step == .dictation, fault == nil else { return }
        trial = .listening
    }

    // MARK: Saving

    private func verify(_ check: () async -> String?) async -> Bool {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fault = Fault(kind: .failed, title: String(localized: "A key is needed"),
                          message: String(localized: "Paste the provider’s API key, or choose Apple to go on without one."))
            return false
        }
        isWorking = true
        let problem = await check()
        isWorking = false
        guard let problem else { return true }
        fault = Fault(kind: .failed, title: String(localized: "The key couldn’t be checked"), message: problem)
        return false
    }

    private func save() async {
        isWorking = true
        let result = await actions.save(preferences)
        isWorking = false
        if case .failed(let message) = result {
            fault = Fault(kind: .failed, title: String(localized: "Settings weren’t saved"), message: message)
            return
        }
        saved = preferences
        trial = .idle
        open(.customize)
    }
}
