import SwiftUI

// The pages SettingsView owns the state of: General, Calendar, Recording, Data, and the
// Voice (ElevenLabs / Deepgram) group of the AI page.

extension SettingsView {
    // MARK: General (`s-general`)

    @ViewBuilder var generalPage: some View {
        SettingsPageHeader(glyph: .sun, title: "General", sentence: "Choose how Crenel looks and starts.")

        SettingsCard {
            SettingsGroup("Preferences") {
                SettingsRow(glyph: .window, title: "Appearance") {
                    HudSegmented(items: [(true, "Light"), (false, "Dark")], selection: $driveLight)
                }
                SettingsRow(glyph: .sun, title: "Open at login",
                            detail: Text("Crenel sits in the notch from the moment you log in")) {
                    SettingsToggle("Open at login", isOn: generalBinding($launchAtLogin))
                        .disabled(isLoadingGeneralSettings)
                }
                SettingsRow(glyph: .sliders, title: "First run", detail: Text("Walk through permissions again")) {
                    HudButton("View setup", size: .small, action: resetOnboarding)
                        .accessibilityLabel("Open setup guide")
                }
                SettingsMessage(message: generalMessage, failed: generalFailed)
                SettingsMessage(message: dataMessage, failed: dataFailed)
            }
            SettingsPermissions()
        }
    }

