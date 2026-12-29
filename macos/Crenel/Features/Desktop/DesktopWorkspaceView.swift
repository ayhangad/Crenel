import AppKit
import SwiftUI

enum DesktopSection: String, CaseIterable, Identifiable {
    case today, meetings, tasks, dictation, settings
    var id: Self { self }
    var title: String {
        switch self {
        case .today: "Today"
        case .meetings: "Meetings"
        case .tasks: "Tasks"
        case .dictation: "Dictation"
        case .settings: "Settings"
        }
    }
    var glyph: HudGlyph {
        switch self {
        case .today: .gauge
        case .meetings: .people
        case .tasks: .queue
        case .dictation: .waveform
        case .settings: .sliders
        }
    }
}

@MainActor
final class DesktopNavigation: ObservableObject {
    @Published var section: DesktopSection = .today
    @Published var selectedMeeting: UUID? {
        didSet { if oldValue != selectedMeeting { meetingSection = .notes } }
    }
    @Published var meetingSection = MeetingSection.notes
    /// The line a source points at; the transcript scrolls there once and clears it.
    @Published var moment: DesktopMoment?
    @Published var sidebarHidden = false
    @Published var searching = false
    @Published var creatingTask = false
    @Published var editingTask: TaskItem?
    @Published var isVisible = false
    @Published var settingsCategory = SettingsCategory.general

    /// Opens a source of an answer: its transcript at that time, or its notes.
    func open(_ source: MeetingAnswer.Source) {
        section = .meetings
        selectedMeeting = source.meetingID
        meetingSection = source.time == nil ? .notes : .transcript
        moment = source.time.map { DesktopMoment(meetingID: source.meetingID, time: $0) }
    }
}

struct DesktopMoment: Equatable {
    let meetingID: UUID
    let time: TimeInterval
}

extension NSWindow {
    /// Crenel runs as a menu-bar (accessory) app, and an accessory app's window is ordered in
    /// on whatever Space is showing, even another app's full-screen Space. Become a regular
    /// app first and show the window once that has taken effect, so macOS puts it on a
    /// desktop like any other app window.
    func presentAsRegularAppWindow() {
        collectionBehavior.remove([.canJoinAllSpaces, .moveToActiveSpace, .fullScreenAuxiliary])
        collectionBehavior.insert(.managed)
        let wasAccessory = NSApp.activationPolicy() != .regular
        if wasAccessory { NSApp.setActivationPolicy(.regular) }
        let show = { [weak self] in
            guard let self else { return }
            deminiaturize(nil)
            makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        if wasAccessory { DispatchQueue.main.async(execute: show) } else { show() }
    }
}

extension Notification.Name {
    static let openDesktopWorkspace = Notification.Name("Crenel.openDesktopWorkspace")
    static let desktopDidClose = Notification.Name("Crenel.desktopDidClose")
    static let openDesktopSettings = Notification.Name("Crenel.openDesktopSettings")
}

struct DesktopSettingsLink<Label: View>: View {
    var category: SettingsCategory = .general
    @ViewBuilder let label: () -> Label
    var body: some View {
        Button { NotificationCenter.default.post(name: .openDesktopSettings, object: nil, userInfo: ["category": category.rawValue]) } label: { label() }
    }
}

@MainActor
final class DesktopWindowController: NSWindowController, NSWindowDelegate {
    let navigation = DesktopNavigation()

    /// The smallest content size the three-column Meetings page still reads at.
    static let minimumSize = NSSize(width: 1_030, height: 680)

