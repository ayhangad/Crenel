import Combine
import Foundation

/// Connects the dictation engine to preferences, the agent, tasks and AppState.
@MainActor
final class DictationCoordinator {
    let controller: DictationController
    private let appState: AppState
    private let taskCoordinator: TaskCoordinator
    private var cancellables = Set<AnyCancellable>()
    private var isEnabled = false
    private var inputMonitoringRecheck: Task<Void, Never>?
    private let fnKeyGuard: FnKeySystemActionGuard
    /// Called when the microphone starts or stops listening for dictation.
    var onListeningChange: ((Bool) -> Void)?
    /// The first time dictation can't type for lack of Accessibility in this launch.
    var onAccessibilityMissing: (() -> Void)?
    private var promptedForAccessibility = false

    /// Setup's trial: the words, or why there are none.
    var onPractice: ((String?, String?) -> Void)?
    /// The practice started or stopped listening.
    var onPracticeListening: ((Bool) -> Void)?
    private var isPracticing = false

    init(
        appState: AppState,
        taskCoordinator: TaskCoordinator,
        controller: DictationController? = nil,
        fnKeyGuard: FnKeySystemActionGuard? = nil
    ) {
        self.appState = appState
        self.fnKeyGuard = fnKeyGuard ?? FnKeySystemActionGuard()
        self.taskCoordinator = taskCoordinator
        self.controller = controller ?? DictationController.live()
        self.controller.onCreateTask = { [weak taskCoordinator] text in
            taskCoordinator?.add(Self.taskParseResult(from: text))?.id
        }
        self.controller.onUndoCreatedTask = { [weak appState, weak taskCoordinator] id in
            guard let task = appState?.tasks.first(where: { $0.id == id }), let taskCoordinator else { return false }
            taskCoordinator.delete(task)
            return true
        }
        mirrorStateIntoAppState()
    }

    /// Applies dictation and agent preferences; safe to call repeatedly.
    func apply(_ preferences: CrenelPreferences, microphoneID: String?) {
        controller.language = preferences.dictationLanguage
        controller.vocabulary = preferences.dictationVocabulary
        controller.microphoneDeviceID = microphoneID
        controller.refiner = DictationRefiner(preferences: preferences.agent)
        controller.updateTriggerSettings(preferences.dictationTrigger)

        isEnabled = preferences.dictationEnabled
        appState.updateDictationKeyHint(isEnabled ? preferences.dictationTrigger.trigger.keyHint : nil)
        fnKeyGuard.update(dictationEnabled: isEnabled, trigger: preferences.dictationTrigger.trigger)
        if isEnabled {
            startTriggerMonitoring()
        } else {
            inputMonitoringRecheck?.cancel()
            inputMonitoringRecheck = nil
            controller.stopTriggerMonitoring()
            appState.updateDictationAvailability(.disabled)
        }
    }

    func updateAgentPreferences(_ agent: AgentPreferences) {
        controller.refiner = DictationRefiner(preferences: agent)
    }

    func releaseFnKeyGuard() {
        fnKeyGuard.release()
    }

    func stop() {
        inputMonitoringRecheck?.cancel()
        inputMonitoringRecheck = nil
        controller.stopTriggerMonitoring()
    }

    func startMonitoringIfPermitted() {
        inputMonitoringRecheck?.cancel()
        inputMonitoringRecheck = nil
        startTriggerMonitoring()
    }

    func requestInputMonitoringAccess() {
        _ = DictationHotKeyMonitor.requestInputMonitoringAccess()
        // The grant arrives asynchronously via System Settings; poll briefly.
        inputMonitoringRecheck?.cancel()
        inputMonitoringRecheck = Task { [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if DictationHotKeyMonitor.hasInputMonitoringAccess() {
                    self.startTriggerMonitoring()
                    return
                }
            }
        }
    }

    func toggleHandsFree() {
        if controller.state.isListening {
            controller.stopListening()
        } else {
            controller.startListening()
        }
    }

    func cancel() {
        controller.cancel()
    }

    /// Until `endPractice` the dictation key listens without typing anywhere.
    func armPractice() {
        isPracticing = true
        controller.onPractice = { [weak self] text in self?.onPractice?(text, nil) }
        startMonitoringIfPermitted()
    }

    /// Listens without typing anywhere. Until `endPractice` the dictation key does the same.
    func beginPractice() {
        isPracticing = true
        controller.onPractice = { [weak self] text in self?.onPractice?(text, nil) }
        controller.startListening()
    }

    func finishPractice() { controller.stopListening() }

    func endPractice() {
        guard isPracticing else { return }
        isPracticing = false
        controller.onPractice = nil
        controller.cancel()
    }

    func copyLastDictation() {
        controller.copyLastDictation()
    }

    /// Undo ⌘Z on the inserted strip.
    func undoLastDictation() {
        Task { await controller.undoLastDictation() }
    }

    private func startTriggerMonitoring() {
        guard isEnabled else { return }
        guard DictationHotKeyMonitor.hasInputMonitoringAccess() else {
            appState.updateDictationAvailability(.needsInputMonitoring)
            return
        }
        let started = controller.startTriggerMonitoring()
        appState.updateDictationAvailability(started ? .ready : .needsInputMonitoring)
    }

    private func mirrorStateIntoAppState() {
        controller.$state
            .removeDuplicates()
            .sink { [weak self] state in self?.appState.updateDictationState(state) }
            .store(in: &cancellables)
        controller.$state
            .map(\.isListening)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] listening in
                self?.onListeningChange?(listening)
                if self?.isPracticing == true { self?.onPracticeListening?(listening) }
            }
            .store(in: &cancellables)
        controller.$state
            .sink { [weak self] state in
                guard let self, self.isPracticing, case .failed(let failure) = state else { return }
                self.onPractice?(nil, failure.message)
            }
            .store(in: &cancellables)
        controller.$level
            .throttle(for: .milliseconds(50), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] level in self?.appState.updateDictationLevel(level) }
            .store(in: &cancellables)
        controller.$partialTranscript
            .removeDuplicates()
            .sink { [weak self] text in self?.appState.updateDictationPartialTranscript(text) }
            .store(in: &cancellables)
        controller.$state
            .sink { [weak self] state in
                guard let self, state == .failed(.accessibilityPermissionMissing),
                      !self.promptedForAccessibility else { return }
                self.promptedForAccessibility = true
                self.onAccessibilityMissing?()
            }
            .store(in: &cancellables)
        controller.$history
            .sink { [weak self] history in self?.appState.updateDictationHistory(history) }
            .store(in: &cancellables)
        controller.$dailyWords
            .removeDuplicates()
            .sink { [weak self] days in self?.appState.updateDictationDailyWords(days) }
            .store(in: &cancellables)
    }

    /// Parses spoken input in Turkish or English, e.g. "görev ekle yarın faturayı öde"
    /// ("add task tomorrow pay the bill") → title "faturayı öde", due tomorrow.
    nonisolated static func taskParseResult(from text: String, now: Date = Date()) -> TaskInputParseResult {
        let parser = TaskInputParser()
        let suggestions = parser.suggestions(for: text, now: now)
        return parser.apply(suggestions, to: text)
    }
}

enum DictationAvailability: Equatable, Sendable {
    case disabled
    case needsInputMonitoring
    case ready
}