    /// A general control: stores the value, then saves the page immediately.
    private func generalBinding<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding(
            get: { binding.wrappedValue },
            set: { binding.wrappedValue = $0; saveGeneralSettings() }
        )
    }

    /// Keep meetings: a shorter period deletes meetings at once, so it asks first.
    private var retentionBinding: Binding<Int?> {
        Binding(
            get: { retentionDays },
            set: { newValue in
                if let days = newValue, Self.retentionShortens(from: savedGeneral.meetingRetentionPolicy.days, to: days) {
                    pendingRetentionDays = days
                    showsRetentionConfirmation = true
                } else {
                    retentionDays = newValue
                    saveGeneralSettings()
                }
            }
        )
    }

    static func retentionShortens(from saved: Int?, to days: Int) -> Bool {
        guard let saved else { return true }
        return days < saved
    }

    // MARK: Calendar (`s-calendar-*`)

    private var calendarIsConnected: Bool {
        isCalendarEnabled && appState.calendarAccessState == .authorized
    }

    @ViewBuilder var calendarPage: some View {
        SettingsPageHeader(glyph: .calendar, title: "Calendar", sentence: "Meetings and their countdown in the notch.") {
            if calendarIsConnected, let snapshot = appState.calendarIntegrationSnapshot {
                SettingsReadoutWell(values: [
                    .init(digits: "\(snapshot.readableCalendarCount)", label: "calendars"),
                    .init(digits: "\(snapshot.scannedEventCount)", label: "events")
                ])
            }
        }

        SettingsCard {
            SettingsGroup("Calendar") {
                SettingsRow(glyph: .calendar, title: "Show meetings in the notch") {
                    SettingsToggle("Show meetings in the notch", isOn: calendarBinding($isCalendarEnabled))
                }
                SettingsRow(glyph: .bell, title: "Heads-up") {
                    HudSelect(selection: calendarBinding($reminderLeadTime), options: [
                        (TimeInterval(5 * 60), "5 min and 1 min before"),
                        (TimeInterval(10 * 60), "10 min and 1 min before"),
                        (TimeInterval(15 * 60), "15 min and 1 min before")
                    ])
                    .disabled(!isCalendarEnabled)
                    .accessibilityLabel("Meeting reminder")
                }
                SettingsRow(glyph: .people, title: "Connection", detail: connectionDetail) {
                    calendarConnection
                }
                SettingsRow(title: "Accounts", detail: Text(verbatim: accountsDetail)) {
                    HudButton("Open", glyph: .link, size: .small, action: onOpenInternetAccounts)
                        .disabled(!isCalendarEnabled)
                        .accessibilityLabel("Open accounts")
                }
                if calendarIsConnected, let snapshot = appState.calendarIntegrationSnapshot, !snapshot.hasGoogleAccount {
                    SettingsNote("Google Calendar missing · add it in Internet Accounts", status: .warn)
                }
                SettingsMessage(message: calendarMessage, failed: true)
            }

            if let notificationService {
                MeetingNotificationSettingsView(service: notificationService)
            }

            if calendarIsConnected, let calendars = appState.calendarIntegrationSnapshot?.calendars, !calendars.isEmpty {
                SettingsGroup("Calendars", count: calendars.count) {
                    SettingsRow(glyph: .calendar, title: "All calendars") {
                        SettingsToggle("All calendars", isOn: Binding(
                            get: { selectedCalendarIDs == nil },
                            set: {
                                selectedCalendarIDs = $0 ? nil : calendars.map(\.id)
                                saveCalendarSettings()
                            }
                        ))
                    }
                    if selectedCalendarIDs != nil {
                        ForEach(calendars) { calendar in
                            SettingsRow(title: calendar.title) {
                                SettingsToggle(calendar.title, isOn: Binding(
                                    get: { selectedCalendarIDs?.contains(calendar.id) ?? true },
                                    set: { selected in
                                        var ids = Set(selectedCalendarIDs ?? [])
                                        if selected { ids.insert(calendar.id) } else { ids.remove(calendar.id) }
                                        selectedCalendarIDs = ids.sorted()
                                        saveCalendarSettings()
                                    }
                                ))
                            }
                        }
                    }
                }
            }
        }
    }

    /// A calendar control: stores the value, then saves the page.
    private func calendarBinding<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding(
            get: { binding.wrappedValue },
            set: { binding.wrappedValue = $0; saveCalendarSettings() }
        )
    }

    private var connectionDetail: Text? {
        guard calendarIsConnected, !appState.isCalendarRefreshing,
              let snapshot = appState.calendarIntegrationSnapshot else { return nil }
        return Text("Refreshed \(snapshot.refreshedAt, format: .relative(presentation: .numeric))")
    }

    private var accountsDetail: String {
        let sources = (appState.calendarIntegrationSnapshot?.sources ?? [])
            .map { "\($0.kind.title) (\($0.calendarCount))" }
            .joined(separator: " · ")
        guard calendarIsConnected, !sources.isEmpty else { return "From Internet Accounts" }
        return "\(sources), from Internet Accounts"
    }

    @ViewBuilder private var calendarConnection: some View {
        if !isCalendarEnabled {
            HudStatusWord(.dim, "Off")
        } else if appState.isCalendarRefreshing {
            HStack(spacing: 8) {
                HudSpinner()
                Text("Refreshing").hud(.label, Hud.Ink.ink2)
            }
        } else {
            switch appState.calendarAccessState {
            case .authorized:
                HudStatusWord(.ok, "Connected")
                HudButton("Refresh", size: .small, action: onRefreshCalendar)
                    .accessibilityLabel("Refresh now")
            case .notDetermined:
                HudStatusWord(.dim, "Not connected")
                HudButton("Allow", size: .small, action: onRequestCalendarAccess)
                    .accessibilityLabel("Allow calendar access")
            case .requesting:
                HudStatusWord(.dim, "Waiting for permission")
            case .denied, .restricted:
                HudStatusWord(.off(), "Access off")
                HudButton("Open", glyph: .link, size: .small, action: onOpenCalendarSettings)
                    .accessibilityLabel("Open calendar permission")
            case .failed:
                HudStatusWord(.err, "Connection error")
                HudButton("Try again", size: .small, action: onRefreshCalendar)
            }
        }
    }

    // MARK: Recording (`s-recording`, `s-recording-denied`)

    @ViewBuilder var recordingPage: some View {
        SettingsPageHeader(glyph: .mic, title: "Recording", sentence: "Audio sources, permissions and privacy.") {
            recordingReadout
        }

        SettingsCard {
            SettingsGroup("Source") {
                SettingsRow(glyph: .mic, title: "Microphone",
                            detail: availableMicrophones.isEmpty && !isLoadingMicrophones
                                ? Text("No mic connected") : nil) {
                    if isSavingMicrophone { HudSpinner() }
                    HudSelect(selection: Binding(
                        get: { selectedMicrophoneID },
                        set: { selectedMicrophoneID = $0; saveMicrophoneSelection() }
                    ), options: microphoneOptions)
                        .disabled(isLoadingMicrophones || isSavingMicrophone || availableMicrophones.isEmpty)
                        .accessibilityLabel("Recording mic")
                }
                SettingsMicLevelRow(
                    availableMicrophones: availableMicrophones,
                    selectedMicrophoneID: selectedMicrophoneID,
                    isLoadingMicrophones: isLoadingMicrophones
                )
                SettingsMessage(message: microphoneSettingsMessage, failed: microphoneSettingsFailed)
            }

            SettingsGroup("Permissions") {
                SettingsPermissionRow(
                    source: .microphone,
                    title: "Microphone",
                    detail: "Your voice",
                    status: appState.audioCapturePermissions.microphone,
                    onRequestAccess: onRequestMicrophoneAccess,
                    onOpenSystemSettings: onOpenSystemSettings
                )
                SettingsPermissionRow(
                    source: .systemAudio,
                    title: "System audio",
                    detail: "Meet includes all sound playing on your Mac",
                    status: appState.audioCapturePermissions.systemAudio,
                    onRequestAccess: onRequestSystemAudioAccess,
                    onOpenSystemSettings: onOpenSystemSettings,
                    onRelaunchApplication: onRelaunchApplication
                )
                SettingsRow(glyph: .accessibility, title: "Mute tracking",
                            detail: appState.accessibilityPermissionGranted
                                ? Text("Reads mute in Zoom and Meet") : Text("Needs Accessibility")) {
                    if appState.accessibilityPermissionGranted {
                        HudStatusWord(.ok, "Allowed")
                    } else {
                        HudStatusWord(.off(), "Off")
                        HudIconButton(.link, framed: true, small: true, help: "Open Accessibility settings",
                                      action: onOpenAccessibilitySettings)
                        HudButton("Allow", size: .small, action: onRequestAccessibilityAccess)
                            .accessibilityLabel("Allow Accessibility")
                    }
                }
            }

            SettingsGroup("While recording") {
                SettingsRow(glyph: .transcript, title: "Live transcript",
                            detail: Text("Words as they are spoken, written on this Mac")) {
                    SettingsToggle("Live transcript", isOn: crenel.binding(\.liveTranscript, actions: crenelSettings))
                }
                if crenel.preferences.liveTranscript, let status = appState.localModels[.liveLanguage], status != .ready, status != .unknown {
                    LocalModelRow(model: .liveLanguage, title: "Language for live lines",
                                  offer: "Optional download from Apple. Without it there are no live lines",
                                  ready: "On this Mac") { EmptyView() }
                }
            }

            SettingsGroup("Diagnostics") {
                SettingsRow(title: "Report a problem", detail: Text("No meeting content or raw logs")) {
                    IssueReportButton()
                }
            }

            SettingsGroup("Privacy guard") {
                SettingsRow(title: "Automatic mute", detail: Text("May lag or be unavailable")) { SettingsValue("When controls are readable") }
                SettingsRow(title: "Mute in Crenel") { SettingsValue("Notch or ⌥⌘M") }
            }

            SettingsGroup("After the meeting") {
                SettingsRow(glyph: .trash, title: "Delete audio after transcript",
                            detail: Text("Keeps the transcript, notes and screenshots. Earlier meetings keep their audio")) {
                    SettingsToggle("Delete audio after transcript", isOn: Binding(
                        get: { crenel.preferences.meetingProcessing.deletesAudioAfterTranscript },
                        set: { value in
                            crenel.preferences.meetingProcessing.deletesAudioAfterTranscript = value
                            crenel.save(crenelSettings)
                        }
                    ))
                }
                SettingsRow(glyph: .screenshot, title: "Screenshots",
                            detail: Text("The camera in the notch while recording")) {
                    if screenRecordingGranted {
                        HudStatusWord(.ok, "Allowed")
                    } else {
                        HudStatusWord(.off(), "Asks on first use")
                        HudButton("Allow", size: .small) { appActions.permissions.request(.screenRecording) }
                        .accessibilityLabel("Allow Screen Recording")
                    }
                }
            }
        }
    }

    @ViewBuilder private var recordingReadout: some View {
        let permissions = appState.audioCapturePermissions
        if permissions.microphone != .authorized {
            HudStatusWord(.off(blocking: true), "Microphone off")
        } else if permissions.systemAudio != .authorized {
            HudStatusWord(.off(blocking: true), "Call audio off")
        } else if !appState.accessibilityPermissionGranted {
            HudStatusWord(.off(), "Mute tracking off")
        } else {
            HudStatusWord(.ok, "All allowed")
        }
    }

    private var microphoneOptions: [(value: String?, title: String)] {
        var options: [(value: String?, title: String)] = [(nil, "System default")]
        options += availableMicrophones.map { ($0.id as String?, $0.isSystemDefault ? "\($0.name) (default)" : $0.name) }
        if let selectedMicrophoneID, !availableMicrophones.contains(where: { $0.id == selectedMicrophoneID }) {
            options.append((selectedMicrophoneID, "Selected mic not connected"))
        }
        return options
    }

    // MARK: Data (`s-data`, `s-data-busy`)

    @ViewBuilder var dataPage: some View {
        SettingsPageHeader(glyph: .archive, title: "Data", sentence: "Manage the meeting files stored on this Mac.") {
            SettingsReadoutWell(values: dataReadout)
        }

        SettingsCard {
            SettingsGroup("Folder") {
                SettingsRow(glyph: .archive, title: "Data folder",
                            detail: dataFolder.map { Text(verbatim: $0.path) }) {
                    HudButton("Show in Finder", size: .small, action: onOpenDataDirectory)
                        .accessibilityLabel("Open data folder")
                }
                NotesFolderRows(path: crenel.binding(\.notesFolder, actions: crenelSettings))
            }

            SettingsGroup("Storage") {
                SettingsRow(glyph: .archive, title: "Keep meetings",
                            detail: Text("Older meetings are deleted with their audio")) {
                    if isSavingGeneralSettings { HudSpinner() }
                    HudSelect(selection: retentionBinding, options: [
                        (nil as Int?, "Forever"), (7 as Int?, "7 days"), (30 as Int?, "30 days"), (90 as Int?, "90 days")
                    ])
                    .disabled(isLoadingGeneralSettings)
                    .accessibilityLabel("Keep meetings")
                }
                SettingsMessage(message: generalMessage, failed: generalFailed)
            }

            SettingsGroup("Support") {
                SettingsRow(glyph: .copy, title: "Report a problem",
                            detail: Text("Preview device info and recent recording events")) {
                    IssueReportButton()
                }
            }

            SettingsGroup("Danger zone") {
                SettingsRow(glyph: .trash, title: "Delete all data",
                            detail: appState.requiresTerminationConfirmation
                                ? Text("Not while recording or processing")
                                : Text("Meetings, audio, tasks on this Mac, settings and keys")) {
                    if isDeletingAllData { HudSpinner() }
                    HudButton("Delete…", kind: .danger, size: .small) {
                        showsDeleteAllDataConfirmation = true
                    }
                    .disabled(appState.requiresTerminationConfirmation || isDeletingAllData)
                    .accessibilityLabel("Delete all data…")
                }
                SettingsMessage(message: dataMessage, failed: dataFailed)
            }
        }

        HStack(spacing: Hud.Row.gap) {
            HudAppTile(size: 22)
            Text(verbatim: versionLine).hudTrimmed(.meta)
            Spacer(minLength: 8)
            switch (appState.updatePhase, appState.updateCheck) {
            case (.ready(let version), _):
                HudButton("Restart to update to \(version.shortVersion)", lamp: .teal, size: .small,
                          action: appActions.restartToUpdate)
            case (.downloading(let version, _), _), (.preparing(let version), _), (.restarting(let version), _):
                HStack(spacing: 8) {
                    HudSpinner()
                    Text("Downloading \(version.shortVersion)").hud(.label, Hud.Ink.ink2)
                }
            case (.idle, .checking):
                HStack(spacing: 8) {
                    HudSpinner()
                    Text("Checking").hud(.label, Hud.Ink.ink2)
                }
            case (.idle, .upToDate):
                HudStatusWord(.ok, "Up to date")
            case (.idle, .failed):
                HudStatusWord(.err, "Couldn’t check")
                HudButton("Try again", size: .small, action: appActions.checkForUpdates)
            case (.idle, .idle):
                HudButton("Check for Updates", size: .small, action: appActions.checkForUpdates)
            }
        }
        // Tile and key on the card's content edges.
        .padding(.horizontal, Hud.Layout.edge)
        .accessibilityElement(children: .contain)
    }

    private var dataReadout: [SettingsReadoutWell.Value] {
        var values: [SettingsReadoutWell.Value] = []
        if let dataFolder {
            let size = dataFolder.readout
            values.append(.init(digits: size.digits, unit: size.unit, label: "on disk"))
        }
        values.append(.init(digits: "\(appState.storedMeetings.count)", label: "meetings"))
        return values
    }

    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "Unknown"
        return "Crenel \(version)"
    }

    // MARK: Voice (AI page)

    /// Settings › AI › Voice: who transcribes meetings, and that provider's key.
    @ViewBuilder var voiceGroup: some View {
        let engine = crenel.preferences.meetingProcessing.transcription
        let cloud = SettingsVoiceProvider(engine)
        let hasKey = cloud.map(hasStoredKey) ?? false
        SettingsGroup("Voice") {
            SettingsRow(glyph: .waveform, title: "Provider", detail: voiceDetail(engine)) {
                if cloud != nil, !isLoadingTranscriptionSettings {
                    if hasKey { HudStatusWord(.ok, "Connected") } else { HudStatusWord(.warn, "Needs a key") }
                }
                if needsDownload(engine) { HudStatusWord(.warn, "Needs a download") }
                HudSelect(
                    selection: Binding(
                        get: { engine == .whisper ? .whisper : SettingsVoiceProvider(engine) ?? .onDevice },
                        set: { choice in
                            guard let engine = choice.engine else { return }
                            use(engine)
                        }
                    ),
                    options: SettingsVoiceProvider.allCases.map { ($0, $0.title) },
                    disabled: Set(SettingsVoiceProvider.allCases.filter { $0.engine == nil })
                )
                .accessibilityLabel("Voice provider")
            }
            if let cloud, let keysURL = cloud.keysURL {
                SettingsFieldRow {
                    SecureField("", text: $apiKey,
                                prompt: Text(hasKey ? "Type to replace the saved \(cloud.name) key" : "\(cloud.name) API key")
                                    .foregroundStyle(Hud.Ink.ink3))
                        .textFieldStyle(.plain)
                        .textContentType(.password)
                        .hud(.body)
                        .focused($apiKeyFocused)
                        .hudField(isFocused: apiKeyFocused)
                        .onSubmit(saveTranscriptionSettings)
                        .accessibilityLabel("\(cloud.name) API key")
                    if isSavingTranscriptionSettings { HudSpinner() }
                    HudButton("Verify and save", action: saveTranscriptionSettings)
                        .disabled(isLoadingTranscriptionSettings || isSavingTranscriptionSettings
                            || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Checks Speech-to-Text access before saving")
                    if hasKey {
                        HudButton("Remove", kind: .danger, action: deleteTranscriptionAPIKey)
                            .disabled(isSavingTranscriptionSettings)
                            .accessibilityLabel("Remove \(cloud.name) key")
                    } else {
                        Link(destination: keysURL) {
                            HudButtonLabel("Get a key", glyph: .link)
                        }
                        .buttonStyle(HudButtonStyle(kind: .secondary))
                        .accessibilityLabel("Create an API key on \(cloud.name)")
                    }
                }
                SettingsMessage(message: transcriptionSettingsMessage, failed: transcriptionSettingsFailed)
            }
            SettingsRow(title: "Transcript language") {
                HudSelect(
                    selection: Binding(
                        get: { languageCode },
                        set: { code in
                            languageCode = code
                            // Saved as it is chosen, like every other setting; no key involved.
                            Task { _ = await onSaveTranscriptionSettings(code, nil, engine) }
                        }
                    ),
                    options: [(nil as String?, engine.defaultLanguageTitle()), ("tr" as String?, "Turkish"), ("en" as String?, "English")]
                )
                .accessibilityLabel("Transcript language")
            }
        }
    }

    /// Settings › AI › On this Mac: always there, so it is clear that no service is needed.
    /// Nothing here downloads until its button is pressed.
    @ViewBuilder var localVoiceGroup: some View {
        let engine = crenel.preferences.meetingProcessing.transcription
        SettingsGroup("Transcribe on this Mac") {
            LocalModelRow(model: .meetingLanguage, glyph: .shield, title: "Apple Speech",
                          offer: "Optional language download · free, no key, audio stays on this Mac",
                          ready: "Free, no key, audio stays on this Mac") { engineUse(.onDevice, chosen: engine) }
            SpeechModelRow { engineUse(.whisper, chosen: engine) }
            LocalModelRow(model: .speakers, glyph: .people, title: "Speaker names",
                          offer: "Optional 33 MB download · tells the voices on a call apart",
                          ready: "Tells the voices on a call apart") { HudStatusWord(.ok, "Ready") }
        }
    }

    @ViewBuilder private func engineUse(_ engine: MeetingTranscriptionEngine, chosen: MeetingTranscriptionEngine) -> some View {
        if engine == chosen {
            HudStatusWord(.ok, "In use")
        } else {
            HudButton("Use", size: .small) { use(engine) }
        }
    }

    private func use(_ engine: MeetingTranscriptionEngine) {
        if engine != crenel.preferences.meetingProcessing.transcription {
            apiKey = ""
            transcriptionSettingsMessage = nil
        }
        crenel.preferences.meetingProcessing.transcription = engine
        crenel.save(crenelSettings)
    }

    private func needsDownload(_ engine: MeetingTranscriptionEngine) -> Bool {
        switch engine {
        case .whisper: appState.speechModelStatus != .ready
        case .onDevice: appState.localModels[.meetingLanguage]?.needsDownload == true
        case .elevenLabs, .deepgram: false
        }
    }

    private func voiceDetail(_ engine: MeetingTranscriptionEngine) -> Text {
        switch engine {
        case .elevenLabs: Text("Meeting transcripts with speaker names · billed to you")
        case .deepgram: Text("Nova-3 transcripts with speaker names · billed to you")
        case .onDevice: Text("Free, audio stays on this Mac")
        case .whisper: Text("Free, audio stays on this Mac")
        }
    }
}

