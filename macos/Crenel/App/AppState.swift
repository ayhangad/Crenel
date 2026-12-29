import AppKit
import Foundation

@MainActor
@Observable
final class PanelNavigation {
    var tab: AppState.PanelTab = .meetings
    var route: NotchRoute?
}

/// High-frequency live meters and partial dictation text live in an `@Observable` container
/// so only views that actually read them redraw during recording and dictation.
@MainActor
@Observable
final class LiveTelemetry {
    var recordingCaptureStatus = RecordingCaptureStatus.idle {
        didSet { onRecordingCaptureStatusChange?(recordingCaptureStatus) }
    }
    var dictationLevel: Float = 0
    var dictationPartialTranscript = ""
    @ObservationIgnored var onRecordingCaptureStatusChange: ((RecordingCaptureStatus) -> Void)?
}

@MainActor
final class AppState: ObservableObject {
    @Published var isCalendarEnabled = true
    enum PanelTab: String, CaseIterable, Identifiable {
        case meetings = "Today"
        case recordings = "Recordings"
        case tasks = "Tasks"

        var id: Self { self }
    }

    /// The selected panel tab lives in its own observable, so a tab switch redraws only
    /// the band and the panel's tab host, not every view that watches AppState.
    let panelNavigation = PanelNavigation()
    let liveTelemetry = LiveTelemetry()
    /// The page over the tabs; nil shows the selected tab.
    var notchRoute: NotchRoute? {
        get { panelNavigation.route }
        set { panelNavigation.route = newValue }
    }
    var selectedTab: PanelTab {
        get { panelNavigation.tab }
        set { panelNavigation.tab = newValue }
    }
    @Published private(set) var isNotchPinned = false
    @Published private(set) var notchPanelAvailableSize = CGSize(width: 1_024, height: 768)
    @Published private(set) var notchPanelHasPhysicalNotch = false
    @Published private(set) var meetingFlow: MeetingFlowState
    @Published private(set) var activeTaskCount = 0
    @Published private(set) var userFacingFailure: AppFailure?
    @Published private(set) var calendarAccessState: CalendarAccessState = .notDetermined
    @Published private(set) var calendarIntegrationSnapshot: CalendarIntegrationSnapshot?
    @Published private(set) var isCalendarRefreshing = false
    @Published private(set) var audioCapturePermissions = AudioCapturePermissionSnapshot(
        microphone: .notDetermined,
        systemAudio: .notDetermined
    )
    @Published private(set) var nextMeeting: Meeting?
    @Published private(set) var upcomingMeetings: [Meeting] = []
    @Published private(set) var meetingReminderLevel: MeetingReminderLevel = .none
    @Published private(set) var secondsUntilMeeting: TimeInterval?
    var recordingCaptureStatus: RecordingCaptureStatus {
        liveTelemetry.recordingCaptureStatus
    }
    @Published private(set) var availableMicrophones: [MicrophoneDevice] = []
    @Published private(set) var selectedMicrophoneID: String?
    @Published private(set) var lastRecordingResult: RecordingCaptureResult?
    @Published private(set) var storedMeetings: [StoredMeeting] = []
    @Published private(set) var lastStoredMeeting: StoredMeeting?
    @Published private(set) var recordingRecoverySummary: RecordingRecoverySummary?
    @Published private(set) var processingJobs: [ProcessingJob] = []
    @Published private(set) var tasks: [TaskItem] = []
    @Published private(set) var taskStorageStatus: TaskStorageStatus = .localNotConnected
    @Published private(set) var dictationState: DictationState = .idle
    var dictationLevel: Float {
        liveTelemetry.dictationLevel
    }
    var dictationPartialTranscript: String {
        liveTelemetry.dictationPartialTranscript
    }
    @Published private(set) var dictationHistory: [DictationHistoryEntry] = []
    @Published private(set) var dictationDailyWords = DictationDailyWords()
    @Published private(set) var dictationAvailability: DictationAvailability = .disabled
    @Published private(set) var presentedMeetingDetail: MeetingDetailContent?
    @Published private(set) var meetingSessionDetection: MeetingSessionDetectionSnapshot?
    @Published private(set) var meetingLifecyclePrompt: MeetingLifecyclePrompt?
    @Published private(set) var meetingMicrophoneGate: MeetingMicrophoneGate?
    @Published private(set) var recordingSafetyMessage: String?
    @Published private(set) var accessibilityPermissionGranted = false
    /// Screenshots taken during the running recording.
    @Published private(set) var recordingScreenshotCount = 0
    /// Why the last screenshot didn't save (no Screen Recording access); nil when it did.
    @Published private(set) var recordingScreenshotNote: String?
    /// When the last screenshot saved: the notch says "Saved" for a moment.
    @Published private(set) var recordingScreenshotSavedAt: Date?
    /// The newest one, small, and where it sits on the recording's clock.
    @Published private(set) var recordingScreenshotThumbnail: NSImage?
    @Published private(set) var recordingScreenshotOffset: TimeInterval?
    /// The words heard so far; only its readers redraw.
    let liveTranscript = LiveTranscriptFeed()
    /// The coding agent "Continue in …" opens; nil when neither Claude Code nor Codex is installed.
    @Published private(set) var meetingAgentTool: CLIAgentTool?

