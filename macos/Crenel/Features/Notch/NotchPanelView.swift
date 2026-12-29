import SwiftUI

struct NotchPanelView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onRequestCalendarAccess: () -> Void
    let onOpenMeetingURL: (URL) -> Void
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void
    let onToggleMeetingMicrophone: () -> Void
    let onDismissMeetingPrompt: () -> Void
    let onContinueRecording: () -> Void
    let onConfirmMeetingEnded: () -> Void
    let onCancelFlow: () -> Void
    let onRecoverFromFailure: (AppFailure) -> Void
    let onOpenStoredMeeting: (StoredMeeting) -> Void
    let onCopyText: (String) -> Void
    let onExportMarkdown: (String, StoredMeeting) -> Void
    let onExportMeeting: (MeetingExportFormat, StoredMeeting, StoredTranscription) -> Void
    let onRevealAudio: (URL) -> Void
    let onDeleteStoredMeeting: (StoredMeeting) -> Void
    let onRetryStoredMeeting: (StoredMeeting) -> Void
    let onOpenRecovery: () -> Void
    let onTogglePin: () -> Void
    let onRelaunchApplication: () -> Void
    let analysisActions: MeetingAnalysisActions

    init(
        onRequestCalendarAccess: @escaping () -> Void = {},
        onOpenMeetingURL: @escaping (URL) -> Void = { _ in },
        onStartRecording: @escaping () -> Void = {},
        onStopRecording: @escaping () -> Void = {},
        onToggleMeetingMicrophone: @escaping () -> Void = {},
        onDismissMeetingPrompt: @escaping () -> Void = {},
        onContinueRecording: @escaping () -> Void = {},
        onConfirmMeetingEnded: @escaping () -> Void = {},
        onCancelFlow: @escaping () -> Void = {},
        onRecoverFromFailure: @escaping (AppFailure) -> Void = { _ in },
        onOpenStoredMeeting: @escaping (StoredMeeting) -> Void = { _ in },
        onCopyText: @escaping (String) -> Void = { _ in },
        onExportMarkdown: @escaping (String, StoredMeeting) -> Void = { _, _ in },
        onExportMeeting: @escaping (MeetingExportFormat, StoredMeeting, StoredTranscription) -> Void = { _, _, _ in },
        onRevealAudio: @escaping (URL) -> Void = { _ in },
        onDeleteStoredMeeting: @escaping (StoredMeeting) -> Void = { _ in },
        onRetryStoredMeeting: @escaping (StoredMeeting) -> Void = { _ in },
        onOpenRecovery: @escaping () -> Void = {},
        onTogglePin: @escaping () -> Void = {},
        onRelaunchApplication: @escaping () -> Void = {},
        analysisActions: MeetingAnalysisActions = MeetingAnalysisActions(),
        brief: MeetingBriefState = MeetingBriefState()
    ) {
        _brief = State(initialValue: brief)
        self.analysisActions = analysisActions
        self.onRequestCalendarAccess = onRequestCalendarAccess
        self.onOpenMeetingURL = onOpenMeetingURL
        self.onStartRecording = onStartRecording
        self.onStopRecording = onStopRecording
        self.onToggleMeetingMicrophone = onToggleMeetingMicrophone
        self.onDismissMeetingPrompt = onDismissMeetingPrompt
        self.onContinueRecording = onContinueRecording
        self.onConfirmMeetingEnded = onConfirmMeetingEnded
        self.onCancelFlow = onCancelFlow
        self.onRecoverFromFailure = onRecoverFromFailure
        self.onOpenStoredMeeting = onOpenStoredMeeting
        self.onCopyText = onCopyText
        self.onExportMarkdown = onExportMarkdown
        self.onExportMeeting = onExportMeeting
        self.onRevealAudio = onRevealAudio
        self.onDeleteStoredMeeting = onDeleteStoredMeeting
        self.onRetryStoredMeeting = onRetryStoredMeeting
        self.onOpenRecovery = onOpenRecovery
        self.onTogglePin = onTogglePin
        self.onRelaunchApplication = onRelaunchApplication
    }

    @Environment(\.crenelNotchMetrics) private var notchMetrics
    @Environment(\.crenelNotchOpenedAt) private var notchOpenedAt
    /// Tabs built so far in this opening of the panel.
    @State private var brief: MeetingBriefState
    @State private var meetingQuery = ""
    @FocusState private var meetingFocus: Bool
    @State private var mountedTabs: Set<AppState.PanelTab> = []

    var body: some View {
        let layout = NotchPanelLayout(
            availableSize: appState.notchPanelAvailableSize,
            preferredWidth: Hud.Notch.openWidth
        )

        let showsLiveStrip = appState.meetingFlow.isRecording &&
            (appState.selectedTab != .meetings || appState.presentedMeetingDetail != nil || appState.notchRoute != nil)
        let extraHeight: CGFloat = (showsLiveStrip ? 46 : 0) +
            (asksAboutMeeting ? 50 : 0) +
            (showsMeetingTabs ? MeetingDetailToolbar.tabsHeight : 0) +
            (undoableDeletion == nil ? 0 : NotchUndoLine.height) +
            (appState.updatePhase.isReady && !appState.meetingFlow.isRecording && appState.presentedMeetingDetail == nil ? 32 : 0)

        VStack(alignment: .leading, spacing: 0) {
            // The camera band is the chrome. It sits outside the scroll view, so it stays
            // in place while the content scrolls.
            NotchBand(onTogglePin: onTogglePin, meetingSection: brief.section, isPlain: isTakenOver)
            VStack(spacing: 0) {
                if !coversTabs, let detail = appState.presentedMeetingDetail {
                    MeetingDetailToolbar(content: detail, onBack: {
                        if brief.tool != nil { brief.tool = nil }
                        else if brief.isChatting { brief.isChatting = false }
                        else if brief.section == .details { brief.section = .notes }
                        else { appState.dismissMeetingDetail() }
                    }, onCopyText: onCopyText, brief: $brief)
                        .padding(.horizontal, Hud.Layout.edge)
                }
            }
            .hudPage(!coversTabs ? appState.presentedMeetingDetail?.id.uuidString ?? "" : "")
            if case .recording(let start) = appState.meetingFlow, showsLiveStrip, !isTakenOver {
                liveStrip(start)
            }

            // A prompt that arrives while the panel is open shows its strip line here;
            // with the panel closed it is the strip under the ears.
            NotchPanelPromptLine(actions: promptActions)

            NotchPanelScrollableContent(
                pageID: page,
                maximumHeight: max(0, layout.maximumContentHeight - extraHeight),
                bottomContentInset: 0
            ) {
                ZStack(alignment: .top) {
                    takeover
                    if !coversTabs, let detail = appState.presentedMeetingDetail {
                        MeetingDetailView(
                            content: detail, brief: $brief,
                            onCopyText: onCopyText,
                            onExportMarkdown: { markdown in
                                onExportMarkdown(markdown, detail.meeting)
                            },
                            onExport: { format in
                                guard let transcription = detail.storedTranscription else { return }
                                onExportMeeting(format, detail.meeting, transcription)
                            },
                            onRevealAudio: onRevealAudio,
                            onRetry: onRetryStoredMeeting,
                            onDelete: onDeleteStoredMeeting,
                            analysisActions: analysisActions,
                            isProcessing: appState.processingJobs.contains { $0.meetingID == detail.id && $0.state != .failed },
                            linkedTasks: appState.tasks.filter { $0.sourceMeetingID == detail.id }
                        )
                        .id(detail.id)
                        .environment(\.transcriptionNeedsModel, appState.transcriptionNeedsModel)
                    }
                    // Tabs stay built once shown: switching only changes which one is
                    // visible, instead of building a whole surface (≈50 ms) on the click.
                    ForEach(AppState.PanelTab.allCases) { tab in
                        if mountedTabs.contains(tab) || (!coversTabs && appState.presentedMeetingDetail == nil && tab == appState.selectedTab) {
                            tabContent(tab)
                                .modifier(PanelTabVisibility(
                                    isActive: !coversTabs && appState.presentedMeetingDetail == nil && appState.selectedTab == tab
                                ))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                // Tabs cross-fade on their own (`PanelTabVisibility`).
                .hudPage(page.hasPrefix("tab.") ? "tab" : page)
                // Content containers sit 10 from the walls; rows add their own 10, so ink is at 20.
                .padding(.horizontal, Hud.Notch.openInset)
            }
            .padding(.top, NotchPanelLayout.bandGap)
            if asksAboutMeeting, let detail = appState.presentedMeetingDetail, let model = controls.meetingChat {
                MeetingQuestionField(meetingID: detail.id, model: model) { brief.isChatting = true }
                    .padding(.horizontal, Hud.Layout.edge).padding(.top, 10)
            }
            if let deletion = undoableDeletion {
                NotchUndoLine(deletion: deletion).padding(.horizontal, Hud.Layout.edge).id(deletion.id).transition(.hudFade)
            }
        }
        .hudMove(undoableDeletion)
        .padding(.bottom, Hud.Notch.openBottom)
        .frame(width: layout.width)
        .environment(\.colorScheme, .dark)
        .environment(\.hudRelief, true)
        // Gauges inside sweep once when the panel opens from closed, not on tab changes.
        .environment(\.notchPanelIgnites, NotchPanelIgnition.ignites(openedAt: notchOpenedAt, reduceMotion: reduceMotion))
        .onMoveCommand { direction in
            guard appState.presentedMeetingDetail == nil, !coversTabs else { return }
            // Never steal Left/Right arrows while the user is typing in a text field.
            if NSApp.keyWindow?.firstResponder is NSTextView { return }
            switch direction {
            case .left:
                appState.selectPanelTab(offset: -1)
            case .right:
                appState.selectPanelTab(offset: 1)
            default:
                break
            }
        }
        .onChange(of: appState.presentedMeetingDetail?.id) { _, _ in brief = MeetingBriefState() }
        .onAppear { mountedTabs.insert(appState.selectedTab) }
        .onChange(of: appState.selectedTab) { _, tab in mountedTabs.insert(tab) }
        .task {
            // Build the other tabs once the opening motion has settled, so the first
            // switch to them is as quick as the rest.
            try? await Task.sleep(for: .seconds(1.1))
            guard !Task.isCancelled, !isTakenOver else { return }
            mountedTabs.formUnion(AppState.PanelTab.allCases)
        }
    }

    private var asksAboutMeeting: Bool {
        !coversTabs && !brief.isChatting && brief.tool == nil && controls.meetingChat != nil
            && appState.presentedMeetingDetail?.storedTranscription != nil
    }

    private var showsMeetingTabs: Bool {
        !coversTabs && appState.presentedMeetingDetail.map(brief.showsTabs) ?? false
    }

    /// Something deleted here a moment ago.
    private var undoableDeletion: PendingDeletion? {
        isTakenOver ? nil : appState.pendingDeletion.flatMap { $0.isInNotch ? $0 : nil }
    }

    /// Setup or a permission question holds the whole panel.
    private var isTakenOver: Bool { appState.accessRequest != nil || appState.setup != nil }
    private var coversTabs: Bool { isTakenOver || appState.notchRoute != nil }

    /// The one page under the band. Its name changes with every page change.
    private var page: String {
        if let request = appState.accessRequest { return "access.\(request.id)" }
        if appState.setup != nil { return "setup" }
        if let route = appState.notchRoute { return "route.\(route.id)" }
        if let detail = appState.presentedMeetingDetail {
            if let tool = brief.tool { return "meeting.\(detail.id).\(tool.id)" }
            if !brief.isChatting, brief.section == .transcript { return NotchScroller.transcriptPage(detail.id) }
            let depth = brief.isChatting ? 3 : MeetingSection.allCases.firstIndex(of: brief.section) ?? 0
            return "meeting.\(detail.id).\(depth)"
        }
        return "tab.\(appState.selectedTab.rawValue)"
    }

    @ViewBuilder private var takeover: some View {
        if let request = appState.accessRequest {
            AccessSurface(request: request, recording: accessRecording,
                          onSkip: controls.permissions.skip, onOpenSettings: controls.permissions.openSettings)
                .id(request.id)
        } else if let setup = appState.setup {
            SetupSurface(model: setup)
        } else if let route = appState.notchRoute {
            NotchRoutePage(route: route, onOpenMeetingURL: onOpenMeetingURL, onStartRecording: onStartRecording,
                           onOpenStoredMeeting: onOpenStoredMeeting)
                .id(route.id)
        }
    }

    private var accessRecording: AccessSurface.Recording? {
        guard case .recording(let start) = appState.meetingFlow else { return nil }
        return .init(startedAt: start, isPaused: appState.recordingCaptureStatus.isPaused)
    }

    @ViewBuilder
    private func tabContent(_ tab: AppState.PanelTab) -> some View {
        switch tab {
        case .meetings:
            MeetingStatusView(
                onRequestCalendarAccess: onRequestCalendarAccess,
                onOpenMeetingURL: onOpenMeetingURL,
                onStartRecording: onStartRecording,
                onStopRecording: onStopRecording,
                onToggleMeetingMicrophone: onToggleMeetingMicrophone,
                onDismissMeetingPrompt: onDismissMeetingPrompt,
                onContinueRecording: onContinueRecording,
                onConfirmMeetingEnded: onConfirmMeetingEnded,
                onCancelFlow: onCancelFlow,
                onRecoverFromFailure: onRecoverFromFailure,
                onOpenStoredMeeting: onOpenStoredMeeting,
                onRelaunchApplication: onRelaunchApplication,
                onShowRecordings: { appState.selectedTab = .recordings }
            )
        case .recordings:
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    DesktopSearchField(text: $meetingQuery, prompt: "Find a meeting", focus: $meetingFocus)
                    if !appState.meetingFlow.isRecording {
                        HudButton("Record", lamp: .red, action: onStartRecording)
                            .disabled(appState.requiresTerminationConfirmation)
                    }
                }.padding(.horizontal, 10)
                RecentMeetingsList(
                meetings: DesktopMeetingSearch.filter(appState.storedMeetings, query: meetingQuery),
                onOpen: onOpenStoredMeeting,
                onDelete: onDeleteStoredMeeting,
                onRetry: onRetryStoredMeeting,
                weekMeetings: appState.storedMeetings,
                recovery: appState.recordingRecoverySummary,
                onOpenRecovery: onOpenRecovery,
                onDismissRecovery: appState.dismissRecordingRecoverySummary
            )
                .equatable()
            }
        case .tasks:
            TasksView()
        }
    }

    @Environment(\.crenelActions) private var controls

    private func liveStrip(_ start: Date) -> some View {
        let paused = appState.recordingCaptureStatus.isPaused
        return HStack(spacing: 6) {
            Button {
                appState.dismissMeetingDetail()
                appState.selectedTab = .meetings
            } label: {
                HStack {
                    HudLamp(paused ? .amber : .red, form: .dot)
                    Text(start, style: .timer).monospacedDigit()
                    Text(paused ? "Paused" : appState.todayFlowMemory.recordingMeeting?.title ?? "Recording").lineLimit(1)
                    Spacer()
                }
            }.buttonStyle(.plain)
            HudIconButton(appState.meetingMicrophoneGate?.permitsAudio == false ? .micOff : .mic, help: "Toggle microphone", action: onToggleMeetingMicrophone)
                .disabled(paused || appState.meetingMicrophoneGate == nil)
            HudIconButton(.screenshot, help: "Take screenshot", action: controls.takeScreenshot).disabled(paused)
            HudIconButton(paused ? .play : .pause, help: paused ? "Resume" : "Pause", action: controls.togglePause)
            HudButton("Stop", glyph: .stop, kind: .danger, size: .small, action: onStopRecording)
        }.hud(.label).frame(height: 38).driveRule().padding(.horizontal, Hud.Layout.edge).padding(.top, 6)
    }

    private var promptActions: NotchStripActions {
        NotchStripActions(
            startRecording: onStartRecording,
            dismissPrompt: onDismissMeetingPrompt,
            continueRecording: onContinueRecording,
            confirmMeetingEnded: onConfirmMeetingEnded,
            acknowledgeUpdateDuringRecording: appState.acknowledgeUpdateDuringRecording
        )
    }

}