/// Isolated mic-level meter row so high-frequency level updates only redraw this row,
/// and closing the desktop window stops the test monitor immediately.
private struct SettingsMicLevelRow: View {
    @EnvironmentObject private var appState: AppState
    let availableMicrophones: [MicrophoneDevice]
    let selectedMicrophoneID: String?
    let isLoadingMicrophones: Bool

    @StateObject private var micLevelTest = MicrophoneLevelMonitor()

    private var canTestMicLevel: Bool {
        appState.audioCapturePermissions.microphone == .authorized
            && (!availableMicrophones.isEmpty || isLoadingMicrophones)
    }

    private var liveMicLevel: Double? {
        if appState.meetingFlow.isRecording {
            return Double(appState.liveTelemetry.recordingCaptureStatus.microphone.level)
        }
        if case .listening = appState.dictationState {
            return Double(appState.liveTelemetry.dictationLevel)
        }
        return nil
    }

    private var micLevelTestKey: MicLevelTestKey? {
        guard canTestMicLevel, liveMicLevel == nil, !isLoadingMicrophones else { return nil }
        return MicLevelTestKey(deviceID: selectedMicrophoneID)
    }

    private var levelDetail: Text {
        if appState.audioCapturePermissions.microphone != .authorized {
            return Text("Allow the microphone to test")
        }
        if !canTestMicLevel { return Text("No mic connected") }
        if liveMicLevel != nil { return Text("Live") }
        if micLevelTest.status == .unavailable { return Text("Can’t open this mic") }
        return Text("Speak to test")
    }