    init(delegate: AppDelegate) {
        let size = NSSize(width: Hud.Window.size.width, height: Hud.Window.size.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Crenel"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(Hud.Layer.window)
        window.contentMinSize = Self.minimumSize
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        let hostingView = NSHostingView(rootView:
            DesktopWindowHost(delegate: delegate, navigation: navigation)
                .environment(\.crenelActions, delegate.crenelActions)
                .environmentObject(delegate.appState))
        hostingView.sizingOptions = []
        window.contentView = hostingView
        window.setContentSize(size)
        window.delegate = self
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present(section: DesktopSection? = nil, category: SettingsCategory? = nil) {
        if let category { navigation.settingsCategory = category }
        if let section { navigation.section = section }
        navigation.isVisible = true
        window?.presentAsRegularAppWindow()
    }

    func windowWillClose(_ notification: Notification) {
        // The notch and background recording continue after the workspace closes.
        navigation.isVisible = false
        NotificationCenter.default.post(name: .desktopDidClose, object: nil)
        NSApp.returnToAccessoryIfNoWindows(closing: window)
    }
}

/// Mounts `DesktopWorkspaceView` only while the desktop window is open so hidden windows
/// don't keep clocks, audio monitors, or `AppState` observers alive.
private struct DesktopWindowHost: View {
    let delegate: AppDelegate
    @ObservedObject var navigation: DesktopNavigation

    var body: some View {
        if navigation.isVisible {
            DesktopWorkspaceView(delegate: delegate, navigation: navigation)
        } else {
            Color(Hud.Layer.window)
                .ignoresSafeArea()
        }
    }
}

/// The desktop window: a sidebar rail and one page beside it. Three layers — sidebar,
/// window floor, and the meeting sheet one layer up.
struct DesktopWorkspaceView: View {
    let actions: DesktopActions
    @ObservedObject var navigation: DesktopNavigation
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var controls
    @StateObject private var preferences: DesktopPreferencesModel
    @AppStorage("driveLight") private var light = false
    @StateObject private var index = DesktopMeetingIndex()
    @StateObject private var questions: MeetingQuestionModel

    @MainActor
    init(delegate: AppDelegate, navigation: DesktopNavigation) {
        self.init(actions: DesktopActions(delegate: delegate), navigation: navigation)
    }

    @MainActor
    init(actions: DesktopActions, navigation: DesktopNavigation, preferences: DesktopPreferencesModel? = nil,
         questions: MeetingQuestionModel? = nil) {
        _questions = StateObject(wrappedValue: questions ?? MeetingQuestionModel())
        self.actions = actions
        self.navigation = navigation
        _preferences = StateObject(wrappedValue: preferences ?? DesktopPreferencesModel())
    }

    var body: some View {
        HStack(spacing: 0) {
            if !navigation.sidebarHidden {
                DesktopSidebar(actions: actions, navigation: navigation, openSettings: openSettings)
                    .transition(.hudFade)
            }
            HudPages(id: navigation.section) { page }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, navigation.sidebarHidden ? 30 : 0)
                .background(Hud.Layer.window)
                .hudSurface(Hud.Layer.window)
        }
        .ignoresSafeArea()
        .foregroundStyle(Hud.Ink.ink1)
        .overlay(alignment: .topLeading) {
            Button { navigation.sidebarHidden.toggle() } label: { HudIcon(.sidebar, size: 16) }
                .buttonStyle(HudButtonStyle(kind: .icon))
                .padding(.leading, navigation.sidebarHidden ? 82 : Hud.Window.sidebarWidth - 46)
                .padding(.top, 4)
                .help("Toggle sidebar")
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
        .hudMove(navigation.sidebarHidden)
        .overlay(alignment: .bottom) {
            if let deletion = appState.pendingDeletion, !deletion.isInNotch {
                DeletionUndoBar(deletion: deletion).padding(.bottom, 22)
                    .padding(.leading, navigation.sidebarHidden ? 0 : Hud.Window.sidebarWidth)
                    .id(deletion.id).transition(.hudFade)
            }
        }
        .hudMove(appState.pendingDeletion)
        .background {
            Group {
                Button("Search Crenel") { navigation.searching = true }.keyboardShortcut("k", modifiers: .command)
                Button("Settings") { openSettings(.general) }.keyboardShortcut(",", modifiers: .command)
                Button("New task or chat") {
                    if navigation.section == .meetings, let id = navigation.selectedMeeting,
                       let model = controls.meetingChat {
                        NotificationCenter.default.post(name: .driveChatRequested, object: id)
                        Task { await model.prepareComposer(for: id, fresh: true) }
                    } else {
                        navigation.creatingTask = true
                    }
                }.keyboardShortcut("n", modifiers: .command)
                Button("Start or stop recording") {
                    if appState.meetingFlow.isRecording { actions.stopRecording() }
                    else if !appState.requiresTerminationConfirmation { actions.startRecording() }
                }.keyboardShortcut("r", modifiers: .command)
                if appState.meetingFlow.isRecording && appState.meetingMicrophoneGate != nil {
                    Button("Toggle microphone", action: actions.toggleMicrophone)
                        .keyboardShortcut("m", modifiers: [.option, .command])
                }
            }.opacity(0).accessibilityHidden(true)
        }
        .sheet(isPresented: $navigation.searching) {
            DriveSearch(navigation: navigation, index: index)
                .closesOnClickOutside { navigation.searching = false }
        }
        .sheet(isPresented: $navigation.creatingTask) {
            TaskEditCard(task: TaskItem(title: "", dueDate: Calendar.current.startOfDay(for: Date())),
                         now: Date(), creating: true) { navigation.creatingTask = false }
        }
        .sheet(item: $navigation.editingTask) { task in
            TaskEditCard(task: task, now: Date(),
                         sourceMeetingTitle: appState.storedMeetings.first { $0.id == task.sourceMeetingID }?.title) {
                navigation.editingTask = nil
            }
        }
        .environment(\.crenelActions, desktopControls)
        .preferredColorScheme(light ? .light : .dark)
        .environment(\.colorScheme, light ? .light : .dark)
        .tint(Hud.Ink.ink2)
        .task { await preferences.load(actions) }
        .task(id: indexKey) { index.refresh(meetings: appState.storedMeetings, load: actions.loadMeeting) }
        .onChange(of: navigation.section) { _, section in
            // Shortcut, mode or words may have changed in Settings.
            if section != .settings { Task { await preferences.load(actions) } }
        }
    }

    private var desktopControls: CrenelActions {
        var result = controls
        result.tasks.delete = actions.deleteTask
        result.tasks.openSourceMeeting = { [weak navigation] id in
            navigation?.selectedMeeting = id
            navigation?.section = .meetings
        }
        return result
    }

    @ViewBuilder private var page: some View {
        switch navigation.section {
        case .today:
            DesktopTodayPage(actions: actions, navigation: navigation)
        case .meetings:
            DesktopMeetingsPage(actions: actions, selection: $navigation.selectedMeeting, meetingSection: $navigation.meetingSection, moment: $navigation.moment,
                                index: index, questions: questions, openSettings: openSettings, openSource: navigation.open)
        case .tasks:
            DesktopTasksPage(actions: actions, openSettings: openSettings)
        case .dictation:
            DesktopDictationPage(actions: actions, preferences: preferences, openSettings: openSettings)
        case .settings:
            actions.settings($navigation.settingsCategory)
        }
    }

    private var indexKey: String {
        appState.storedMeetings.map { "\($0.id)|\($0.title)|\($0.processingStatus.rawValue)|\($0.summaryNeedsAttention == true)" }.joined(separator: ",")
    }

    private func openSettings(_ category: SettingsCategory) {
        navigation.settingsCategory = category
        navigation.section = .settings
    }
}

/// What was just deleted, with the way back; it leaves on its own.
private struct DeletionUndoBar: View {
    let deletion: PendingDeletion

    var body: some View {
        HStack(spacing: 10) {
            HudIcon(.trash, size: 14).foregroundStyle(Hud.Ink.ink2)
            Text(verbatim: deletion.text).hud(.label, Hud.Ink.ink1).fixedSize()
            Text(verbatim: deletion.name).hud(.meta).lineLimit(1).frame(maxWidth: 260).fixedSize(horizontal: true, vertical: false)
            HudButton("Undo", kind: .secondary, size: .small, action: deletion.undo)
        }
        .padding(.leading, 16).padding(.trailing, 7).frame(height: 44)
        .background(Hud.Layer.sheet, in: Capsule())
        .overlay { Capsule().strokeBorder(Hud.Layer.ring) }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Meeting index

/// What the list and the dashboard know about each processed meeting without opening it:
/// how many tasks it left you, who spoke, and the words to search.
@MainActor
final class DesktopMeetingIndex: ObservableObject {
    struct Entry: Equatable {
        var key: String
        var actionCount = 0
        var speakers: [String] = []
        var hasNotes = false
        var haystack = ""
        var overview = ""
    }

    @Published private(set) var entries: [UUID: Entry] = [:]
    private var task: Task<Void, Never>?

    func refresh(meetings: [StoredMeeting], load: @escaping (StoredMeeting) async throws -> MeetingDetailContent) {
        task?.cancel()
        let ids = Set(meetings.map(\.id))
        entries = entries.filter { ids.contains($0.key) }
        let pending = meetings.filter { $0.processingStatus == .completed && entries[$0.id]?.key != Self.key($0) }
        guard !pending.isEmpty else { return }
        task = Task { [weak self] in
            var batch: [UUID: Entry] = [:]
            batch.reserveCapacity(min(pending.count, 8))
            for meeting in pending {
                guard !Task.isCancelled else { return }
                let entry = await Self.entry(for: meeting, load: load)
                guard !Task.isCancelled else { return }
                batch[meeting.id] = entry
                if batch.count >= 8 {
                    let flush = batch
                    batch.removeAll(keepingCapacity: true)
                    self?.entries.merge(flush) { _, new in new }
                }
            }
            guard !Task.isCancelled, !batch.isEmpty else { return }
            self?.entries.merge(batch) { _, new in new }
        }
    }

    /// Forces a reload of one meeting (after a speaker was renamed or a summary rewritten).
    func invalidate(_ id: UUID) {
        entries[id]?.key = ""
    }

    func update(_ content: MeetingDetailContent) {
        entries[content.id] = Self.entry(Self.key(content.meeting), content.storedTranscription)
    }

    private static func key(_ meeting: StoredMeeting) -> String {
        "\(meeting.title)|\(meeting.processingStatus.rawValue)|\(meeting.summaryNeedsAttention == true)"
    }

    private static func entry(for meeting: StoredMeeting, load: (StoredMeeting) async throws -> MeetingDetailContent) async -> Entry {
        let stored = try? await load(meeting).storedTranscription
        return entry(key(meeting), stored)
    }

    private static func entry(_ key: String, _ stored: StoredTranscription?) -> Entry {
        guard let stored else { return Entry(key: key) }
        let owner = MeetingOwner.current()
        var seen = Set<String>()
        let speakers = stored.transcript.segments.compactMap { segment -> String? in
            guard let name = segment.speakerName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  !owner.speakerIDs.contains(segment.speakerID), !owner.isOwner(name: name),
                  !MeetingOwner.isGenericSpeakerName(name), seen.insert(name).inserted else { return nil }
            return name
        }
        let text = stored.transcript.segments.isEmpty ? stored.transcript.text : stored.transcript.segments.map(\.text).joined(separator: " ")
        return Entry(key: key, actionCount: stored.summary?.actionItems.count ?? 0, speakers: speakers,
                     hasNotes: stored.summary != nil, haystack: [stored.summary?.overview ?? "", text].joined(separator: " "), overview: stored.summary?.overview ?? "")
    }
}

// MARK: - Search and filter

enum DesktopMeetingSearch {
    static func filter(_ meetings: [StoredMeeting], query: String, transcripts: [UUID: String] = [:]) -> [StoredMeeting] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return meetings }
        return meetings.filter {
            $0.title.localizedStandardContains(query) || (transcripts[$0.id]?.localizedStandardContains(query) ?? false)
        }
    }
}

enum DesktopMeetingFilter: Hashable, CaseIterable {
    case all, needsAttention, withTasks

    /// Failed or without notes: the recordings that wait for the user.
    static func needsUser(_ meeting: StoredMeeting) -> Bool {
        meeting.processingStatus == .failed || meeting.summaryNeedsAttention == true
    }

    func matches(_ meeting: StoredMeeting, actionCount: Int) -> Bool {
        switch self {
        case .all: true
        case .needsAttention: Self.needsUser(meeting)
        case .withTasks: actionCount > 0
        }
    }
}