/// A built tab that is not selected: no height, invisible, no clicks, and its loops and
/// shortcuts (`hudShortcut`) paused. `.disabled` is not used: it would re-resolve every
/// button in the tab on each switch. The two fade into each other,
/// while the panel's height already follows the new one.
private struct PanelTabVisibility: ViewModifier {
    let isActive: Bool
    /// One per tab for the life of the panel; only its flag flips.
    @State private var visibility = HudVisibility()

    func body(content: Content) -> some View {
        content
            .environment(\.hudVisibility, visibility)
            // Its own height in both states, so its text never re-wraps while it fades.
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: isActive ? nil : 0, alignment: .top)
            .animation(Hud.Motion.page) { $0.opacity(isActive ? 1 : 0) }
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .onAppear { visibility.isHidden = !isActive }
            .onChange(of: isActive) { _, active in visibility.isHidden = !active }
    }
}

/// The strip's line inside the open panel: a call was detected, or a recorded call seems
/// to have ended, while the panel was already open.
private struct NotchPanelPromptLine: View {
    @EnvironmentObject private var appState: AppState
    let actions: NotchStripActions

    var body: some View {
        if appState.meetingLifecyclePrompt != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let state = appState.closedNotchState(now: context.date)
                if state.isPrompt {
                    NotchClosedView(state: state, now: context.date, actions: actions, showsEars: false)
                        .padding(.horizontal, Hud.Notch.openInset)
                        .padding(.top, NotchPanelLayout.bandGap)
                }
            }
            .transition(.hudFade)
        }
    }
}