    var body: some View {
        SettingsRow(title: "Level", detail: levelDetail) {
            HudCapacityScale(level: liveMicLevel ?? micLevelTest.level, isOff: !canTestMicLevel)
                .frame(width: 232)
                .opacity(canTestMicLevel ? 1 : 0.5)
        }
        .accessibilityElement(children: .combine)
        .disabled(!canTestMicLevel)
        .onChange(of: micLevelTestKey, initial: true) { _, key in
            if let key { micLevelTest.start(deviceID: key.deviceID) } else { micLevelTest.stop() }
        }
        .onDisappear { micLevelTest.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .desktopDidClose)) { _ in
            micLevelTest.stop()
        }
    }
}

/// The Whisper model: size, progress, pause and removal.
struct SpeechModelRow<Ready: View>: View {
    @ViewBuilder var ready: Ready
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions

    var body: some View {
        SettingsRow(glyph: .download, title: "Whisper", detail: detail) {
            switch appState.speechModelStatus {
            case .notInstalled:
                HudButton("Download", size: .small, action: actions.speechModel.download)
            case .downloading(let fraction):
                percent(fraction)
                HudButton("Pause", size: .small, action: actions.speechModel.pause)
            case .paused(let fraction):
                percent(fraction)
                HudButton("Continue", size: .small, action: actions.speechModel.download)
            case .preparing:
                HudSpinner()
            case .ready:
                ready
                HudButton("Remove", kind: .danger, size: .small, action: actions.speechModel.remove)
                    .disabled(appState.processingJobs.contains { $0.state == .running })
            case .failed:
                HudStatusWord(.err, "Not downloaded")
                HudButton("Try again", size: .small, action: actions.speechModel.download)
            }
        }
    }

