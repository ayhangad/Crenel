import os
import AppKit
import AVFoundation
import EventKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Declared first so it runs before any property below reads defaults, Keychain or files.
    private let legacyIdentityMigration: Void = LegacyIdentityMigration.runIfNeeded()
    let appState = AppState()

    private var editingMeetingIDs = Set<UUID>()
    private var recordingTask: Task<Void, Never>?
    private var terminationCleanupTask: Task<Void, Never>?
    private var retentionCleanupTask: Task<Void, Never>?
    private var processingTask: Task<Void, Never>?
    private var permissionRefreshTask: Task<Void, Never>?
    private var accessibilityPermissionTask: Task<Void, Never>?
    private var meetingDetailTask: Task<Void, Never>?
    private var transientStatusTask: Task<Void, Never>?
    private var meetingAutoStopTask: Task<Void, Never>?
    private var pendingRelaunchURL: URL?
    private var processingRestartRequested = false
    private var meetingLifecyclePolicy = MeetingSessionLifecyclePolicy()
    private var notchHoverObservation: AnyCancellable?
    private var screenParametersObservation: AnyCancellable?
    private var workspaceWillSleepObservation: AnyCancellable?
    private var workspaceDidWakeObservation: AnyCancellable?
    private var workspaceTerminationObservation: AnyCancellable?
    private var workspaceScreensDidWakeObservation: AnyCancellable?
    private var workspaceSessionDidResignObservation: AnyCancellable?
    private var workspaceSessionDidBecomeObservation: AnyCancellable?
    private var activeNotchScreen: NSScreen?
    private var onboardingWindowController: NSWindowController?
    private var onboardingCloseObserver: NSObjectProtocol?
    private var debugObservers: [NSObjectProtocol] = []
    lazy var meetingNotifications = MeetingNotificationService()
    private var notificationLeadTime: TimeInterval = 600
    private var calendarEnabled = true
    private let notchScreenResolver = NotchScreenResolver()
    private let audioPermissionService = AudioCapturePermissionService()
    private let microphoneDeviceService = MicrophoneDeviceService()
    private let applicationRelauncher = ApplicationRelauncher()
    private let microphoneGateHotKey = GlobalHotKeyMonitor()
    private let launchAtLoginService: any LaunchAtLoginServicing = LaunchAtLoginService()
    private lazy var calendarProvider = EventKitMeetingProvider()
    private lazy var meetingMonitor = MeetingMonitor(provider: calendarProvider)
    private lazy var meetingSessionCoordinator = MeetingSessionCoordinator()
    private lazy var recordingLibrary = FileMeetingRepository()
    private lazy var meetingRepository: any MeetingRepository = recordingLibrary
    private lazy var updateCoordinator = AppUpdateCoordinator(appState: appState)
    #if DEBUG
    private var simulatedUpdater: SimulatedAppUpdater?
    #endif
    private var sparkleUpdater: SparkleAppUpdater?

    /// Release builds: Sparkle checks the appcast daily and drives the notch's update
    /// states through `SparkleAppUpdater`.
    private func startSparkle() {
        let updater = SparkleAppUpdater()
        do {
            try updater.start()
            updateCoordinator.attach(updater)
            sparkleUpdater = updater
        } catch {
            AppLogger.updateFailed(error)
        }
    }
    private(set) lazy var taskCoordinator = TaskCoordinator.live(appState: appState)
    private let notificationAuthorization = NotificationAuthorizationCache()
    private(set) lazy var setupCoordinator: SetupCoordinator = {
        let coordinator = SetupCoordinator(system: .live(
            systemAudio: { [weak self] in self?.audioPermissionService.currentSnapshot().systemAudio ?? .notDetermined },
            requestSystemAudio: { [weak self] in
                guard let self else { return }
                let snapshot = await self.audioPermissionService.requestSystemAudioAccess()
                self.appState.updateAudioCapturePermissions(snapshot)
            },
            requestAccessibility: { [weak self] in self?.requestAccessibilityAccess() },
            requestInputMonitoring: { [weak self] in self?.dictationCoordinator.requestInputMonitoringAccess() },
            notificationStatus: { [weak self] in self?.notificationAuthorization.current() ?? .notDetermined },
            onNotificationAuthorizationChange: { [weak self] status in
                self?.notificationAuthorization.record(status)
            }
        ))
        coordinator.onGranted = { [weak self] capability in
            self?.capabilityGranted(capability)
        }
        notificationAuthorization.onChange = { [weak coordinator] in
            coordinator?.refresh()
        }
        return coordinator
    }()
    private(set) lazy var dictationCoordinator: DictationCoordinator = {
        let coordinator = DictationCoordinator(appState: appState, taskCoordinator: taskCoordinator)
        coordinator.onListeningChange = { [weak self] listening in
            self?.recordingCoordinator.setDictationHeld(listening)
        }
        // Without Accessibility dictation can only copy. Show macOS's own dialog right away
        // (it also lists Crenel in Privacy > Accessibility) instead of leaving it to a hint.
        coordinator.onAccessibilityMissing = { [weak self] in
            NSApp.activate()
            self?.requestAccessibilityAccess()
        }
        return coordinator
    }()
    private var appliedTaskStorage: TaskStorageBackend?
    private let agentResolution = AgentSelectionResolution()
    private let appSettingsRepository: any AppSettingsRepository = UserDefaultsAppSettingsRepository()
    private let apiKeyRepository: any APIKeyRepository = KeychainAPIKeyRepository()
    private let openAIKeys: any APIKeyRepository = KeychainAPIKeyRepository(service: KeychainAPIKeyRepository.openAIService)
    private let deepgramKeys: any APIKeyRepository = KeychainAPIKeyRepository(service: KeychainAPIKeyRepository.deepgramService)
    private let processingQueue = ProcessingQueue()
    private lazy var transcriptionWorker = TranscriptionProcessingWorker(
        queue: processingQueue,
        meetingRepository: meetingRepository,
        settingsRepository: appSettingsRepository,
        transcriptionService: MeetingTranscriptionRouter(
            preferences: { [appSettingsRepository] in
                try await appSettingsRepository.load().crenel.meetingProcessing
            },
            elevenLabs: ElevenLabsTranscriptionService(apiKeyRepository: apiKeyRepository),
            deepgram: DeepgramTranscriptionService(apiKeyRepository: deepgramKeys)
        ),
        summaryService: MeetingSummaryRouter(
            preferences: { [appSettingsRepository] in
                try await appSettingsRepository.load().crenel.meetingProcessing
            },
            agentPreferences: { [appSettingsRepository] in
                try await AgentProviderResolver.resolve(appSettingsRepository.load().crenel.agent)
            },
            openAI: OpenAIMeetingSummaryService(keys: openAIKeys)
        ),
        onEvent: { [weak self] event in
            await self?.handleTranscriptionProcessingEvent(event)
        }
    )
    private lazy var recordingRecoveryService = RecordingRecoveryService(repository: meetingRepository)
    private lazy var retentionCleanupService = MeetingRetentionCleanupService(
        repository: meetingRepository
    )
    private lazy var recordingCoordinator: RecordingCoordinator = {
        let coordinator = RecordingCoordinator(systemAudioFactory: { scope in
            SystemAudioCaptureSource(scope: scope)
        })
        coordinator.onStatusChange = { [weak self] status in
            if let previous = self?.appState.recordingCaptureStatus {
                if status.microphone.health == .missing && previous.microphone.health != .missing { IssueReport.note(.missingMic) }
                if status.systemAudio.health == .missing && previous.systemAudio.health != .missing { IssueReport.note(.missingSystem) }
            }
            self?.appState.updateRecordingCaptureStatus(status)
        }
        coordinator.onSourceConnectionChange = { [weak self] source, connectionState in
            guard connectionState.needsAttention else { return }
            if source == .systemAudio { AppLogger.systemCaptureChanged(connectionState) }
            self?.presentNotch(followPointer: false)
            if source == .systemAudio, connectionState == .pipelineStalled || connectionState == .writerFailed {
                self?.handleRecordingSafetyInterruption(
                    connectionState.message ?? "System audio stream was lost.",
                    reason: connectionState == .writerFailed ? .writerError : .audioStalled
                )
            }
        }
        coordinator.onSafetyInterruption = { [weak self] error in
            self?.handleRecordingSafetyInterruption(
                error.errorDescription ?? "Stopping the recording to keep it safe.", reason: .lowDisk
            )
        }
        coordinator.onMicrophoneGateChange = { [weak self] gate in
            guard let self else { return }
            self.appState.updateMeetingMicrophoneGate(gate)
            switch gate.events.last?.source {
            case .adapterUnavailable, .processChanged, .systemInterruption:
                self.presentNotch(followPointer: false)
            default:
                break
            }
        }
        return coordinator
    }()
    private lazy var notchHoverController = NotchHoverController(
        onExpand: { [weak self] in
            guard let self, let screen = self.resolvedActiveNotchScreen() else { return }
            await self.notch.expand(on: screen)
        },
        onCompact: { [weak self] in
            guard let self, let screen = self.resolvedActiveNotchScreen() else { return }
            await self.notch.compact(on: screen)
        },
        isStillHovering: { [weak self] in self?.notch.pointerIsStillOnNotch() ?? false }
    )

    private lazy var notch = CrenelNotchController(
        expanded: { [unowned self] in
            AnyView(
            NotchPanelView(
                onRequestCalendarAccess: { [weak self] in
                    self?.requestCalendarAccess()
                },
                onOpenMeetingURL: { [weak self] url in self?.openMeetingURL(url) },
                onStartRecording: { [weak self] in self?.beginRecording() },
                onStopRecording: { [weak self] in self?.stopRecordingFlow() },
                onToggleMeetingMicrophone: { [weak self] in
                    self?.toggleMeetingMicrophoneGate()
                },
                onDismissMeetingPrompt: { [weak self] in
                    self?.dismissMeetingLifecyclePrompt()
                },
                onContinueRecording: { [weak self] in
                    self?.continueRecordingAfterMeetingSignal()
                },
                onConfirmMeetingEnded: { [weak self] in
                    self?.confirmMeetingEnded()
                },
                onCancelFlow: { [weak self] in self?.cancelRecordingFlow() },
                onRecoverFromFailure: { [weak self] failure in
                    self?.recover(from: failure)
                },
                onOpenStoredMeeting: { [weak self] meeting in self?.openStoredMeeting(meeting) },
                onCopyText: { [weak self] text in self?.copyToPasteboard(text) },
                onExportMarkdown: { [weak self] markdown, meeting in
                    self?.exportMarkdown(markdown, for: meeting)
                },
                onExportMeeting: { [weak self] format, meeting, transcription in
                    self?.exportMeeting(meeting, transcription: transcription, as: format)
                },
                onRevealAudio: { url in
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                },
                onDeleteStoredMeeting: { [weak self] meeting in self?.deleteStoredMeeting(meeting) },
                onRetryStoredMeeting: { [weak self] meeting in self?.retryProcessing(meeting) },
                onOpenRecovery: { [weak self] in self?.openRecoveryDirectory() },
                onTogglePin: { [weak self] in self?.toggleNotchPin() },
                onRelaunchApplication: { [weak self] in self?.relaunchApplication() },
                analysisActions: self.meetingAnalysisActions
            )
                .environmentObject(self.appState)
                .environment(\.crenelActions, self.crenelActions)
                .environment(\.recordingPreviewLoader, self.recordingPreviewLoader)
        )
        },
        compact: { [unowned self] in
            AnyView(
                CrenelCompactView(actions: self.notchStripActions)
                    .environmentObject(self.appState)
                    .environment(\.crenelActions, self.crenelActions)
            )
        }
    )

    /// Recordings rows read the notes' overview, the action count and the audio location.
    private var recordingPreviewLoader: RecordingPreviewLoader {
        let repository = meetingRepository
        return RecordingPreviewLoader { meeting in
            let transcription = try? await repository.loadTranscription(for: meeting.id)
            let audio = await repository.audioFileURL(for: meeting)
            return RecordingPreview(
                overview: transcription?.summary?.overview,
                actionCount: transcription?.summary?.actionItems.count,
                audioURL: FileManager.default.fileExists(atPath: audio.path) ? audio : nil
            )
        }
    }

    /// The strip under the closed notch answers with the same actions as the panel.
    private var notchStripActions: NotchStripActions {
        NotchStripActions(
            joinMeeting: { [weak self] url in self?.openMeetingURL(url) ?? false },
            startRecording: { [weak self] in self?.beginRecording() },
            dismissPrompt: { [weak self] in self?.dismissMeetingLifecyclePrompt() },
            continueRecording: { [weak self] in self?.continueRecordingAfterMeetingSignal() },
            confirmMeetingEnded: { [weak self] in self?.confirmMeetingEnded() },
            openStoredMeeting: { [weak self] meeting in
                self?.openStoredMeeting(meeting)
                self?.presentNotch(followPointer: false)
            },
            recoverFromFailure: { [weak self] failure in self?.recover(from: failure) },
            allowDictationAccess: { [weak self] failure in self?.allowDictationAccess(for: failure) },
            restartToUpdate: { [weak self] in self?.updateCoordinator.restartToUpdate() },
            dismissUpdateReady: { [weak self] in self?.appState.dismissUpdateReady() },
            acknowledgeUpdateDuringRecording: { [weak self] in self?.appState.acknowledgeUpdateDuringRecording() },
            showReleaseNotes: { [weak self] version in self?.updateCoordinator.showReleaseNotes(version) },
            takeScreenshot: { [weak self] in self?.takeRecordingScreenshot() }
        )
    }

    private var desktopController: DesktopWindowController?
    private var desktopOpenObserver: NSObjectProtocol?
    private var desktopSettingsObserver: NSObjectProtocol?

    func showDesktop(section: DesktopSection? = nil, category: SettingsCategory? = nil) {
        if desktopController == nil {
            desktopController = DesktopWindowController(delegate: self)
        }
        desktopController?.present(section: section, category: category)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDesktop()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let meetingID = ReminderTaskMapper.meetingID(from: url) {
                openMeetingFromDeepLink(id: meetingID)
                return
            }
        }
    }

    private func openMeetingFromDeepLink(id: UUID) {
        if let meeting = appState.storedMeetings.first(where: { $0.id == id }) {
            showDesktop(section: .meetings)
            openStoredMeeting(meeting)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            guard let meeting = try? await self.meetingRepository.load(id: id) else {
                self.showDesktop(section: .meetings)
                return
            }
            self.showDesktop(section: .meetings)
            self.openStoredMeeting(meeting)
        }
    }

    func desktopSettings(category: SettingsCategory = .general) -> some View {
            SettingsView(
                onRequestMicrophoneAccess: self.requestMicrophoneAccess,
                onRequestSystemAudioAccess: self.requestSystemAudioAccess,
                onRequestAccessibilityAccess: self.requestAccessibilityAccess,
                onOpenAccessibilitySettings: self.openAccessibilitySettings,
                onOpenSystemSettings: self.openSystemSettings,
                onRelaunchApplication: self.relaunchApplication,
                onRefreshPermissions: {
                    self.refreshAudioPermissions()
                    self.refreshAccessibilityPermission()
                    self.refreshCalendar()
                },
                onRequestCalendarAccess: self.requestCalendarAccess,
                onRefreshCalendar: self.refreshCalendar,
                onOpenCalendarSettings: self.openCalendarPrivacySettings,
                onOpenInternetAccounts: self.openInternetAccountsSettings,
                onLoadGeneralSettings: self.loadGeneralSettings,
                onSaveGeneralSettings: self.saveGeneralSettings,
                onLoadMicrophoneSettings: self.loadMicrophoneSettings,
                onSaveMicrophoneSelection: self.saveMicrophoneSelection,
                onOpenDataDirectory: self.openDataDirectory,
                onDeleteAllData: self.deleteAllData,
                onResetOnboarding: self.resetOnboarding,
                onLoadTranscriptionSettings: self.loadTranscriptionSettings,
                onSaveTranscriptionSettings: { [weak self] language, key, engine in
                    await self?.saveTranscriptionSettings(languageCode: language, apiKey: key, engine: engine)
                        ?? .failed(.provider("The app is quitting.", credentialsInvalid: false))
                },
                onDeleteTranscriptionAPIKey: { [weak self] engine in
                    await self?.deleteTranscriptionAPIKey(engine: engine) ?? .failed(message: "The app is quitting.")
                },
                openAISettings: self.openAISettingsActions,
                crenelSettings: self.crenelSettingsActions,
                notificationService: self.meetingNotifications,
                initialCategory: category
            )
            .environmentObject(self.appState)
    }

    func loadDesktopMeeting(_ meeting: StoredMeeting) async throws -> MeetingDetailContent {
        let transcript = try await meetingRepository.loadTranscription(for: meeting.id)
        let markdown = try await meetingRepository.loadMarkdown(for: meeting.id)
        let audio = await meetingRepository.audioFileURL(for: meeting)
        return MeetingDetailContent(meeting: meeting, storedTranscription: transcript,
            markdown: markdown, audioURL: audio)
    }

    func desktopAudioURL(for meeting: StoredMeeting) async -> URL {
        await meetingRepository.audioFileURL(for: meeting)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Hud.registerFonts()
        // XCTest must not start real calendar/account/audio services or drain user queues.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              NSClassFromString("XCTestCase") == nil else { return }
        // Start keeping the recording level history now, so a recording begun from the
        // strip has its chart before the panel is first opened.
        _ = appState.todayFlowMemory
        #if DEBUG
        installPerformanceProbe()
        installSimulatedUpdater()
        #endif
        updateCoordinator.announceIfUpdated()
        #if !DEBUG
        // Debug builds run from DerivedData on purpose.
        ApplicationsMover.offerIfNeeded()
        startSparkle()
        #endif
        desktopSettingsObserver = NotificationCenter.default.addObserver(
            forName: .openDesktopSettings, object: nil, queue: .main
        ) { [weak self] notification in
            let category = (notification.userInfo?["category"] as? String).flatMap(SettingsCategory.init(rawValue:))
            Task { @MainActor in self?.showDesktop(section: .settings, category: category) }
        }
        desktopOpenObserver = NotificationCenter.default.addObserver(
            forName: .openDesktopWorkspace, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.showDesktop() } }
        MultipartFormFileBuilder.removeStaleUploadBodies()
        BrowserBridgeCleanup.removeLeftovers()
        configureMeetingSessionCoordinator()
        microphoneGateHotKey.start { [weak self] in
            self?.toggleMeetingMicrophoneGate()
        }
        meetingNotifications.onOpenMeeting = { [weak self] url in self?.openMeetingURL(url) }
        configureMeetingMonitor()
        configureNotchInteraction()
        configureWorkspacePowerEvents()
        configureMicrophoneDevices()
        refreshAudioPermissions()
        refreshAccessibilityPermission()
        loadStoredMeetings()
        startPeriodicRetentionCleanup()
        loadInitialPreferences()

        Task {
            guard let screen = resolvedActiveNotchScreen(preferPhysicalNotch: true) else { return }
            await notch.compact(on: screen)
        }
    }

    private static var isRunningUnderTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        launchPendingRelaunchIfNeeded()
        guard !Self.isRunningUnderTests else { return }
        // Fn's own system action must work again while Crenel is not running.
        FnKeySystemActionGuard().update(dictationEnabled: false, trigger: .fnHold)
        recordingTask?.cancel()
        terminationCleanupTask?.cancel()
        retentionCleanupTask?.cancel()
        processingTask?.cancel()
        permissionRefreshTask?.cancel()
        accessibilityPermissionTask?.cancel()
        meetingDetailTask?.cancel()
        transientStatusTask?.cancel()
        meetingAutoStopTask?.cancel()
        setupCoordinator.stopWatching()
        dictationCoordinator.stop()
        taskCoordinator.stop()
        notchHoverController.cancel()
        notchHoverObservation = nil
        screenParametersObservation = nil
        workspaceWillSleepObservation = nil
        workspaceDidWakeObservation = nil
        workspaceTerminationObservation = nil
        workspaceScreensDidWakeObservation = nil
        workspaceSessionDidResignObservation = nil
        workspaceSessionDidBecomeObservation = nil
        if let desktopSettingsObserver { NotificationCenter.default.removeObserver(desktopSettingsObserver) }
        if let desktopOpenObserver { NotificationCenter.default.removeObserver(desktopOpenObserver) }
        desktopSettingsObserver = nil
        desktopOpenObserver = nil
        for observer in debugObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        debugObservers.removeAll()
        meetingMonitor.stop()
        Task { await meetingSessionCoordinator.stop() }
        microphoneDeviceService.stopMonitoring()
        microphoneGateHotKey.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshAudioPermissions(recheckingFor: .seconds(3))
        refreshAccessibilityPermission()
        // Coming back from System Settings: show a calendar grant now, not at the next poll.
        setupCoordinator.refresh()
        Task { await meetingMonitor.refresh() }
    }

    private func configureWorkspacePowerEvents() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceWillSleepObservation = center.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.systemWillSleep()
            }
        workspaceDidWakeObservation = center.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.systemDidWake()
            }
        // Display sleep alone is common during a call. Actual system sleep and
        // user-session deactivation still close the gate and finalize.
        workspaceTerminationObservation = center.publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "us.zoom.xos" else { return }
                let pid = app.processIdentifier
                Task { await self?.meetingSessionCoordinator.zoomTerminated(processID: pid) }
            }
        workspaceScreensDidWakeObservation = center.publisher(
            for: NSWorkspace.screensDidWakeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.systemDidWake()
        }
        workspaceSessionDidResignObservation = center.publisher(
            for: NSWorkspace.sessionDidResignActiveNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.systemWillSleep(reason: .sessionInactive)
        }
        workspaceSessionDidBecomeObservation = center.publisher(
            for: NSWorkspace.sessionDidBecomeActiveNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.systemDidWake()
        }
    }

    private func systemWillSleep(reason: AppLogger.StopReason = .systemSleep) {
        switch appState.meetingFlow.phase {
        case .recording:
            recordingCoordinator.failClosedForSystemInterruption()
            presentNotch(followPointer: false)
            stopRecordingFlow(reason: reason)
        case .preparingRecording:
            cancelRecordingFlow()
        default:
            break
        }
    }

    private func systemDidWake() {
        refreshAudioPermissions(recheckingFor: .seconds(3))
        refreshAccessibilityPermission(recheckingFor: .seconds(3))
        microphoneDeviceService.startMonitoring()
        Task { [weak self] in
            await self?.meetingSessionCoordinator.refresh()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard appState.requiresTerminationConfirmation else {
            return .terminateNow
        }

        AppLogger.terminationRequiresConfirmation(phase: appState.meetingFlow.phase)

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = appState.meetingFlow.isRecording
            ? "Recording in progress"
            : "Meeting is still processing"
        alert.informativeText = "If you quit now, the current work will stop."
        alert.addButton(withTitle: "Stop and Quit")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else {
            return .terminateCancel
        }

        logRecordingStop(.quit)
        recordingTask?.cancel()
        // Processing is not cancelled here: a cancelled job is marked failed and is not
        // retried, while a job still running at exit is restored as queued on next launch.
        appState.cancelCurrentFlow()
        terminationCleanupTask = Task { [weak self] in
            guard let self else {
                NSApp.reply(toApplicationShouldTerminate: true)
                return
            }
            await self.recordingCoordinator.cancel()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func showCrenel() {
        presentNotch(followPointer: true)
    }

    func startManualRecording() {
        beginRecording()
        presentNotch(followPointer: true)
    }

    func toggleMeetingMicrophoneGate() {
        guard appState.meetingFlow.isRecording, !appState.recordingCaptureStatus.isPaused,
              let gate = appState.meetingMicrophoneGate else { return }
        recordingCoordinator.setManualMicrophoneState(gate.nextManualState)
        presentNotch(followPointer: false)
    }

    func refreshCalendar() {
        Task {
            await meetingMonitor.refresh()
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }

    func requestMicrophoneAccess() {
        Task { [weak self] in
            guard let self else { return }
            let snapshot = await self.audioPermissionService.requestMicrophoneAccess()
            self.appState.updateAudioCapturePermissions(snapshot)
        }
    }

    func requestSystemAudioAccess() {
        Task { [weak self] in
            guard let self else { return }
            let snapshot = await self.audioPermissionService.requestSystemAudioAccess()
            self.appState.updateAudioCapturePermissions(snapshot)
            if snapshot.systemAudio.requiresSystemSettings {
                self.openSystemSettings(for: .systemAudio)
            } else {
                self.refreshAudioPermissions(recheckingFor: .seconds(3))
            }
        }
    }

    func requestAccessibilityAccess() {
        let granted = SystemAccessibilityAuthorizer().isTrusted(prompt: true)
        appState.updateAccessibilityPermission(granted: granted)
        refreshAccessibilityPermission(recheckingFor: .seconds(5))
    }

    /// The dictation strip's Allow: the system dialog when macOS still can ask, otherwise the
    /// exact Privacy pane. Accessibility's prompt also adds Crenel to that pane's list, which
    /// is missing until the app has asked once.
    func allowDictationAccess(for failure: DictationFailure) {
        NSApp.activate()
        switch failure {
        case .accessibilityPermissionMissing:
            requestAccessibilityAccess()
            openAccessibilitySettings()
        case .microphonePermissionDenied:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                Task { _ = await AVCaptureDevice.requestAccess(for: .audio); self.refreshAudioPermissions() }
            } else {
                openSystemSettings(for: .microphone)
            }
        case .inputMonitoringPermissionMissing:
            dictationCoordinator.requestInputMonitoringAccess()
        default:
            showDesktop(section: .settings, category: .dictation)
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func refreshAccessibilityPermission(recheckingFor duration: Duration? = nil) {
        appState.updateAccessibilityPermission(
            granted: SystemAccessibilityAuthorizer().isTrusted(prompt: false)
        )
        accessibilityPermissionTask?.cancel()
        accessibilityPermissionTask = nil
        guard let duration else { return }
        accessibilityPermissionTask = Task { [weak self] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: duration)
            while !Task.isCancelled, clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                let granted = SystemAccessibilityAuthorizer().isTrusted(prompt: false)
                self.appState.updateAccessibilityPermission(granted: granted)
                if granted {
                    await self.meetingSessionCoordinator.refresh()
                    return
                }
            }
        }
    }

    func relaunchApplication() {
        pendingRelaunchURL = Bundle.main.bundleURL
        NSApp.terminate(nil)
    }

    private func launchPendingRelaunchIfNeeded() {
        guard let applicationURL = pendingRelaunchURL else { return }
        pendingRelaunchURL = nil

        do {
            try applicationRelauncher.prepareRelaunch(applicationURL: applicationURL)
        } catch {
            AppLogger.permissionOperationFailed(operation: "relaunch")
        }
    }

    func openSystemSettings(for source: AudioSourceKind) {
        let pane = switch source {
        case .microphone:
            "Privacy_Microphone"
        case .systemAudio:
            "Privacy_AudioCapture"
        }
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func loadTranscriptionSettings() async -> TranscriptionSettingsSnapshot {
        let preferences = (try? await appSettingsRepository.load()) ?? .default
        let hasKey = ((try? await apiKeyRepository.apiKey()) ?? nil) != nil
        let hasDeepgramKey = ((try? await deepgramKeys.apiKey()) ?? nil) != nil
        return TranscriptionSettingsSnapshot(
            languageCode: preferences.transcription.languageCode,
            hasStoredAPIKey: hasKey,
            hasStoredDeepgramKey: hasDeepgramKey
        )
    }

    func loadGeneralSettings() async -> GeneralSettingsSnapshot {
        let preferences = (try? await appSettingsRepository.load()) ?? .default
        return GeneralSettingsSnapshot(
            reminderLeadTime: preferences.reminderLeadTime,
            isCalendarEnabled: preferences.isCalendarEnabled,
            launchAtLogin: launchAtLoginService.isConfigured,
            meetingRetentionPolicy: preferences.meetingRetentionPolicy,
            selectedCalendarIDs: preferences.selectedCalendarIDs
        )
    }

    func loadMicrophoneSettings() async -> MicrophoneSettingsSnapshot {
        let preferences = (try? await appSettingsRepository.load()) ?? .default
        return MicrophoneSettingsSnapshot(
            devices: await microphoneDeviceService.currentDevices(),
            selectedDeviceID: preferences.selectedMicrophoneID
        )
    }

    func saveMicrophoneSelection(_ deviceID: String?) async -> SettingsActionResult {
        let devices = await microphoneDeviceService.currentDevices()
        if let deviceID, !devices.contains(where: { $0.id == deviceID }) {
            return .failed(message: "The selected microphone is no longer connected. Refresh the list.")
        }

        do {
            var preferences = try await appSettingsRepository.load()
            preferences.selectedMicrophoneID = deviceID
            try await appSettingsRepository.save(preferences)
            appState.updateSelectedMicrophoneID(deviceID)
            return .succeeded(message: deviceID == nil ? "The system default will be used." : "Microphone saved.")
        } catch {
            AppLogger.persistenceFailed(operation: "save-microphone-settings", error: error)
            return .failed(message: "Couldn't save the microphone. Try again.")
        }
    }

    func saveGeneralSettings(
        _ snapshot: GeneralSettingsSnapshot
    ) async -> SettingsActionResult {
        guard (60...(60 * 60)).contains(snapshot.reminderLeadTime) else {
            return .failed(message: "Reminder time must be between 1 and 60 minutes.")
        }

        do {
            var preferences = try await appSettingsRepository.load()
            try launchAtLoginService.setEnabled(snapshot.launchAtLogin)
            preferences.reminderLeadTime = snapshot.reminderLeadTime
            preferences.isCalendarEnabled = snapshot.isCalendarEnabled
            preferences.selectedCalendarIDs = snapshot.selectedCalendarIDs
            preferences.launchAtLogin = snapshot.launchAtLogin
            preferences.meetingRetentionPolicy = snapshot.meetingRetentionPolicy
            try await appSettingsRepository.save(preferences)
            applyRuntimePreferences(preferences)
            await runRetentionCleanup()

            return .succeeded(
                message: launchAtLoginService.requiresApproval
                    ? "Approve Open at Login in System Settings."
                    : nil
            )
        } catch {
            AppLogger.persistenceFailed(operation: "save-general-settings", error: error)
            return .failed(message: "Couldn't save general settings. Try again.")
        }
    }

    func openDataDirectory() {
        do {
            let layout = try AppStorageLayout.applicationSupport()
            try layout.createDirectories()
            NSWorkspace.shared.open(layout.root)
        } catch {
            AppLogger.persistenceFailed(operation: "open-data-directory", error: error)
        }
    }

    func resetOnboarding() async -> SettingsActionResult {
        do {
            var preferences = try await appSettingsRepository.load()
            preferences.hasCompletedOnboarding = false
            try await appSettingsRepository.save(preferences)
            presentOnboarding()
            return .succeeded()
        } catch {
            AppLogger.persistenceFailed(operation: "reset-onboarding", error: error)
            return .failed(message: "Couldn't restart onboarding.")
        }
    }

    func deleteAllData() async -> SettingsActionResult {
        guard editingMeetingIDs.isEmpty, !appState.requiresTerminationConfirmation else {
            return .failed(message: "You can't delete all data while recording or processing.")
        }

        processingTask?.cancel()
        if let processingTask {
            await processingTask.value
        }
        self.processingTask = nil
        processingRestartRequested = false
        meetingMonitor.stop()
        appState.dismissMeetingDetail()

        meetingNotifications.update(meetings: [], leadTime: notificationLeadTime, enabled: false)
        var keychainDeletionFailed = false
        do { try await LegacyGoogleCalendarCleanup.removeStoredGrant() }
        catch { keychainDeletionFailed = true }
        do { try await openAIKeys.deleteAPIKey() }
        catch { keychainDeletionFailed = true }
        do { try await KeychainAPIKeyRepository(service: KeychainAPIKeyRepository.anthropicService).deleteAPIKey() }
        catch { keychainDeletionFailed = true }
        do { try await deepgramKeys.deleteAPIKey() }
        catch { keychainDeletionFailed = true }
        do {
            try await apiKeyRepository.deleteAPIKey()
        } catch {
            keychainDeletionFailed = true
            AppLogger.persistenceFailed(operation: "delete-transcription-key", error: error)
        }

        do {
            // Release Fn guard BEFORE wiping UserDefaults so macOS restores the user's real 🌐 setting.
            dictationCoordinator.releaseFnKeyGuard()
            retentionCleanupTask?.cancel()
            retentionCleanupTask = nil
            agentWindowController?.window?.close()
            agentWindowController = nil

            do {
                try launchAtLoginService.setEnabled(false)
            } catch {
                AppLogger.persistenceFailed(operation: "disable-launch-at-login", error: error)
            }
            if let identifier = Bundle.main.bundleIdentifier {
                UserDefaults.standard.removePersistentDomain(forName: identifier)
            }
            // Prevent LegacyIdentityMigration from re-importing old gad.MeetingNotch defaults on next launch.
            LegacyIdentityMigration.markCompleted()

            dictationCoordinator.controller.reset()
            try await taskCoordinator.repository.reset()
            appliedTaskStorage = nil
            await appSettingsRepository.reset()

            let layout = try AppStorageLayout.applicationSupport()
            if FileManager.default.fileExists(atPath: layout.root.path) {
                try FileManager.default.removeItem(at: layout.root)
            }
            try layout.createDirectories()
            try await processingQueue.removeAll()
            appState.resetPersistedContent()
            applyRuntimePreferences(.default)
            startPeriodicRetentionCleanup()
            presentOnboarding()

            if keychainDeletionFailed {
                return .failed(
                    message: "Local data was deleted, but at least one Keychain key remains. Try again."
                )
            }
            return .succeeded(message: "All meetings, tasks, settings and API keys on this Mac were deleted. Tasks already in Reminders stay in the Crenel list there.")
        } catch {
            AppLogger.persistenceFailed(operation: "delete-all-data", error: error)
            return .failed(message: "Couldn't delete all data. Try again.")
        }
    }

    func saveTranscriptionSettings(
        languageCode: String?,
        apiKey: String?,
        engine: MeetingTranscriptionEngine
    ) async -> TranscriptionSettingsSaveResult {
        do {
            let normalizedInput = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
            let newKey = normalizedInput.flatMap { $0.isEmpty ? nil : $0 }
            if let newKey {
                switch engine {
                case .elevenLabs:
                    try await ElevenLabsAPIKeyValidator().validate(newKey)
                    try await apiKeyRepository.saveAPIKey(newKey)
                case .deepgram:
                    try await DeepgramAPIKeyValidator().validate(newKey)
                    try await deepgramKeys.saveAPIKey(newKey)
                case .onDevice:
                    break
                }
            }

            try await appSettingsRepository.update { preferences in
                preferences.transcription.languageCode = languageCode
            }
            // Only the language changed: nothing to verify, nothing to retry.
            guard newKey != nil else { return .saved(retriedJobCount: 0) }

            let retriedJobs = try await processingQueue.retryFailed(
                failure: .authentication
            )
            retriedJobs.forEach(appState.upsertProcessingJob)
            if !retriedJobs.isEmpty {
                startProcessingQueue()
            }
            return .saved(retriedJobCount: retriedJobs.count)
        } catch {
            let normalized = TranscriptionErrorNormalizer.normalize(error)
            return .failed(normalized.appFailure)
        }
    }

    var crenelSettingsActions: CrenelSettingsActions {
        let anthropicKeys = KeychainAPIKeyRepository(service: KeychainAPIKeyRepository.anthropicService)
        return CrenelSettingsActions(
            load: { [weak self] in await self?.loadCrenelPreferences() ?? .default },
            save: { [weak self] preferences in
                await self?.saveCrenelPreferences(preferences) ?? .failed(message: "The app is quitting.")
            },
            hasAnthropicKey: { ((try? await anthropicKeys.apiKey()) ?? nil) != nil },
            saveAnthropicKey: { [weak self] key in
                let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return .failed(message: "Key can't be empty.") }
                do {
                    try await AnthropicAPIKeyValidator().validate(trimmed)
                    try await anthropicKeys.saveAPIKey(trimmed)
                    await self?.reapplyAgentProvider()
                    return .succeeded(message: "Anthropic key saved to Keychain.")
                } catch let error as AgentError {
                    return .failed(message: error.errorDescription ?? "Couldn't validate the Anthropic key.")
                } catch {
                    return .failed(message: "Couldn't save the key.")
                }
            },
            deleteAnthropicKey: { [weak self] in
                do {
                    try await anthropicKeys.deleteAPIKey()
                    await self?.reapplyAgentProvider()
                    return .succeeded(message: "Anthropic key removed.")
                } catch {
                    return .failed(message: "Couldn't remove the key.")
                }
            },
            onDeviceModelStatus: {
                if case .unavailable(let reason) = FoundationModelsProvider().availability {
                    return reason.message
                }
                return nil
            }
        )
    }

    var openAISettingsActions: OpenAISettingsActions {
        OpenAISettingsActions(
            hasKey: { [weak self] in (try? await self?.openAIKeys.apiKey()) != nil },
            save: { [weak self] key in
                guard let self else { return .failed(message: "The app is quitting.") }
                do {
                    try await OpenAIMeetingSummaryService(keys: self.openAIKeys).validate(apiKey: key)
                    try await self.openAIKeys.saveAPIKey(key)
                    await self.reapplyAgentProvider()
                    return .succeeded(message: "OpenAI connected. New meetings will be summarized automatically.")
                } catch {
                    return .failed(message: (error as? MeetingAnalysisError)?.errorDescription ?? "Couldn't save the key to Keychain.")
                }
            },
            disconnect: { [weak self] in
                do {
                    try await self?.openAIKeys.deleteAPIKey()
                    await self?.reapplyAgentProvider()
                    return .succeeded(message: "OpenAI disconnected. Your recordings are kept.")
                } catch { return .failed(message: "Couldn't remove the key.") }
            }
        )
    }

    func deleteTranscriptionAPIKey(engine: MeetingTranscriptionEngine) async -> SettingsActionResult {
        do {
            switch engine {
            case .elevenLabs:
                try await apiKeyRepository.deleteAPIKey()
                return .succeeded(message: "ElevenLabs disconnected.")
            case .deepgram:
                try await deepgramKeys.deleteAPIKey()
                return .succeeded(message: "Deepgram disconnected.")
            case .onDevice:
                return .succeeded()
            }
        } catch {
            AppLogger.persistenceFailed(operation: "delete-transcription-key", error: error)
            return .failed(message: "Couldn't remove the API key from Keychain.")
        }
    }

    private func configureMeetingMonitor() {
        meetingMonitor.onAccessStateChange = { [weak self] state in
            self?.appState.updateCalendarAccessState(state)
        }

        meetingMonitor.onIntegrationSnapshotChange = { [weak self] snapshot in
            self?.appState.updateCalendarIntegrationSnapshot(snapshot)
        }

        meetingMonitor.onRefreshStateChange = { [weak self] isRefreshing in
            self?.appState.updateCalendarRefreshState(isRefreshing: isRefreshing)
        }

        meetingMonitor.onMeetingsChange = { [weak self] meetings in
            guard let self else { return }
            self.appState.updateUpcomingMeetings(meetings)
            self.meetingNotifications.update(meetings: meetings.filter(\.isReminderCandidate), leadTime: self.notificationLeadTime, enabled: self.calendarEnabled)
        }

        meetingMonitor.onSnapshotChange = { [weak self] snapshot, shouldPresent in
            guard let self else { return }
            Task {
                await self.meetingSessionCoordinator.updateCalendarMeeting(
                    snapshot.nextMeeting
                )
            }
            let willPresent = self.appState.applyMeetingSnapshot(
                snapshot,
                shouldPresent: shouldPresent
            )
            guard willPresent else { return }
            self.presentMeetingReminder()
        }
    }

    private func configureMeetingSessionCoordinator() {
        Task { [weak self] in
            guard let self else { return }
            await self.meetingSessionCoordinator.start { [weak self] snapshot in
                await self?.receiveMeetingSessionDetection(snapshot)
            }
        }
    }

    private func receiveMeetingSessionDetection(
        _ snapshot: MeetingSessionDetectionSnapshot
    ) {
        appState.updateMeetingSessionDetection(snapshot)
        recordingCoordinator.updateMicrophoneGate(from: snapshot)
        let decision = meetingLifecyclePolicy.evaluate(
            snapshot.session,
            isRecording: appState.meetingFlow.isRecording,
            canOfferRecording: canOfferDetectedRecording,
            allowsAutomaticStop: recordingCoordinator.hasScopedZoomRecording && snapshot.permitsExitCountdown
        )
        applyMeetingLifecycleDecision(decision)
    }

    private var canOfferDetectedRecording: Bool {
        switch appState.meetingFlow {
        case .idle, .upcomingMeeting:
            true
        default:
            false
        }
    }

    private func applyMeetingLifecycleDecision(
        _ decision: MeetingSessionLifecycleDecision
    ) {
        switch decision {
        case .none:
            return
        case .dismiss:
            meetingAutoStopTask?.cancel()
            meetingAutoStopTask = nil
            appState.dismissMeetingLifecyclePrompt()
        case .present(let prompt):
            meetingAutoStopTask?.cancel()
            meetingAutoStopTask = nil
            appState.presentMeetingLifecyclePrompt(prompt)
            // The prompt is a strip under the closed notch; it never opens the panel.
            notch.pulse()
            guard case .autoStop(_, _, let deadline) = prompt else { return }
            let recordingID = recordingCoordinator.activeRecording?.directory
            meetingAutoStopTask = Task { [weak self] in
                let delay = max(0, deadline.timeIntervalSinceNow)
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                await self.meetingSessionCoordinator.refresh()
                guard !Task.isCancelled, let recordingID,
                      self.recordingCoordinator.activeRecording?.directory == recordingID,
                      let current = self.appState.meetingSessionDetection,
                      current.session.id == prompt.sessionID, current.session.state == .ended,
                      current.permitsExitCountdown,
                      self.appState.meetingLifecyclePrompt == prompt,
                      self.appState.meetingFlow.isRecording else {
                    return
                }
                _ = self.meetingLifecyclePolicy.confirmEnd(sessionID: prompt.sessionID)
                self.appState.dismissMeetingLifecyclePrompt()
                self.meetingAutoStopTask = nil
                self.stopRecordingFlow(reason: .zoomExit)
            }
        }
    }

    private func dismissMeetingLifecyclePrompt() {
        applyMeetingLifecycleDecision(
            meetingLifecyclePolicy.dismissRecordingOffer()
        )
    }

    private func continueRecordingAfterMeetingSignal() {
        guard let prompt = appState.meetingLifecyclePrompt else { return }
        applyMeetingLifecycleDecision(
            meetingLifecyclePolicy.continueRecording(sessionID: prompt.sessionID)
        )
    }

    private func confirmMeetingEnded() {
        guard let prompt = appState.meetingLifecyclePrompt else { return }
        applyMeetingLifecycleDecision(
            meetingLifecyclePolicy.confirmEnd(sessionID: prompt.sessionID)
        )
        stopRecordingFlow(reason: .confirmedByUser)
    }

    private func configureMicrophoneDevices() {
        microphoneDeviceService.onDevicesChange = { [weak self] devices in
            self?.appState.updateAvailableMicrophones(devices)
        }
        microphoneDeviceService.startMonitoring()
    }

    private func loadInitialPreferences() {
        Task { [weak self] in
            guard let self else { return }
            var preferences: AppPreferences
            do { preferences = try await self.appSettingsRepository.load() }
            catch {
                AppLogger.persistenceFailed(operation: "load-preferences", error: error)
                self.preferencesUnreadable()
                return
            }
            let actualLaunchAtLogin = self.launchAtLoginService.isConfigured
            if preferences.launchAtLogin != actualLaunchAtLogin {
                preferences.launchAtLogin = actualLaunchAtLogin
                try? await self.appSettingsRepository.save(preferences)
            }
            self.applyRuntimePreferences(preferences)
            // Builds before the unified setup could leave Calendar/Reminders never asked
            // (or silently refused); show the one-screen setup once to existing users too.
            if !preferences.hasCompletedOnboarding || !UserDefaults.standard.bool(forKey: Self.unifiedSetupShownKey) {
                self.presentOnboarding()
            }
        }
    }

    /// Settings that can't be read keep meeting processing paused, so nothing goes to a
    /// provider the user didn't choose. Tasks still open from this Mac, and the user is told
    /// why and offered a reset to the on-device defaults.
    private func preferencesUnreadable() {
        if appliedTaskStorage == nil {
            appliedTaskStorage = .local
            taskCoordinator.start(preferReminders: false)
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Crenel couldn't read its settings"
        alert.informativeText = "Meeting processing and dictation are paused so nothing is sent with the wrong provider. Reset settings to start again with on-device defaults. A copy of the old settings is kept."
        alert.addButton(withTitle: "Reset Settings")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.appSettingsRepository.discardUnreadableSettings()
            self.loadInitialPreferences()
        }
    }

    private func applyRuntimePreferences(_ preferences: AppPreferences) {
        calendarEnabled = preferences.isCalendarEnabled
        notificationLeadTime = preferences.reminderLeadTime
        appState.isCalendarEnabled = preferences.isCalendarEnabled
        appState.updateSelectedMicrophoneID(preferences.selectedMicrophoneID)
        meetingMonitor.configure(
            isEnabled: preferences.isCalendarEnabled,
            reminderLeadTime: preferences.reminderLeadTime,
            selectedCalendarIDs: preferences.selectedCalendarIDs
        )
        applyCrenelPreferences(preferences)
    }

    private func applyCrenelPreferences(_ preferences: AppPreferences) {
        refreshMeetingAgentTool(preferred: preferences.crenel.agent.provider)
        if agentWindowController != nil {
            let model = agentWorkspaceModel
            Task { await model.reloadPreferences() }
        }
        var appliedInitial = false
        agentResolution.apply(preferences.crenel, microphoneID: preferences.selectedMicrophoneID) { [weak self] crenel, microphoneID in
            if !appliedInitial {
                appliedInitial = true
                self?.dictationCoordinator.apply(crenel, microphoneID: microphoneID)
            } else {
                self?.dictationCoordinator.updateAgentPreferences(crenel.agent)
            }
        }
        let storage = preferences.crenel.taskStorage
        if appliedTaskStorage == nil {
            appliedTaskStorage = storage
            taskCoordinator.start(preferReminders: storage == .reminders)
        } else if appliedTaskStorage != storage {
            appliedTaskStorage = storage
            Task { await self.taskCoordinator.activate(preferReminders: storage == .reminders) }
        }
    }

    // MARK: Screenshots and "Continue in agent"

    private let screenshotter: any ScreenshotCapturing = ScreenCaptureKitScreenshotter()
    private var screenshotTask: Task<Void, Never>?

    /// The notch's screenshot knob: every display, saved with the running recording at its
    /// time on the transcript's clock.
    func takeRecordingScreenshot() {
        guard appState.meetingFlow.isRecording, !appState.recordingCaptureStatus.isPaused, screenshotTask == nil,
              let recording = recordingCoordinator.activeRecording else { return }
        guard screenshotter.hasAccess() else {
            // First time: the system prompt. After a refusal: System Settings.
            if !screenshotter.requestAccess() {
                appState.screenshotFailed("Allow Crenel in Screen Recording, then try again")
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            return
        }
        let offset = Date().timeIntervalSince(recording.startedAt)
        let screenshotter = self.screenshotter
        screenshotTask = Task { [weak self] in
            defer { self?.screenshotTask = nil }
            do {
                let images = try await screenshotter.captureDisplays()
                // The recording may have stopped while the screen was read; its folder is
                // then being saved or gone.
                guard let self, self.recordingCoordinator.activeRecording?.directory == recording.directory else { return }
                try MeetingScreenshotStore.append(images, offset: offset, to: recording.directory)
                self.appState.screenshotSaved()
            } catch {
                AppLogger.recordingOperationFailed(operation: "screenshot", error: error)
                self?.appState.screenshotFailed("Couldn’t take the screenshot")
            }
        }
    }

    /// Finds Claude Code or Codex off the main thread; the login-shell lookup can take seconds.
    private func refreshMeetingAgentTool(preferred: AgentProviderKind) {
        Task { [weak self] in
            let tool = await Task.detached(priority: .utility) {
                MeetingAgentLauncher.resolveTool(preferred: preferred)?.tool
            }.value
            self?.appState.updateMeetingAgentTool(tool)
        }
    }

    // MARK: Agent window

    private lazy var agentChatStore = AgentChatStore(meetingsDirectory: { [meetingRepository] in
        await meetingRepository.meetingsDirectoryURL()
    })

    private lazy var agentWorkspaceModel: AgentWorkspaceModel = {
        let repository = meetingRepository
        return AgentWorkspaceModel(AgentWorkspaceModel.Dependencies(
            store: agentChatStore,
            meetingFolder: { await repository.meetingDirectoryURL(for: $0) },
            loadPreferences: { [weak self] in await self?.loadCrenelPreferences().agent ?? .default },
            loadTranscription: { try? await repository.loadTranscription(for: $0) },
            openInTerminal: { [weak self] chat in self?.openChatInTerminal(chat) },
            revealFolder: { meetingID in
                Task { @MainActor in
                    let folder = await repository.meetingDirectoryURL(for: meetingID)
                    NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: "meeting.md")])
                }
            }
        ))
    }()

    private var agentWindowController: AgentWindowController?

    func showAgentWindow() {
        if agentWindowController == nil {
            agentWindowController = AgentWindowController(model: agentWorkspaceModel, appState: appState)
        }
        agentWindowController?.present()
    }

    /// "Continue in Agent": the Agent window, on this meeting's latest chat or a new one.
    func continueMeetingInAgent(_ meeting: StoredMeeting) {
        showAgentWindow()
        let model = agentWorkspaceModel
        Task { await model.open(meeting: meeting.id) }
    }

    /// The chat's tool in Terminal, fully interactive, in the meeting's folder.
    private func openChatInTerminal(_ chat: AgentChat) {
        Task { [weak self] in
            guard let self else { return }
            let tool = chat.tool
            guard let executable = await Task.detached(priority: .userInitiated, operation: { CLIToolLocator.locate(tool) }).value else { return }
            let folder = await self.meetingRepository.meetingDirectoryURL(for: chat.meetingID)
            let meeting = try? await self.meetingRepository.load(id: chat.meetingID)
            do {
                try MeetingAgentLauncher.launch(tool: tool, executable: executable, meetingFolder: folder,
                    workingDirectory: folder, title: meeting?.title ?? "Meeting",
                    screenshotCount: meeting?.screenshots?.count ?? 0)
            } catch {
                AppLogger.persistenceFailed(operation: "open-chat-in-terminal", error: error)
                self.showAgentLaunchAlert("Couldn’t open Terminal", "Try again from the chat’s menu.")
            }
        }
    }

    private func showAgentLaunchAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    /// A key was added or removed: `.automatic` may now resolve to a different provider.
    private func reapplyAgentProvider() async {
        let preferences = (try? await appSettingsRepository.load()) ?? .default
        applyCrenelPreferences(preferences)
    }

    func loadCrenelPreferences() async -> CrenelPreferences {
        ((try? await appSettingsRepository.load()) ?? .default).crenel
    }

    func saveCrenelPreferences(_ crenel: CrenelPreferences) async -> SettingsActionResult {
        do {
            let preferences = try await appSettingsRepository.update { $0.crenel = crenel }
            applyCrenelPreferences(preferences)
            return .succeeded(message: nil)
        } catch {
            AppLogger.persistenceFailed(operation: "save-crenel-settings", error: error)
            return .failed(message: "Couldn't save settings. Try again.")
        }
    }

    static let unifiedSetupShownKey = "crenel.unifiedSetupShown"

    private func presentOnboarding() {
        if let onboardingWindowController {
            onboardingWindowController.window?.presentAsRegularAppWindow()
            return
        }

        let hasCompletedBefore = UserDefaults.standard.bool(forKey: Self.unifiedSetupShownKey)
        let rootView = OnboardingView(
            setup: setupCoordinator,
            onComplete: { [weak self] in self?.completeOnboarding() },
            initialStep: hasCompletedBefore ? .setup : .welcome
        )
        .environmentObject(appState)
        .environment(\.crenelActions, crenelActions)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Crenel"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.setContentSize(OnboardingView.windowSize)
        window.isReleasedWhenClosed = false
        window.center()

        let controller = NSWindowController(window: window)
        onboardingWindowController = controller
        onboardingCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onboardingDidClose() }
        }
        setupCoordinator.onReturnFromSystem = { [weak self] in self?.bringOnboardingToFront() }
        // A menu-bar app's window falls behind other apps whenever focus moves (a
        // permission prompt, a click elsewhere). While setup is open Crenel behaves like a
        // regular app: it has a Dock icon, takes part in ⌘Tab and keeps its window.
        bringOnboardingToFront()
    }

    private func bringOnboardingToFront() {
        onboardingWindowController?.window?.presentAsRegularAppWindow()
    }

    private func onboardingDidClose() {
        if let onboardingCloseObserver {
            NotificationCenter.default.removeObserver(onboardingCloseObserver)
        }
        onboardingCloseObserver = nil
        onboardingWindowController = nil
        setupCoordinator.onReturnFromSystem = {}
        setupCoordinator.stopWatching()
        if desktopController?.window?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func completeOnboarding() {
        Task { [weak self] in
            guard let self else { return }
            do {
                UserDefaults.standard.set(true, forKey: Self.unifiedSetupShownKey)
                self.setupCoordinator.refresh()
                let preferences = try await self.appSettingsRepository.update {
                    $0.hasCompletedOnboarding = true
                }
                self.applyRuntimePreferences(preferences)
                self.onboardingWindowController?.close()
            } catch {
                AppLogger.persistenceFailed(operation: "complete-onboarding", error: error)
            }
        }
    }

    private func configureNotchInteraction() {
        // A strip holds buttons, so hovering it does not open the panel; a click on its
        // ears does.
        notch.onRequestExpand = { [weak self] in self?.presentNotch(followPointer: false) }
        notch.onRequestCompact = { [weak self] in
            guard let self else { return }
            if self.appState.isNotchPinned { self.toggleNotchPin() }
            self.notchHoverController.markCompact()
            Task { [weak self] in
                guard let self, let screen = self.resolvedActiveNotchScreen() else { return }
                await self.notch.compact(on: screen)
            }
        }
        notch.onDragBegan = { [weak self] in
            guard let self else { return }
            self.notchHoverController.markCompact()
            if self.appState.isNotchPinned { self.toggleNotchPin() }
        }
        notch.onDragEnded = { [weak self] point in self?.dropNotch(at: point) }
        notchHoverObservation = notch.$hoverIntent
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] isHovering in
                self?.notchHoverController.update(isHovering: isHovering)
            }

        screenParametersObservation = NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )
        .sink { [weak self] _ in
            self?.screenParametersDidChange()
        }
    }

    /// The notch was dragged and let go: it works on that screen from now on, and Crenel
    /// remembers the choice across restarts.
    private func dropNotch(at point: CGPoint) {
        guard let screen = notchScreenResolver.dropScreen(at: point) ?? resolvedActiveNotchScreen() else { return }
        notchScreenResolver.rememberPreferredScreen(screen)
        activeNotchScreen = screen
        updateNotchPanelPresentation(for: screen)
        notchHoverController.markCompact()
        Task { await notch.compact(on: screen) }
    }

    private func presentNotch(followPointer: Bool) {
        Task {
            await expandNotch(followPointer: followPointer)
        }
    }

    private func expandNotch(followPointer: Bool) async {
        let previousScreen = activeNotchScreen
        guard let targetScreen = followPointer
            ? (notchScreenResolver.presentationScreen() ?? resolvedActiveNotchScreen())
            : resolvedActiveNotchScreen() else { return }
        let needsRelocation = notchHoverController.presentationState == .expanded
            && !notchScreenResolver.isSameScreen(previousScreen, targetScreen)

        activeNotchScreen = targetScreen
        updateNotchPanelPresentation(for: targetScreen)
        notchHoverController.markExpanded()
        if needsRelocation {
            await notch.hide()
        }
        await notch.expand(on: targetScreen)
    }

    #if DEBUG
    /// Debug builds only: `gad.Crenel.debug.tabCycle` (a distributed notification) opens
    /// and pins the panel, then switches Today → Recordings → Tasks every 1.2 s for five
    /// rounds, marking each switch as a Points of Interest signpost. Lets a profiler
    /// measure tab switches the same way every time:
    ///
    ///     xcrun xctrace record --template SwiftUI --attach <pid> --time-limit 25s
    ///     swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("gad.Crenel.debug.tabCycle"), object: nil, deliverImmediately: true)'
    private func installSimulatedUpdater() {
        let updater = SimulatedAppUpdater()
        updater.onRelaunched = { [weak self] version in self?.updateCoordinator.showUpdated(version) }
        updateCoordinator.attach(updater)
        simulatedUpdater = updater
        debugObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("gad.Crenel.debug.update"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.updateCoordinator.checkForUpdates() }
        })
    }

    private func installPerformanceProbe() {
        debugObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("gad.Crenel.debug.tabCycle"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.runTabCycle() }
        })
    }

    private func runTabCycle() async {
        let signposter = OSSignposter(
            subsystem: Bundle.main.bundleIdentifier ?? "gad.Crenel",
            category: .pointsOfInterest
        )
        if !appState.isNotchPinned { toggleNotchPin() }
        await expandNotch(followPointer: false)
        try? await Task.sleep(for: .seconds(1.5))
        for _ in 0..<5 {
            for tab in AppState.PanelTab.allCases {
                signposter.emitEvent("Tab", "\(tab.rawValue)")
                appState.selectedTab = tab
                try? await Task.sleep(for: .seconds(1.2))
            }
        }
        appState.selectedTab = .meetings
        if appState.isNotchPinned { toggleNotchPin() }
    }
    #endif

    private func toggleNotchPin() {
        let isPinned = appState.toggleNotchPin()
        notch.setPinned(isPinned)
        notchHoverController.setPinned(isPinned, isHovering: notch.isHovering)
    }

    private func resolvedActiveNotchScreen(preferPhysicalNotch: Bool = false) -> NSScreen? {
        let resolved: NSScreen?
        if preferPhysicalNotch {
            resolved = notchScreenResolver.startupScreen()
        } else {
            resolved = notchScreenResolver.availableScreen(matching: activeNotchScreen)
        }

        guard let screen = resolved ?? NSScreen.main ?? NSScreen.screens.first else {
            activeNotchScreen = nil
            return nil
        }
        activeNotchScreen = screen
        updateNotchPanelPresentation(for: screen)
        return screen
    }

    private func updateNotchPanelPresentation(for screen: NSScreen) {
        let hasPhysicalNotch = notchScreenResolver.hasPhysicalNotch(screen)
        let viewport = NotchHostViewport(screen: screen)
        appState.updateNotchPanelPresentation(
            availableSize: viewport.availableSize,
            hasPhysicalNotch: hasPhysicalNotch
        )
    }

    private func screenParametersDidChange() {
        // A display came or went: the notch goes to the screen the user chose when it is
        // connected, else to the built-in notch.
        guard let screen = resolvedActiveNotchScreen(preferPhysicalNotch: true) else {
            Task { await notch.hide() }
            return
        }
        Task {
            await notch.hide()
            switch notchHoverController.presentationState {
            case .expanded:
                await notch.expand(on: screen)
            case .compact:
                await notch.compact(on: screen)
            }
        }
    }

    func requestCalendarAccess() {
        // A refused permission can no longer be prompted; send the user to the pane.
        switch EventKitAccess.status(for: .event) {
        case .denied, .restricted, .writeOnly:
            openCalendarPrivacySettings()
            setupCoordinator.watch()
            return
        default:
            break
        }
        // Accessory apps must come forward or the system prompt can stay hidden.
        NSApp.activate()
        Task {
            await meetingMonitor.requestAccess()
        }
    }

    /// A permission arrived (from onboarding, Settings or System Settings): connect the
    /// feature that needed it. Nothing else has to be set up by hand.
    private func capabilityGranted(_ capability: SetupCapability) {
        switch capability {
        case .calendar:
            Task { await meetingMonitor.requestAccess() }
        case .reminders:
            Task { await taskCoordinator.activate(preferReminders: true) }
        case .microphone, .systemAudio:
            refreshAudioPermissions()
        case .accessibility:
            refreshAccessibilityPermission()
        case .notifications:
            Task { await meetingNotifications.refreshStatus() }
        case .inputMonitoring:
            dictationCoordinator.startMonitoringIfPermitted()
        }
    }

    func openCalendarPrivacySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func openInternetAccountsSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    var crenelActions: CrenelActions {
        let tasks = taskCoordinator
        return CrenelActions(
            openInCalendar: { [weak self] item in self?.openInCalendar(item) },
            openMeetingURL: { [weak self] url in self?.openMeetingURL(url) },
            tasks: CrenelActions.TaskActions(
                add: { tasks.add($0) },
                rename: { tasks.rename($0, to: $1) },
                save: { tasks.save($0) },
                setStatus: { tasks.setStatus($0, to: $1) },
                reschedule: { tasks.reschedule($0, to: $1, hasTime: $2) },
                postponeToTomorrow: { tasks.postponeToTomorrow($0) },
                setPriority: { tasks.setPriority($0, to: $1) },
                archive: { tasks.archive($0) },
                restore: { tasks.restore($0) },
                delete: { tasks.delete($0) },
                clearHistory: { tasks.clearHistory() },
                connectReminders: { tasks.connectReminders() },
                openSourceMeeting: { [weak self] meetingID in self?.openStoredMeeting(id: meetingID) }
            ),
            dictation: CrenelActions.DictationActions(
                toggleHandsFree: { [weak self] in self?.dictationCoordinator.toggleHandsFree() },
                cancel: { [weak self] in self?.dictationCoordinator.cancel() },
                copyLast: { [weak self] in self?.dictationCoordinator.copyLastDictation() },
                requestInputMonitoring: { [weak self] in self?.dictationCoordinator.requestInputMonitoringAccess() },
                prepareSpeechAssets: { [weak self] in self?.dictationCoordinator.prepareSpeechAssets() },
                undoLast: { [weak self] in self?.dictationCoordinator.undoLastDictation() }
            ),
            restartToUpdate: { [weak self] in self?.updateCoordinator.restartToUpdate() },
            checkForUpdates: { [weak self] in self?.updateCoordinator.checkForUpdates() },
            togglePause: { [weak self] in
                guard let self, self.appState.meetingFlow.isRecording else { return }
                let wasPaused = self.appState.recordingCaptureStatus.isPaused
                self.recordingCoordinator.togglePause()
                let isPaused = self.appState.recordingCaptureStatus.isPaused
                if isPaused != wasPaused {
                    IssueReport.note(isPaused ? .paused : .resumed)
                }
            },
            takeScreenshot: { [weak self] in self?.takeRecordingScreenshot() },
            continueInAgent: { [weak self] meeting in self?.continueMeetingInAgent(meeting) }
        )
    }

    private func openStoredMeeting(id: UUID) {
        guard let meeting = appState.storedMeetings.first(where: { $0.id == id }) else { return }
        appState.selectedTab = .meetings
        openStoredMeeting(meeting)
    }

    func openInCalendar(_ item: Meeting) {
        guard let url = CalendarAppLink.url(for: item) else { return }
        NSWorkspace.shared.open(url)
    }

    @discardableResult
    func openMeetingURL(_ url: URL) -> Bool {
        let meeting = appState.upcomingMeeting(matching: url)
        // Opening the browser must never wait on HAL or an accessibility query.
        guard NSWorkspace.shared.open(url) else {
            let alert = NSAlert()
            IssueReport.note(.joinFailed)
            alert.messageText = "Couldn’t open the meeting"
            alert.informativeText = "Check your default browser and try again."
            alert.runModal()
            return false
        }
        IssueReport.note(.joinOpened)
        Task { [weak self] in
            await self?.meetingSessionCoordinator.recordJoinAction(meeting: meeting, url: url)
        }
        return true
    }

    private func beginRecording() {
        let sourceMeeting = RecordingMeetingContext.resolve(
            meetings: appState.upcomingMeetings,
            session: appState.meetingSessionDetection?.session,
            now: Date()
        )
        applyMeetingLifecycleDecision(
            meetingLifecyclePolicy.dismissRecordingOffer()
        )
        guard appState.prepareForRecording() else { return }

        // Record can follow Cancel at once; let the previous cleanup finish so the
        // coordinator is free, or it would answer "already recording".
        let previousTask = recordingTask
        recordingTask = Task { [weak self] in
            await previousTask?.value
            guard let self else { return }
            do {
                let permissions = await self.audioPermissionService.verifyAccessForRecording()
                self.appState.updateAudioCapturePermissions(permissions)
                let hasRequiredPermissions = permissions.microphone == .authorized
                    && permissions.canRecord
                guard hasRequiredPermissions else {
                    IssueReport.note(.permissionDenied)
                    self.presentRecordingFailure(self.permissionFailure(from: permissions))
                    return
                }
                let preferences = (try? await self.appSettingsRepository.load()) ?? .default
                try Task.checkCancellation()
                await self.meetingSessionCoordinator.refresh()
                try Task.checkCancellation()
                let detection = self.appState.meetingSessionDetection
                let systemAudioScope = MeetingAudioCaptureScopeResolver().resolve(
                    detection: detection, meeting: sourceMeeting
                )
                let session = try await self.recordingCoordinator.start(
                    meeting: sourceMeeting,
                    microphoneDeviceID: preferences.selectedMicrophoneID,
                    systemAudioScope: systemAudioScope,
                    detection: detection
                )
                guard !Task.isCancelled else {
                    await self.recordingCoordinator.cancel()
                    return
                }
                self.appState.recordingStarted(session)
                IssueReport.note(.started)
                let state = self.appState.recordingCaptureStatus.systemAudio.connectionState
                if state == .writerFailed || state == .pipelineStalled {
                    self.handleRecordingSafetyInterruption(
                        state.message ?? "System audio stream was lost.",
                        reason: state == .writerFailed ? .writerError : .audioStalled
                    )
                    return
                }
                await self.meetingSessionCoordinator.recordingStarted(
                    at: session.startedAt, scopedProcessIDs: systemAudioScope.includedProcessObjectIDs ?? []
                )
            } catch is CancellationError {
                await self.recordingCoordinator.cancel()
            } catch {
                AppLogger.recordingOperationFailed(operation: "start", error: error)
                self.presentRecordingFailure(self.recordingFailure(from: error))
            }
        }
    }

    private func logRecordingStop(_ reason: AppLogger.StopReason) {
        guard case .recording(let start) = appState.meetingFlow else { return }
        AppLogger.recordingStopped(reason, startedAt: start, detection: appState.meetingSessionDetection)
    }

    func stopRecordingFlow(reason: AppLogger.StopReason = .user) {
        logRecordingStop(reason)
        prepareRecordingStopUI()
        guard appState.stopRecording() else { return }
        finalizeRecordingAfterStopRequest()
    }

    private func prepareRecordingStopUI() {
        meetingAutoStopTask?.cancel()
        meetingAutoStopTask = nil
        appState.dismissMeetingLifecyclePrompt()
    }

    private func finalizeRecordingAfterStopRequest() {
        let previousTask = recordingTask
        previousTask?.cancel()
        recordingTask = Task { [weak self] in
            await previousTask?.value
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let result = try await self.recordingCoordinator.stop()
                try Task.checkCancellation()
                await self.meetingSessionCoordinator.recordingStopped(
                    at: result.session.endedAt ?? Date()
                )
                try Task.checkCancellation()
                let storedMeeting = try await self.meetingRepository.saveCapture(result)
                self.appState.recordingSaved(result, storedMeeting: storedMeeting)
                await self.enqueueForProcessing(storedMeeting)
            } catch is CancellationError {
                return
            } catch {
                AppLogger.recordingOperationFailed(operation: "stop-and-save", error: error)
                self.presentRecordingFailure(self.recordingFailure(from: error))
            }
        }
    }

    private func handleRecordingSafetyInterruption(_ message: String, reason: AppLogger.StopReason) {
        logRecordingStop(reason)
        prepareRecordingStopUI()
        guard appState.stopRecordingForSafety(message: message) else { return }
        presentNotch(followPointer: false)
        finalizeRecordingAfterStopRequest()
    }

    private func cancelRecordingFlow() {
        logRecordingStop(.discard)
        meetingAutoStopTask?.cancel()
        meetingAutoStopTask = nil
        appState.dismissMeetingLifecyclePrompt()
        switch appState.meetingFlow.phase {
        case .uploading, .transcribing, .summarizing:
            // Cancelling processing must not delete the durable recording. The worker marks
            // only its current job as cancelled/failed so it remains available for retry,
            // then a fresh drain can continue any unrelated queued meetings.
            processingRestartRequested = true
            processingTask?.cancel()
        case .preparingRecording, .recording, .finalizingAudio:
            let previousTask = recordingTask
            previousTask?.cancel()
            recordingTask = Task { [weak self] in
                await previousTask?.value
                guard let self else { return }
                await self.recordingCoordinator.cancel()
                await self.meetingSessionCoordinator.recordingStopped()
            }
        default:
            return
        }
        appState.cancelCurrentFlow()
    }

    private func loadStoredMeetings() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.meetingRepository.prepare()
                let recoveryReport = await self.recordingRecoveryService.recoverInterruptedCaptures()
                _ = try? await self.meetingRepository.flagLegacySummaries()
                let meetings = try await self.meetingRepository.loadAll()
                self.appState.replaceStoredMeetings(meetings)
                self.appState.applyRecordingRecoveryReport(recoveryReport)
                await self.restoreProcessingQueue(for: meetings)
            } catch {
                AppLogger.persistenceFailed(
                    operation: "load-meetings",
                    error: error
                )
            }
        }
    }

    private func startPeriodicRetentionCleanup() {
        retentionCleanupTask?.cancel()
        retentionCleanupTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.runRetentionCleanup()
                do {
                    try await Task.sleep(for: .seconds(24 * 60 * 60))
                } catch {
                    return
                }
            }
        }
    }

    private func runRetentionCleanup() async {
        do {
            let preferences = try await appSettingsRepository.load()
            let activeProcessingIDs = Set(
                appState.processingJobs
                    .filter { $0.state != .failed }
                    .map(\.meetingID)
            )
            let protectedIDs = editingMeetingIDs.union(activeProcessingIDs)
            let report = try await retentionCleanupService.cleanup(
                policy: preferences.meetingRetentionPolicy,
                excluding: protectedIDs
            )
            report.deletedMeetingIDs.forEach { appState.removeStoredMeeting(id: $0) }
            for meetingID in report.deletedMeetingIDs {
                try? await processingQueue.remove(meetingID: meetingID)
            }
            if !report.failedMeetingIDs.isEmpty {
                AppLogger.persistenceFailed(
                    operation: "retention-cleanup",
                    failureCount: report.failedMeetingIDs.count
                )
            }
        } catch is CancellationError {
            return
        } catch {
            AppLogger.persistenceFailed(
                operation: "retention-cleanup",
                error: error
            )
        }
    }

    var meetingAnalysisActions: MeetingAnalysisActions {
        MeetingAnalysisActions(
            availableAudio: { [weak self] in
                guard let self else { return [] }
                let ready = self.appState.storedMeetings.filter { $0.processingStatus != .processing }
                return await self.recordingLibrary.withAvailableAudio(ready)
            },
            calendarEvents: { [weak self] date in
                guard let self, self.calendarEnabled,
                      await self.calendarProvider.authorizationState() == .authorized else { return nil }
                let start = Calendar.current.startOfDay(for: date)
                guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
                return await self.calendarProvider.query(from: start, to: end).meetings
            },
            saveRecording: { [weak self] ids, title, event in
                guard let self, let first = ids.first else { return .failed(message: "Recording unavailable.") }
                let requested = Set(ids)
                guard requested.isDisjoint(with: self.editingMeetingIDs),
                      !self.appState.processingJobs.contains(where: {
                          requested.contains($0.meetingID) && $0.state != .failed
                      }) else { return .failed(message: "Wait for these recordings to finish processing.") }
                self.editingMeetingIDs.formUnion(requested)
                defer { self.editingMeetingIDs.subtract(requested) }
                do {
                    let saved: StoredMeeting
                    if ids.count == 1 {
                        saved = try await self.recordingLibrary.editRecording(id: first, title: title, event: event)
                    } else {
                        saved = try await self.recordingLibrary.combineRecordings(ids: ids, title: title, event: event)
                    }
                    self.appState.replaceStoredMeetings(self.appState.storedMeetings.filter { $0.id != saved.id } + [saved])
                    if ids.count > 1 {
                        await self.enqueueForProcessing(saved)
                    } else if self.appState.presentedMeetingDetail?.id == first {
                        self.openStoredMeeting(saved)
                    }
                    return .succeeded()
                } catch let error as RecordingEditError {
                    return .failed(message: error.localizedDescription)
                } catch MeetingRepositoryError.missingFinalAudio {
                    return .failed(message: "A selected recording has no audio. Pick a different one.")
                } catch {
                    return .failed(message: "Couldn’t save. Check the audio files and available disk space.")
                }
            },
            renameSpeaker: { [weak self] meetingID, speakerID, name in
                guard let self else { return .failed(message: "The app is quitting.") }
                guard !self.editingMeetingIDs.contains(meetingID),
                      !self.appState.processingJobs.contains(where: { $0.meetingID == meetingID }) else {
                    return .failed(message: "You can edit speakers once processing is done.")
                }
                self.editingMeetingIDs.insert(meetingID)
                defer { self.editingMeetingIDs.remove(meetingID) }
                do {
                    let meeting = try await self.meetingRepository.renameSpeaker(meetingID: meetingID, speakerID: speakerID, name: name)
                    for var task in try await self.taskCoordinator.repository.loadAll() where task.sourceMeetingID == meetingID && task.sourceSpeakerID == speakerID {
                        task.assignee = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : String(name.prefix(100))
                        try await self.taskCoordinator.repository.save(task)
                    }
                    await self.taskCoordinator.reload()
                    if self.appState.presentedMeetingDetail?.id == meetingID { self.openStoredMeeting(meeting) }
                    return .succeeded(message: "Speaker updated.")
                } catch { return .failed(message: "Couldn't save the speaker. Try again.") }
            },
            importAction: { [weak self] meetingID, action in
                guard let self else { return .failed(message: "The app is quitting.") }
                do {
                    // Validate the source against persisted content, not a stale view snapshot.
                    guard let stored = try await self.meetingRepository.loadTranscription(for: meetingID),
                          let current = stored.summary?.actionItems.first(where: { $0.id == action.id }) else {
                        return .failed(message: "The task's source changed. Reopen the meeting.")
                    }
                    _ = try await self.taskCoordinator.repository.importAction(current, meetingID: meetingID)
                    await self.taskCoordinator.reload()
                    return .succeeded(message: "Added to your tasks.")
                } catch { return .failed(message: "Couldn't save the task. Try again.") }
            }
        )
    }

    private func openStoredMeeting(_ meeting: StoredMeeting) {
        meetingDetailTask?.cancel()
        meetingDetailTask = Task { [weak self] in
            guard let self else { return }
            let audioURL = await self.meetingRepository.audioFileURL(for: meeting)
            let transcription: StoredTranscription?
            do {
                transcription = try await self.meetingRepository.loadTranscription(for: meeting.id)
            } catch {
                AppLogger.persistenceFailed(operation: "load-transcript-detail", error: error)
                transcription = nil
            }
            guard !Task.isCancelled else { return }
            let markdown: String?
            if let stored = try? await self.meetingRepository.loadMarkdown(for: meeting.id) {
                markdown = stored
            } else if let transcription {
                markdown = MeetingMarkdownFormatter.markdown(
                    meeting: meeting,
                    transcription: transcription
                )
            } else {
                markdown = nil
            }
            guard !Task.isCancelled else { return }
            self.appState.presentMeetingDetail(
                MeetingDetailContent(
                    meeting: meeting,
                    storedTranscription: transcription,
                    markdown: markdown,
                    audioURL: audioURL
                )
            )
        }
    }

    func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func exportMarkdown(_ markdown: String, for meeting: StoredMeeting) {
        let panel = NSSavePanel()
        panel.title = "Save Meeting as Markdown"
        panel.nameFieldStringValue = URL(fileURLWithPath: meeting.audioFileName)
            .deletingPathExtension()
            .lastPathComponent + ".md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            try Data(markdown.utf8).write(to: destination, options: .atomic)
        } catch {
            AppLogger.persistenceFailed(operation: "export-meeting-markdown", error: error)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't save Markdown"
            alert.informativeText = "Check that you can write to the selected folder and try again."
            alert.runModal()
        }
    }

    /// Saves the meeting as PDF or plain text where the user chooses.
    func exportMeeting(_ meeting: StoredMeeting, transcription: StoredTranscription, as format: MeetingExportFormat) {
        let panel = NSSavePanel()
        panel.title = "Save Meeting as \(format.displayName)"
        panel.nameFieldStringValue = URL(fileURLWithPath: meeting.audioFileName)
            .deletingPathExtension()
            .lastPathComponent + "." + format.fileExtension
        panel.allowedContentTypes = [format == .pdf ? .pdf : .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            try format.data(meeting: meeting, transcription: transcription).write(to: destination, options: .atomic)
        } catch {
            AppLogger.persistenceFailed(operation: "export-meeting-\(format.fileExtension)", error: error)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't save \(format.displayName)"
            alert.informativeText = "Check that you can write to the selected folder and try again."
            alert.runModal()
        }
    }

    private func openRecoveryDirectory() {
        Task { [weak self] in
            guard let self else { return }
            let directory = await self.meetingRepository.recoveryDirectoryURL()
            NSWorkspace.shared.open(directory)
        }
    }

    func deleteStoredMeeting(_ meeting: StoredMeeting) {
        guard !editingMeetingIDs.contains(meeting.id) else { return }
        guard !appState.processingJobs.contains(where: { $0.meetingID == meeting.id && $0.state != .failed }) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete meeting?"
        alert.informativeText = "Audio, transcript and notes will be deleted permanently."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard !editingMeetingIDs.contains(meeting.id) else { return }
        guard !appState.processingJobs.contains(where: { $0.meetingID == meeting.id && $0.state != .failed }) else { return }

        deleteStoredMeetingConfirmed(meeting)
    }

    private func deleteStoredMeetingConfirmed(_ meeting: StoredMeeting) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try? await self.processingQueue.remove(meetingID: meeting.id)
                try await self.meetingRepository.delete(id: meeting.id)
                self.appState.removeStoredMeeting(id: meeting.id)
            } catch {
                AppLogger.persistenceFailed(
                    operation: "delete-meeting",
                    error: error
                )
            }
        }
    }

    private func restoreProcessingQueue(for meetings: [StoredMeeting]) async {
        do {
            var jobs: [ProcessingJob]
            do {
                jobs = try await processingQueue.restore()
            } catch ProcessingJobRepositoryError.corruptStore {
                AppLogger.persistenceFailed(
                    operation: "restore-processing-queue-corrupt",
                    error: ProcessingJobRepositoryError.corruptStore
                )
                jobs = []
            }
            let existingMeetingIDs = Set(jobs.map(\.meetingID))
            for meeting in meetings
                where meeting.processingStatus == .recorded
                    && !existingMeetingIDs.contains(meeting.id) {
                let job = try await processingQueue.enqueue(meetingID: meeting.id)
                jobs.append(job)
            }
            appState.replaceProcessingJobs(jobs)
            startProcessingQueue()
        } catch {
            AppLogger.persistenceFailed(operation: "restore-processing-queue", error: error)
        }
    }

    private func enqueueForProcessing(_ meeting: StoredMeeting) async {
        do {
            let job = try await processingQueue.enqueue(meetingID: meeting.id)
            appState.upsertProcessingJob(job)
            startProcessingQueue()
        } catch {
            AppLogger.persistenceFailed(operation: "enqueue-processing-job", error: error)
        }
    }

    func retryProcessing(_ meeting: StoredMeeting, newTranscript: Bool = false) {
        guard !editingMeetingIDs.contains(meeting.id) else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let jobs = try await self.processingQueue.allJobs()
                if jobs.contains(where: { $0.meetingID == meeting.id && $0.state != .failed }) { return }
                let job: ProcessingJob
                if !newTranscript, let retried = try await self.processingQueue.retry(meetingID: meeting.id) {
                    job = retried
                } else {
                    job = try await self.processingQueue.enqueue(meetingID: meeting.id, newTranscript: newTranscript)
                }
                self.appState.upsertProcessingJob(job)
                self.startProcessingQueue()
            } catch {
                AppLogger.persistenceFailed(operation: "retry-processing-job", error: error)
            }
        }
    }

    private func startProcessingQueue() {
        guard processingTask == nil || processingTask?.isCancelled == true else {
            processingRestartRequested = true
            return
        }
        processingTask = Task { [weak self] in
            guard let self else { return }
            await self.transcriptionWorker.drain()
            self.processingTask = nil
            if self.processingRestartRequested {
                self.processingRestartRequested = false
                self.startProcessingQueue()
            }
        }
    }

    private func handleTranscriptionProcessingEvent(_ event: TranscriptionProcessingEvent) {
        switch event {
        case .started(let job):
            appState.processingStarted(job)
        case .uploadProgress(_, let progress):
            appState.updateTranscriptionUploadProgress(progress)
        case .transcribing:
            appState.processingBeganTranscribing()
        case .summarizing:
            appState.processingBeganSummarizing()
        case .completed(let meeting, let actionItemCount):
            appState.processingCompleted(meeting, actionItemCount: actionItemCount)
            if appState.presentedMeetingDetail?.id == meeting.id {
                openStoredMeeting(meeting)
            }
            if appState.processingJobs.isEmpty {
                presentTransientStatus(appState.meetingFlow)
            }
        case .failed(let job, let error):
            appState.processingFailed(job, error: error)
            presentTransientStatus(appState.meetingFlow)
        }
    }

    private func presentRecordingFailure(_ failure: AppFailure) {
        appState.recordingFailed(failure)
        presentTransientStatus(appState.meetingFlow)
    }

    private func presentTransientStatus(_ state: MeetingFlowState) {
        guard NotchTransientStatusPolicy.shouldPresent(state) else { return }
        transientStatusTask?.cancel()
        transientStatusTask = Task { [weak self] in
            guard let self else { return }
            // Results are a strip under the closed notch; it folds away after 8 s.
            self.notch.pulse()
            do {
                try await Task.sleep(for: NotchTransientStatusPolicy.displayDuration)
            } catch {
                return
            }

            guard self.appState.meetingFlow == state else { return }
            guard !self.notch.isHovering, !self.appState.isNotchPinned else { return }
            if NotchTransientStatusPolicy.shouldResetAfterTimeout(state) {
                self.appState.resetFlow()
            }
        }
    }

    private func recordingFailure(from error: Error) -> AppFailure {
        if error is MeetingRepositoryError {
            return .fileSystem("Couldn't save the meeting files. Try again.")
        }
        guard let captureError = error as? RecordingCaptureError else {
            return .recording("Couldn't finish the recording. Try again.")
        }

        switch captureError {
        case .systemAudioPermissionDenied:
            audioPermissionService.systemAudioAccessFailed()
            appState.updateAudioCapturePermissions(audioPermissionService.currentSnapshot())
            return .permission("Turn on audio access for recording in System Settings.", settings: true)
        case .microphonePermissionDenied:
            return .permission("Turn on audio access for recording in System Settings.", settings: true)
        case .insufficientDiskSpace, .diskSpaceBecameLow:
            return .fileSystem("Not enough free disk space to record.", diskFull: true)
        case .alreadyRecording:
            return .recording("A recording is already in progress.", retryable: false)
        case .noMicrophone:
            return .recording("No microphone available.", retryable: false)
        case .noDisplay:
            return .recording("No display available to capture system audio.")
        case .meetingProcessUnavailable:
            return .recording(
                "Couldn't safely verify the meeting audio. Try again with the meeting app open."
            )
        case .sourceDidNotProduceAudio(let source), .sourceFailed(let source, _):
            return .recording("Couldn't finish recording \(source.displayName). Check the connection and try again.")
        }
    }

    private func permissionFailure(
        from permissions: AudioCapturePermissionSnapshot
    ) -> AppFailure {
        if permissions.microphone != .authorized {
            return .permission(
                "Turn on microphone access in System Settings > Privacy & Security > Microphone.",
                settings: permissions.microphone.requiresSystemSettings
            )
        }
        return .permission(
            "To record system audio, turn on System Audio Recording access.",
            settings: permissions.systemAudio.requiresSystemSettings
        )
    }

    private func recover(from failure: AppFailure) {
        let failedPhase = appState.retryPhaseForFailure
        switch failure.recoveryAction {
        case .openSystemSettings:
            let permissions = audioPermissionService.currentSnapshot()
            let source: AudioSourceKind = permissions.microphone != .authorized
                ? .microphone
                : .systemAudio
            appState.resetFlow()
            if source == .systemAudio {
                requestSystemAudioAccess()
            } else {
                openSystemSettings(for: source)
            }
        case .requestPermission:
            appState.resetFlow()
            beginRecording()
        case .retry, .checkConnection:
            appState.resetFlow()
            switch failedPhase {
            case .preparingRecording:
                beginRecording()
            case .uploading, .transcribing, .summarizing:
                if let failedJob = appState.processingJobs.last(where: { $0.state == .failed }),
                   let meeting = appState.storedMeetings.first(where: { $0.id == failedJob.meetingID }) {
                    retryProcessing(meeting)
                }
            default:
                break
            }
        case .updateCredentials:
            appState.resetFlow()
            showDesktop(section: .settings, category: .ai)
        case .freeDiskSpace:
            appState.resetFlow()
            openDataDirectory()
        case .dismiss:
            appState.resetFlow()
        }
    }

    func refreshAudioPermissions() {
        refreshAudioPermissions(recheckingFor: nil)
    }

    private func refreshAudioPermissions(recheckingFor duration: Duration?) {
        permissionRefreshTask?.cancel()
        appState.updateAudioCapturePermissions(audioPermissionService.currentSnapshot())
        guard let duration else { return }

        permissionRefreshTask = Task { [weak self] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: duration)
            while !Task.isCancelled, clock.now < deadline {
                do {
                    try await Task.sleep(for: .milliseconds(350))
                } catch {
                    return
                }
                guard let self else { return }
                let snapshot = self.audioPermissionService.currentSnapshot()
                self.appState.updateAudioCapturePermissions(snapshot)
                if snapshot.canRecord { return }
            }
        }
    }

    private func presentMeetingReminder() {
        // The closed notch carries the reminder itself: amber minutes and a burning fuse,
        // then the "Starting now" strip. It never opens the panel on its own.
        notch.pulse()
    }
}


@MainActor
final class AgentSelectionResolution {
    private var generation: UInt64 = 0
    private var pending: Task<Void, Never>?
    private let resolve: (AgentPreferences) async -> AgentPreferences

    init(resolve: @escaping (AgentPreferences) async -> AgentPreferences = { await AgentProviderResolver.resolve($0) }) {
        self.resolve = resolve
    }

    @discardableResult
    func apply(_ preferences: CrenelPreferences, microphoneID: String?,
               deliver: @escaping (CrenelPreferences, String?) -> Void) -> Task<Void, Never>? {
        pending?.cancel()
        pending = nil
        generation &+= 1
        let current = generation
        deliver(preferences, microphoneID)
        guard preferences.agent.provider == .automatic else { return nil }
        pending = Task { [weak self, resolve] in
            var resolved = preferences
            resolved.agent = await resolve(preferences.agent)
            guard !Task.isCancelled, let self, current == generation else { return }
            deliver(resolved, microphoneID)
            pending = nil
        }
        return pending
    }
}