private extension NotchClosedState {
    var isPrompt: Bool {
        switch self {
        case .callDetected: true
        case .recording(_, let prompt): prompt != nil
        default: false
        }
    }
}

/// Shows short content at its natural height and scrolls content taller than the cap.
/// One scroll container for all content, so view state (an open task card, a typed
/// draft) survives content growing past the cap.
struct NotchPanelScrollableContent<Content: View>: View {
    /// Its name changes with every page; `NotchScroller` knows where each was left.
    let pageID: String
    @State private var position = ScrollPosition(edge: .top)
    @State private var scroller = NotchScroller()
    let maximumHeight: CGFloat
    let bottomContentInset: CGFloat
    let content: Content

    init(
        pageID: String = "",
        maximumHeight: CGFloat,
        bottomContentInset: CGFloat = 0,
        @ViewBuilder content: () -> Content
    ) {
        self.pageID = pageID
        self.maximumHeight = maximumHeight
        self.bottomContentInset = bottomContentInset
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content
                    .padding(.bottom, bottomContentInset)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in scroller.offset = y }
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.2) { ids in
                if !ids.isEmpty { scroller.visible = Set(ids) }
            }
            .onChange(of: pageID) { old, new in
                scroller.leave(old)
                switch scroller.enter(new) {
                case .offset(let y): position.scrollTo(y: y)
                case .line(let line, let centered): proxy.scrollTo(line, anchor: centered ? .center : .top)
                }
            }
            .onAppear { scroller.scrollTo = { proxy.scrollTo($0, anchor: $1) } }
        }
        .environment(\.notchScroller, scroller)
        // On macOS the scroll view has the ideal height of its document. Ask for that
        // size with the viewport cap in the same layout pass, including on first mount.
        .frame(maxHeight: maximumHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What was just deleted, at the foot of the panel, with the way back.
struct NotchUndoLine: View {
    let deletion: PendingDeletion
    static let height: CGFloat = 44

    var body: some View {
        HStack(spacing: 10) {
            HudIcon(.trash, size: 14).foregroundStyle(Hud.Ink.ink2)
            Text(verbatim: deletion.text).hud(.label, Hud.Ink.ink1).fixedSize()
            Text(verbatim: deletion.name).hud(.meta).lineLimit(1)
            Spacer(minLength: 0)
            HudButton("Undo", size: .small, action: deletion.undo).hudShortcut("z", modifiers: .command)
        }
        .frame(height: Self.height, alignment: .bottom)
        .accessibilityElement(children: .contain)
    }
}

enum DictationStatusText {
    static func title(for state: DictationState) -> String {
        switch state {
        case .idle: "Dictation ready"
        case .listening: "Listening"
        case .transcribing: "Transcribing"
        case .refining: "Refining"
        case .inserting: "Inserting"
        case .inserted(let summary): summary.message
        case .failed(let failure): failure.message
        }
    }

    static func short(for failure: DictationFailure) -> String {
        switch failure {
        case .targetChanged, .noFocusedTextField: "Copied"
        case .speechAssetsDownloading: "Downloading"
        case .speechAssetsMissing: "Not downloaded"
        case .accessibilityPermissionMissing, .inputMonitoringPermissionMissing, .microphonePermissionDenied: "Needs access"
        case .tooShort, .noSpeechDetected: "No speech"
        default: "Failed"
        }
    }
}

#if DEBUG
private struct NotchPanelAuditPreview: View {
    @StateObject private var appState: AppState
    let profile: NotchPreviewProfile

    init(profile: NotchPreviewProfile) {
        self.profile = profile
        let startedAt = Date().addingTimeInterval(-83)
        let initialFlow: MeetingFlowState = profile.auditFocus == .voiceOver
            ? .recording(startedAt: startedAt)
            : .idle
        let state = AppState(initialFlow: initialFlow)
        if profile.auditFocus == .keyboard {
            state.selectedTab = .tasks
        }
        if profile.auditFocus == .voiceOver {
            state.updateMeetingMicrophoneGate(
                MeetingMicrophoneGate(recordingStartedAt: startedAt)
            )
        }
        _appState = StateObject(wrappedValue: state)
    }

    var body: some View {
        NotchPanelView()
            .environmentObject(appState)
            .environment(
                \.colorScheme,
                profile.colorScheme == .light ? .light : .dark
            )
            .contrast(profile.increasedContrast ? 1.35 : 1)
            .transaction { transaction in
                if profile.reducesMotion {
                    }
            }
    }
}

#Preview("Light · Standard") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[0])
}

#Preview("Dark · Standard") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[1])
}

#Preview("Light · Increase Contrast") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[2])
}

#Preview("Dark · Reduce Motion") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[3])
}

#Preview("Keyboard · Tasks") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[4])
}

#Preview("VoiceOver · Recording") {
    NotchPanelAuditPreview(profile: NotchPreviewProfile.requiredMatrix[5])
}
#endif