    private func percent(_ fraction: Double) -> some View {
        Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))).hud(.label).monospacedDigit()
    }

    private var detail: Text {
        switch appState.speechModelStatus {
        case .notInstalled: Text("Optional \(SpeechModelStore.sizeDescription) download · free, no key, strong in Turkish")
        case .downloading: Text("Downloading \(SpeechModelStore.sizeDescription) in the background")
        case .paused: Text("Paused. It continues where it stopped.")
        case .preparing: Text("Getting it ready for this Mac")
        case .ready: Text("Free, no key, strong in Turkish")
        case .failed(let message): Text(verbatim: message)
        }
    }
}

/// One optional on-device download: what it gives, its button, its progress.
struct LocalModelRow<Ready: View>: View {
    let model: LocalModel
    var glyph: HudGlyph?
    let title: LocalizedStringKey
    let offer: LocalizedStringKey
    let ready: LocalizedStringKey
    @ViewBuilder var trailing: Ready
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions

    private var status: LocalModelStatus { appState.localModels[model] ?? .unknown }

    var body: some View {
        SettingsRow(glyph: glyph, title: title, detail: detail) {
            switch status {
            case .unknown: EmptyView()
            case .unsupported: HudStatusWord(.off(), "Not available")
            case .missing: HudButton("Download", size: .small) { actions.downloadLocalModel(model) }
            case .downloading(let fraction):
                Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))).hud(.label).monospacedDigit()
                HudSpinner()
            case .ready: trailing
            case .failed:
                HudStatusWord(.err, "Not downloaded")
                HudButton("Try again", size: .small) { actions.downloadLocalModel(model) }
            }
        }
    }

    private var detail: Text {
        switch status {
        case .unknown, .ready: Text(ready)
        case .missing: Text(offer)
        case .unsupported: Text("Apple has no such language on this Mac")
        case .downloading: Text("Downloading in the background")
        case .failed: Text("Check your connection and disk space")
        }
    }
}