    /// The Whisper model on this Mac.
    @Published var speechModelStatus: SpeechModelStatus = .notInstalled
    /// The optional downloads that let Crenel work without a service.
    @Published var localModels: [LocalModel: LocalModelStatus] = [:]
    /// Recordings wait because the chosen on-device engine isn't downloaded.
    @Published var transcriptionNeedsModel = false
    /// The running job sends its audio to a service; false when it is transcribed here.
    @Published var processingUploadsAudio = false

    /// The question open in the notch: why a permission is needed.
    @Published var accessRequest: NotchAccessRequest?
    /// The first run, or "Run setup again": the notch shows it instead of its tabs.
    @Published var setup: SetupModel?
    /// What setup left for later; Today offers to finish it.
    @Published var setupLeft: [SetupPart] = []
    /// macOS is asking for a permission, or System Settings is open for one.
    @Published var permissionWait: NotchPermissionWait?
    /// The strip the app put under the closed notch.
    @Published private(set) var notchNotice: NotchNotice?
    /// An outside agent read a meeting in the last few seconds.
    @Published var isAgentReading = false
    /// A video plays in the app in front: the closed notch shows only what can't wait.
    @Published var isWatchingVideo = false
    /// Setup has just finished: the mark and a green lamp, for a moment.
    @Published var isSetupReady = false
    /// A note that finished and has not been opened yet.
    @Published var quietReadyMeeting: StoredMeeting?
    /// The last deletion, while Undo is on screen.
    @Published var pendingDeletion: PendingDeletion?
    /// Deleted but still on disk until the time to undo is over: a reload must not show them.
    private var hiddenMeetings: [UUID: HiddenMeeting] = [:]
    private var hiddenTaskIDs: Set<UUID> = []

    private struct HiddenMeeting {
        let meeting: StoredMeeting
        let jobs: [ProcessingJob]
        let actionItems: Int?
        let wasQuietlyReady: Bool
    }
    private var noticeExpiry: Task<Void, Never>?

