import Foundation

/// Why Crenel asks for something right now. The sentence in the panel comes from here.
struct NotchAccessRequest: Equatable, Identifiable {
    enum Reason: Equatable, Sendable {
        case calendar, task, prepare, recordingMicrophone, recordingSystemAudio, muteSync, screenshot, dictation
    }

    let capability: SetupCapability
    let reason: Reason
    /// macOS was asked before and the answer was no.
    var wasRefused = false

    var id: String { "\(capability.rawValue).\(reason)" }

    /// The recording goes on while this is asked, so its clock stays in view.
    var isDuringRecording: Bool {
        switch reason {
        case .recordingSystemAudio, .muteSync, .screenshot: true
        default: false
        }
    }

    var title: String {
        reason == .muteSync ? String(localized: "Follow mute in calls") : capability.title
    }

    var message: String {
        if wasRefused {
            return String(localized: "Access is off. Turn Crenel on in System Settings to go on.")
        }
        return switch reason {
        case .calendar: String(localized: "Crenel uses your calendar to show upcoming meetings and invitations waiting for an answer.")
        case .task: String(localized: "Crenel keeps your tasks in sync with Reminders. Without access this task stays on this Mac.")
        case .prepare: String(localized: "So the other people can be recorded too when the meeting starts. Nothing is recorded now.")
        case .recordingMicrophone: String(localized: "Crenel needs the microphone to record what you say in the meeting.")
        case .recordingSystemAudio: String(localized: "The microphone is being recorded. With access, the other people’s voices are added too.")
        case .muteSync: String(localized: "When you mute yourself in Zoom or Meet, Crenel stops recording your voice too.")
        case .screenshot: String(localized: "Turn on Crenel in System Settings to add screenshots to the meeting when you want.")
        case .dictation:
            switch capability {
            case .inputMonitoring: String(localized: "Input monitoring lets the dictation key work in every app.")
            case .accessibility: String(localized: "Accessibility lets Crenel type what you say where your cursor is.")
            default: String(localized: "Crenel uses the microphone to turn what you say into text.")
            }
        }
    }

    var skipTitle: String {
        switch reason {
        case .muteSync: String(localized: "Manage manually")
        case .recordingSystemAudio: String(localized: "Mic only")
        case .task: String(localized: "Keep on this Mac")
        default: String(localized: "Not now")
        }
    }
}

/// Asks for one permission at the moment it is needed and goes on by itself once it is
/// there: macOS's own dialog when it can still ask, otherwise a panel that says why and
/// opens the exact page of System Settings.
@MainActor
final class PermissionGuide {
    /// What the notch does while a permission is being asked.
    struct Stage {
        /// Folds the panel so the dialog or System Settings isn't covered.
        var fold: @MainActor () -> Void = {}
        /// Opens the panel with the reason.
        var present: @MainActor () -> Void = {}
        /// Tells macOS's answer again where no callback exists (system audio).
        var probe: @MainActor (SetupCapability) async -> Void = { _ in }
    }

    private let appState: AppState
    private let setup: SetupCoordinator
    var stage = Stage()
    private let defaults: UserDefaults
    private let settingsTimeout: Duration
    private let pollInterval: Duration
    private var answer: CheckedContinuation<Bool, Never>?
    private var generation = 0
    /// What the newest question is about; it may already have been answered.
    private var reason: NotchAccessRequest.Reason?

    init(appState: AppState, setup: SetupCoordinator, defaults: UserDefaults = .standard,
         settingsTimeout: Duration = .seconds(180), pollInterval: Duration = .seconds(1)) {
        self.appState = appState
        self.setup = setup
        self.defaults = defaults
        self.settingsTimeout = settingsTimeout
        self.pollInterval = pollInterval
    }

    func isGranted(_ capability: SetupCapability) -> Bool {
        setup.refresh()
        return setup.grant(for: capability) == .granted
    }

    /// True when macOS has never been asked, so asking now is not nagging.
    func canAskFresh(_ capability: SetupCapability) -> Bool {
        setup.grant(for: capability) == .notAsked && !defaults.bool(forKey: Self.askedKey(capability))
    }

    /// Returns whether Crenel has the permission in the end. A newer question replaces an
    /// older one, which then answers no.
    /// - Parameter direct: the user already pressed "System Settings": skip the reason.
    func obtain(_ capability: SetupCapability, for reason: NotchAccessRequest.Reason, direct: Bool = false) async -> Bool {
        if isGranted(capability) { return true }
        cancel()
        generation += 1
        let run = generation
        self.reason = reason

        if capability.usesSystemPrompt, setup.grant(for: capability) == .notAsked {
            appState.permissionWait = NotchPermissionWait()
            stage.fold()
            await setup.request(capability)
            remember(capability)
            guard run == generation else { return isGranted(capability) }
            appState.permissionWait = nil
            return isGranted(capability)
        }

        if !direct {
            let refused = setup.grant(for: capability) == .blocked || defaults.bool(forKey: Self.askedKey(capability))
            appState.accessRequest = NotchAccessRequest(capability: capability, reason: reason, wasRefused: refused)
            stage.present()
            let opens = await withCheckedContinuation { answer = $0 }
            guard run == generation else { return false }
            appState.accessRequest = nil
            guard opens else { return false }
        }
        return await waitInSettings(capability, run: run)
    }

    /// The panel's buttons.
    func openSettings() { reply(true) }
    func skip() { reply(false) }

    /// Drops whatever is being asked.
    func cancel() {
        generation += 1
        appState.accessRequest = nil
        appState.permissionWait = nil
        reply(false)
    }

    /// The recording ended or was given up: a question about it has no answer any more.
    func cancelRecordingQuestion() {
        switch reason {
        case .recordingMicrophone, .recordingSystemAudio, .muteSync, .screenshot: cancel()
        case .calendar, .task, .prepare, .dictation, nil: break
        }
    }

    /// For a permission that was asked before. macOS answers without a dialog, and the
    /// user may have turned it on in System Settings since.
    func recheck(_ capability: SetupCapability) async -> Bool {
        if isGranted(capability) { return true }
        await stage.probe(capability)
        return isGranted(capability)
    }

    private func reply(_ opens: Bool) {
        let waiting = answer
        answer = nil
        waiting?.resume(returning: opens)
    }

    private func waitInSettings(_ capability: SetupCapability, run: Int) async -> Bool {
        appState.permissionWait = NotchPermissionWait(inSettings: true)
        stage.fold()
        await setup.openSettings(for: capability)
        remember(capability)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: settingsTimeout)
        var round = 0
        while clock.now < deadline {
            try? await Task.sleep(for: pollInterval)
            guard run == generation, !Task.isCancelled else { break }
            round += 1
            if round.isMultiple(of: 2) { await stage.probe(capability) }
            if isGranted(capability) { break }
        }
        if run == generation { appState.permissionWait = nil }
        return isGranted(capability)
    }

    private func remember(_ capability: SetupCapability) {
        defaults.set(true, forKey: Self.askedKey(capability))
    }

    private static func askedKey(_ capability: SetupCapability) -> String { "crenel.asked.\(capability.rawValue)" }
}