/// The voice providers offered on the AI page. OpenAI is announced, not built.
enum SettingsVoiceProvider: CaseIterable, Hashable {
    case onDevice, whisper, elevenLabs, deepgram, openAI

    /// The menu entry for a stored engine; nil for on-device, which needs no key.
    init?(_ engine: MeetingTranscriptionEngine) {
        switch engine {
        case .elevenLabs: self = .elevenLabs
        case .deepgram: self = .deepgram
        case .onDevice, .whisper: return nil
        }
    }

    var title: String {
        switch self {
        case .elevenLabs: "ElevenLabs"
        case .deepgram: "Deepgram"
        case .onDevice: "On this Mac (Apple Speech)"
        case .whisper: "On this Mac (Whisper)"
        case .openAI: "OpenAI · coming soon"
        }
    }

    /// The provider's own name, used in key prompts and messages.
    var name: String {
        switch self {
        case .elevenLabs: "ElevenLabs"
        case .deepgram: "Deepgram"
        case .onDevice: "Apple Speech"
        case .whisper: "Whisper"
        case .openAI: "OpenAI"
        }
    }

    /// Where the user creates a key; nil when no key is involved.
    var keysURL: URL? {
        switch self {
        case .elevenLabs: URL(string: "https://elevenlabs.io/app/settings/api-keys")
        case .deepgram: URL(string: "https://console.deepgram.com/")
        case .onDevice, .whisper, .openAI: nil
        }
    }