    func show(_ notice: NotchNotice) {
        noticeExpiry?.cancel()
        notchNotice = notice
        guard let lifetime = notice.lifetime else { return }
        noticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(lifetime))
            guard !Task.isCancelled else { return }
            self?.dismissNotice(notice.id)
        }
    }

    /// Clears the strip, or only the named one.
    func dismissNotice(_ id: String? = nil) {
        guard id == nil || notchNotice?.id == id else { return }
        noticeExpiry?.cancel()
        notchNotice = nil
    }

    private var flowMachine: MeetingFlowMachine
    private var suppressedReminderKey: String?

    init(initialFlow: MeetingFlowState = .idle) {
        let flowMachine = MeetingFlowMachine(initialState: initialFlow)
        self.flowMachine = flowMachine
        self.meetingFlow = flowMachine.state

        if case .failed(let failure) = initialFlow {
            userFacingFailure = failure
        }
    }

    @discardableResult
    func send(_ event: MeetingFlowEvent) -> Bool {
        let previousPhase = meetingFlow.phase

        do {
            try flowMachine.send(event)
            meetingFlow = flowMachine.state
            syncFailureFromFlow()
            AppLogger.transitioned(from: previousPhase, to: meetingFlow.phase)
            return true
        } catch let error as InvalidMeetingFlowTransition {
            AppLogger.rejected(eventName: error.eventName, phase: error.phase)
            return false
        } catch {
            return false
        }
    }

    @discardableResult
    func prepareForRecording() -> Bool {
        let didPrepare = send(.requestedRecording)
        if didPrepare {
            recordingSafetyMessage = nil
        }
        return didPrepare
    }

    @discardableResult
    func stopRecording() -> Bool {
        send(.requestedStop)
    }

    @discardableResult
    func stopRecordingForSafety(message: String) -> Bool {
        guard meetingFlow.isRecording else { return false }
        recordingSafetyMessage = message
        selectedTab = .meetings
        return send(.requestedStop)
    }

    func recordingStarted(_ session: RecordingSession) {
        recordingScreenshotCount = 0
        recordingScreenshotNote = nil
        recordingScreenshotSavedAt = nil
        recordingScreenshotThumbnail = nil
        recordingScreenshotOffset = nil
        send(.recordingStarted(at: session.startedAt))
    }

    func screenshotSaved(at date: Date = Date(), thumbnail: NSImage? = nil, offset: TimeInterval? = nil) {
        recordingScreenshotThumbnail = thumbnail
        recordingScreenshotOffset = offset
        recordingScreenshotCount += 1
        recordingScreenshotNote = nil
        recordingScreenshotSavedAt = date
    }

    func screenshotFailed(_ note: String) {
        recordingScreenshotNote = note
    }

    func updateMeetingAgentTool(_ tool: CLIAgentTool?) {
        guard meetingAgentTool != tool else { return }
        meetingAgentTool = tool
    }

    func recordingSaved(_ result: RecordingCaptureResult, storedMeeting: StoredMeeting? = nil) {
        lastRecordingResult = result
        if let storedMeeting {
            lastStoredMeeting = storedMeeting
            storedMeetings.removeAll { $0.id == storedMeeting.id }
            storedMeetings.insert(storedMeeting, at: 0)
        }
        updateRecordingCaptureStatus(.idle)
        send(.localRecordingSaved(sessionID: result.session.id))
    }

    func replaceStoredMeetings(_ meetings: [StoredMeeting]) {
        storedMeetings = meetings.filter { hiddenMeetings[$0.id] == nil }.sorted { $0.startedAt > $1.startedAt }
        if let quiet = quietReadyMeeting, !meetings.contains(where: { $0.id == quiet.id }) { quietReadyMeeting = nil }
        applyProcessingStatuses()
    }

    func removeStoredMeeting(id: UUID) {
        storedMeetings.removeAll { $0.id == id }
        processingJobs.removeAll { $0.meetingID == id }
        actionItemCounts.removeValue(forKey: id)
        if quietReadyMeeting?.id == id { quietReadyMeeting = nil }
        if lastStoredMeeting?.id == id {
            lastStoredMeeting = nil
        }
        if presentedMeetingDetail?.id == id {
            presentedMeetingDetail = nil
        }
    }

    /// Takes a meeting off every list; `showStoredMeeting` brings it back as it was.
    func hideStoredMeeting(_ meeting: StoredMeeting) {
        hiddenMeetings[meeting.id] = HiddenMeeting(
            meeting: storedMeetings.first { $0.id == meeting.id } ?? meeting,
            jobs: processingJobs.filter { $0.meetingID == meeting.id },
            actionItems: actionItemCounts[meeting.id],
            wasQuietlyReady: quietReadyMeeting?.id == meeting.id
        )
        removeStoredMeeting(id: meeting.id)
    }

    func showStoredMeeting(id: UUID) {
        guard let hidden = hiddenMeetings.removeValue(forKey: id) else { return }
        if let count = hidden.actionItems { actionItemCounts[id] = count }
        replaceStoredMeetings(storedMeetings.filter { $0.id != id } + [hidden.meeting])
        if hidden.wasQuietlyReady { quietReadyMeeting = hidden.meeting }
        if !hidden.jobs.isEmpty { replaceProcessingJobs(processingJobs + hidden.jobs) }
    }

    /// It is gone from the disk too.
    func forgetHiddenMeeting(id: UUID) { hiddenMeetings[id] = nil }

    func hideTask(id: UUID) {
        hiddenTaskIDs.insert(id)
        removeTask(id: id)
    }

    /// False when the task came back in the meantime.
    func forgetHiddenTask(id: UUID) -> Bool { hiddenTaskIDs.remove(id) != nil }

    func presentMeetingDetail(_ content: MeetingDetailContent) {
        presentedMeetingDetail = content
    }

    /// The note was opened: the closed notch stops saying that it is ready.
    func noteOpened(_ id: UUID) {
        if quietReadyMeeting?.id == id { quietReadyMeeting = nil }
        if completedMeeting?.id == id { resetFlow() }
    }

    /// The result strip folds; the ears keep saying it until the note is opened.
    func foldResult() {
        if let meeting = completedMeeting { quietReadyMeeting = meeting }
        resetFlow()
    }

    func dismissMeetingDetail() {
        presentedMeetingDetail = nil
    }

    func replaceProcessingJobs(_ jobs: [ProcessingJob]) {
        processingJobs = jobs.sorted { $0.createdAt < $1.createdAt }
        applyProcessingStatuses()
    }

    func upsertProcessingJob(_ job: ProcessingJob) {
        processingJobs.removeAll { $0.meetingID == job.meetingID }
        processingJobs.append(job)
        processingJobs.sort { $0.createdAt < $1.createdAt }
        applyProcessingStatuses()
    }

    /// The recording is saved, but its transcript waits for the Whisper model. Returns the
    /// meeting when the notch was about to call its notes ready.
    func processingHeld() -> StoredMeeting? {
        guard let meeting = completedMeeting,
              processingJobs.contains(where: { $0.meetingID == meeting.id && $0.state == .queued }) else { return nil }
        resetFlow()
        return meeting
    }

    func processingStarted(_ job: ProcessingJob) {
        upsertProcessingJob(job)
        send(.processingStarted)
    }

    func processingBeganTranscribing() {
        guard case .uploading = meetingFlow else { return }
        send(.uploadCompleted)
    }

    func processingBeganSummarizing() {
        if case .uploading = meetingFlow {
            send(.uploadCompleted)
        }
        guard case .transcribing = meetingFlow else { return }
        send(.transcriptionCompleted)
    }

    /// Action items of meetings processed in this run, for the "Notes and 3 action items"
    /// strip. Set before the flow turns completed, so the strip reads it on first draw.
    private var actionItemCounts: [UUID: Int] = [:]

    func processingCompleted(_ meeting: StoredMeeting, actionItemCount: Int? = nil) {
        actionItemCounts[meeting.id] = actionItemCount
        processingJobs.removeAll { $0.meetingID == meeting.id }
        storedMeetings.removeAll { $0.id == meeting.id }
        storedMeetings.append(meeting)
        storedMeetings.sort { $0.startedAt > $1.startedAt }
        if lastStoredMeeting?.id == meeting.id {
            lastStoredMeeting = meeting
        }

        if case .uploading = meetingFlow {
            send(.uploadCompleted)
        }
        if case .transcribing = meetingFlow {
            send(.transcriptionCompleted)
        }
        if case .summarizing = meetingFlow {
            send(.summaryCompleted(meetingID: meeting.id))
        }
    }

    func processingFailed(_ job: ProcessingJob, error: TranscriptionServiceError) {
        upsertProcessingJob(job)
        switch meetingFlow {
        case .uploading, .transcribing, .summarizing:
            send(.fail(error.appFailure))
        default:
            break
        }
    }

    func applyRecordingRecoveryReport(_ report: RecordingRecoveryReport) {
        recordingRecoverySummary = report.hasResults ? RecordingRecoverySummary(report: report) : nil
    }

    func dismissRecordingRecoverySummary() {
        recordingRecoverySummary = nil
    }

    func selectPanelTab(offset: Int) {
        let tabs = PanelTab.allCases
        guard let currentIndex = tabs.firstIndex(of: selectedTab), !tabs.isEmpty else { return }
        let destination = (currentIndex + offset % tabs.count + tabs.count) % tabs.count
        selectedTab = tabs[destination]
    }

    func updateNotchPanelAvailableSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        notchPanelAvailableSize = size
    }

    func updateNotchPanelPresentation(
        availableSize: CGSize,
        hasPhysicalNotch: Bool
    ) {
        updateNotchPanelAvailableSize(availableSize)
        notchPanelHasPhysicalNotch = hasPhysicalNotch
    }

    @discardableResult
    func toggleNotchPin() -> Bool {
        isNotchPinned.toggle()
        return isNotchPinned
    }

    func recordingFailed(_ failure: AppFailure) {
        updateRecordingCaptureStatus(.idle)
        send(.fail(failure))
    }

    func updateRecordingCaptureStatus(_ status: RecordingCaptureStatus) {
        guard liveTelemetry.recordingCaptureStatus != status else { return }
        liveTelemetry.recordingCaptureStatus = status
    }

    func updateAvailableMicrophones(_ devices: [MicrophoneDevice]) {
        availableMicrophones = devices
    }

    func updateSelectedMicrophoneID(_ deviceID: String?) {
        selectedMicrophoneID = deviceID
    }

    func updateTranscriptionUploadProgress(_ progress: Double) {
        send(.uploadProgress(progress))
    }

    func cancelCurrentFlow() {
        updateRecordingCaptureStatus(.idle)
        recordingSafetyMessage = nil
        send(.cancel)
    }

    var retryPhaseForFailure: MeetingFlowState.Phase? {
        flowMachine.retryPhase
    }

    func recoverFromFailure() {
        guard let failure = userFacingFailure else { return }
        send(failure.isRetryable ? .retry : .reset)
    }

    func resetFlow() {
        recordingSafetyMessage = nil
        send(.reset)
    }

    func updateCalendarAccessState(_ state: CalendarAccessState) {
        calendarAccessState = state
    }

    func updateCalendarIntegrationSnapshot(_ snapshot: CalendarIntegrationSnapshot?) {
        calendarIntegrationSnapshot = snapshot
    }

    func updateCalendarRefreshState(isRefreshing: Bool) {
        isCalendarRefreshing = isRefreshing
    }

    func updateUpcomingMeetings(_ meetings: [Meeting]) {
        upcomingMeetings = meetings.sorted { lhs, rhs in
            if lhs.startDate == rhs.startDate {
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            return lhs.startDate < rhs.startDate
        }
    }

    func upcomingMeeting(matching url: URL) -> Meeting? {
        upcomingMeetings.first { $0.meetingURL == url }
            ?? (nextMeeting?.meetingURL == url ? nextMeeting : nil)
    }

    func updateAudioCapturePermissions(_ permissions: AudioCapturePermissionSnapshot) {
        audioCapturePermissions = permissions
    }

    func updateMeetingSessionDetection(_ snapshot: MeetingSessionDetectionSnapshot) {
        meetingSessionDetection = snapshot
        AppLogger.meetingSessionUpdated(snapshot)
    }

    func presentMeetingLifecyclePrompt(_ prompt: MeetingLifecyclePrompt) {
        meetingLifecyclePrompt = prompt
        selectedTab = .meetings
    }

    func dismissMeetingLifecyclePrompt() {
        meetingLifecyclePrompt = nil
    }

    func updateMeetingMicrophoneGate(_ gate: MeetingMicrophoneGate) {
        meetingMicrophoneGate = gate
    }

    func updateAccessibilityPermission(granted: Bool) {
        accessibilityPermissionGranted = granted
    }

    func replaceTasks(_ tasks: [TaskItem]) {
        self.tasks = tasks.filter { !hiddenTaskIDs.contains($0.id) }
        refreshTaskCount()
    }

    func upsertTask(_ task: TaskItem) {
        hiddenTaskIDs.remove(task.id)
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
        refreshTaskCount()
    }

    func removeTask(id: UUID) {
        tasks.removeAll { $0.id == id }
        refreshTaskCount()
    }

    func resetPersistedContent() {
        dictationHistory = []
        dictationDailyWords = DictationDailyWords()
        dictationState = .idle
        updateDictationPartialTranscript("")
        updateDictationLevel(0)
        storedMeetings = []
        hiddenMeetings = [:]
        hiddenTaskIDs = []
        pendingDeletion = nil
        quietReadyMeeting = nil
        lastStoredMeeting = nil
        lastRecordingResult = nil
        processingJobs = []
        actionItemCounts.removeAll()
        tasks = []
        recordingRecoverySummary = nil
        presentedMeetingDetail = nil
        refreshTaskCount()
        if !meetingFlow.requiresTerminationConfirmation {
            send(.reset)
        }
    }

    var activeTasks: [TaskItem] {
        tasks
            .filter(\.isActive)
            .sorted { $0.createdAt < $1.createdAt }
    }

    func taskPresentation(now: Date = Date(), calendar: Calendar = .current) -> TaskListPresentation {
        TaskListPresentation(tasks: tasks, now: now, calendar: calendar)
    }

    /// The task the user marked as being worked on, shown in the closed notch.
    var focusedTask: TaskItem? {
        tasks
            .filter { $0.status == .inProgress && !$0.isArchived }
            .max { ($0.startedAt ?? .distantPast) < ($1.startedAt ?? .distantPast) }
    }

    func updateTaskStorageStatus(_ status: TaskStorageStatus) {
        taskStorageStatus = status
    }

    func updateDictationState(_ state: DictationState) {
        guard dictationState != state else { return }
        dictationState = state
    }

    func updateDictationLevel(_ level: Float) {
        guard liveTelemetry.dictationLevel != level else { return }
        liveTelemetry.dictationLevel = level
    }

    func updateDictationPartialTranscript(_ text: String) {
        guard liveTelemetry.dictationPartialTranscript != text else { return }
        liveTelemetry.dictationPartialTranscript = text
    }

    func updateDictationHistory(_ history: [DictationHistoryEntry]) {
        dictationHistory = history
    }

    func updateDictationDailyWords(_ days: DictationDailyWords) {
        dictationDailyWords = days
    }

    /// Where an app update is (downloading, ready, restarting).
    @Published private(set) var updatePhase: AppUpdatePhase = .idle
    /// Update strips already answered.
    @Published private(set) var updateNotices = AppUpdateNotices()
    /// Set for a few seconds after launching a new version: the "Updated" strip.
    @Published private(set) var justUpdatedTo: AppUpdateVersion?

    /// "Check for Updates" in Settings: checking, up to date, or couldn't check.
    @Published private(set) var updateCheck: AppUpdateCheck = .idle

    func updateUpdateCheck(_ check: AppUpdateCheck) {
        guard updateCheck != check else { return }
        updateCheck = check
    }

    func updateUpdatePhase(_ phase: AppUpdatePhase) {
        guard updatePhase != phase else { return }
        updatePhase = phase
    }

    /// Later on the ready strip: the strip goes, a quiet mark stays.
    func dismissUpdateReady() {
        updateNotices.laterVersion = updatePhase.version?.shortVersion
    }

    /// OK on "Update installs after this call".
    func acknowledgeUpdateDuringRecording() {
        updateNotices.duringRecordingVersion = updatePhase.version?.shortVersion
    }

    func showJustUpdated(_ version: AppUpdateVersion?) {
        guard justUpdatedTo != version else { return }
        justUpdatedTo = version
    }

    /// The key that starts dictation, as the closed notch names it ("fn", "⌥", "⌘"); nil
    /// when dictation is off or uses a custom shortcut.
    @Published private(set) var dictationKeyHint: String?

    func updateDictationKeyHint(_ hint: String?) {
        guard dictationKeyHint != hint else { return }
        dictationKeyHint = hint
    }

    func updateDictationAvailability(_ availability: DictationAvailability) {
        dictationAvailability = availability
    }

    var completedMeeting: StoredMeeting? {
        guard case .completed(let meetingID) = meetingFlow else { return nil }
        return storedMeetings.first { $0.id == meetingID }
    }

    /// Action items in the completed meeting's notes; nil when unknown or without notes.
    var completedActionItemCount: Int? {
        guard case .completed(let meetingID) = meetingFlow else { return nil }
        return actionItemCounts[meetingID]
    }

    @discardableResult
    func applyMeetingSnapshot(
        _ snapshot: MeetingReminderSnapshot,
        shouldPresent: Bool
    ) -> Bool {
        nextMeeting = snapshot.nextMeeting
        meetingReminderLevel = snapshot.level
        secondsUntilMeeting = snapshot.secondsUntilStart

        guard let meeting = snapshot.nextMeeting, snapshot.level != .none else {
            if case .upcomingMeeting = meetingFlow {
                send(.dismissedUpcomingMeeting)
            }
            suppressedReminderKey = nil
            return false
        }

        guard snapshot.presentationKey != suppressedReminderKey else {
            return false
        }

        switch meetingFlow {
        case .idle, .upcomingMeeting:
            send(.detectedUpcomingMeeting(meeting))
            return shouldPresent
        default:
            return false
        }
    }

    func dismissCurrentMeetingReminder() {
        let snapshot = MeetingReminderSnapshot(
            nextMeeting: nextMeeting,
            level: meetingReminderLevel,
            secondsUntilStart: secondsUntilMeeting
        )
        suppressedReminderKey = snapshot.presentationKey
        send(.dismissedUpcomingMeeting)
    }

    var requiresTerminationConfirmation: Bool {
        meetingFlow.requiresTerminationConfirmation
    }

    private func syncFailureFromFlow() {
        if case .failed(let failure) = meetingFlow {
            userFacingFailure = failure
        } else {
            userFacingFailure = nil
        }
    }

    private func applyProcessingStatuses() {
        let jobsByMeetingID = Dictionary(
            processingJobs.map { ($0.meetingID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for index in storedMeetings.indices {
            guard let job = jobsByMeetingID[storedMeetings[index].id] else { continue }
            storedMeetings[index].processingStatus = job.state == .failed ? .failed : .processing
        }
        if let lastStoredMeeting,
           let updated = storedMeetings.first(where: { $0.id == lastStoredMeeting.id }) {
            self.lastStoredMeeting = updated
        }
        if let detail = presentedMeetingDetail,
           let updated = storedMeetings.first(where: { $0.id == detail.id }) {
            presentedMeetingDetail = MeetingDetailContent(
                meeting: updated,
                storedTranscription: detail.storedTranscription,
                markdown: detail.markdown,
                audioURL: detail.audioURL
            )
        }
    }

    private func refreshTaskCount() {
        activeTaskCount = tasks.lazy.filter(\.isActive).count
    }
}