    /// nil: not available yet.
    var engine: MeetingTranscriptionEngine? {
        switch self {
        case .elevenLabs: .elevenLabs
        case .deepgram: .deepgram
        case .onDevice: .onDevice
        case .whisper: .whisper
        case .openAI: nil
        }
    }
}

// MARK: - Permission row

/// Microphone and system audio: the state as a lamp or an octagon, then the way to
/// change it at the trailing edge.
struct SettingsPermissionRow: View {
    let source: AudioSourceKind
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let status: AudioCapturePermissionStatus
    let onRequestAccess: () -> Void
    let onOpenSystemSettings: (AudioSourceKind) -> Void
    var onRelaunchApplication: () -> Void = {}

    var body: some View {
        SettingsRow(glyph: source == .microphone ? .mic : .speaker, title: title, detail: Text(detail)) {
            switch status {
            case .authorized:
                HudStatusWord(.ok, "Allowed")
            case .notDetermined:
                HudStatusWord(.off(), "Off")
                HudButton("Allow", size: .small, action: onRequestAccess)
            case .verificationRequired:
                HudStatusWord(.warn, "Needs checking")
                HudButton("Allow", size: .small, action: onRequestAccess)
            case .denied, .restricted:
                HudStatusWord(.off(blocking: true), status == .denied ? "Denied" : "Restricted")
                if source == .systemAudio {
                    Menu {
                        Button("Ask again", action: onRequestAccess)
                        Button("Relaunch app", action: onRelaunchApplication)
                    } label: {
                        HudIcon(.more, size: 14)
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(HudButtonStyle(kind: .iconFramed, size: .small))
                    .fixedSize()
                    .help("More")
                    .accessibilityLabel("System audio options")
                }
                HudButton("Open", glyph: .link, size: .small) { onOpenSystemSettings(source) }
            }
        }
        .accessibilityValue(statusTitle)
    }

    private var statusTitle: LocalizedStringKey {
        switch status {
        case .authorized: "Allowed"
        case .verificationRequired: "System audio permission needs checking"
        case .notDetermined: "Waiting for permission"
        case .denied: "Permission denied"
        case .restricted: "Restricted by the system"
        }
    }
}

/// What the Recording › Level test listens to; a change restarts it.
struct MicLevelTestKey: Equatable {
    let deviceID: String?
}
