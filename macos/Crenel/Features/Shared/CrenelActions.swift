import SwiftUI

/// User actions for the Crenel features (calendar, tasks, dictation), injected once at the
/// root of the notch and desktop views. Keeps view initialisers from growing a closure per
/// feature; views stay free of AppKit/EventKit calls.
struct CrenelActions {
    var meetingChat: AgentWorkspaceModel?
    var openWorkspace: (Bool, MeetingSection) -> Void = { _, _ in }
    var collapsePanel: () -> Void = {}
    var openInCalendar: (Meeting) -> Void = { _ in }
    var openMeetingURL: (URL) -> Void = { _ in }
    var tasks = TaskActions()
    var dictation = DictationActions()
    /// "Restart to update" in the open panel's band.
    var restartToUpdate: () -> Void = {}
    /// Settings › About: look for an update now.
    var checkForUpdates: () -> Void = {}
    /// Recording: screenshot every display and tie it to the transcript.
    var togglePause: () -> Void = {}
    var takeScreenshot: () -> Void = {}
    /// Moves the running recording to another microphone and remembers it.
    var switchMicrophone: (MicrophoneDevice) -> Void = { _ in }
    /// Processes a meeting again; what is already done is kept.
    var retryMeeting: (StoredMeeting) -> Void = { _ in }
    /// Unsaved changes on a notch page: the panel stays open when the pointer leaves it.
    var holdNotchOpen: (Bool) -> Void = { _ in }
    /// Moves it to the Trash, with a moment to undo; whoever calls it has already asked.
    var deleteMeeting: (StoredMeeting) -> Void = { _ in }
    /// What the last meeting of an event's series left behind.
    var preparation: (Meeting) async -> MeetingPreparation? = { _ in nil }
    var permissions = PermissionActions()
    var speechModel = SpeechModelActions()
    /// Starts one of the optional on-device downloads.
    var downloadLocalModel: (LocalModel) -> Void = { _ in }
    var notesFolder = NotesFolderActions()
    /// Outside agents reading meetings; nil in previews.
    var agentAccess: AgentAccess?
    /// A finished meeting: open it in Claude Code or Codex with the first prompt sent.
    var continueInAgent: (StoredMeeting) -> Void = { _ in }

    /// The permission question open in the notch, and the ones pages ask themselves.
    struct PermissionActions {
        var openSettings: () -> Void = {}
        var skip: () -> Void = {}
        /// Asks for system audio before a call, without recording anything.
        var prepareRecording: () -> Void = {}
        /// Adds the other side of the call to the running recording.
        var addSystemAudio: () -> Void = {}
        var connectReminders: () -> Void = {}
        /// Settings: the dialog or the exact page for one permission.
        var request: (SetupCapability) -> Void = { _ in }
        var isGranted: (SetupCapability) -> Bool = { _ in false }
        /// macOS was never asked for it, so its own dialog can still appear.
        var isUnasked: (SetupCapability) -> Bool = { _ in true }
        /// Opens setup with only what was left for later, or stops offering it.
        var resumeSetup: () -> Void = {}
        var dismissSetup: () -> Void = {}
    }

    struct NotesFolderActions {
        /// The system's folder picker; nil when it was cancelled.
        var choose: () async -> String? = { nil }
        /// Why a folder can't be used.
        var problem: (String) -> String? = { _ in nil }
        /// Copies the notes written before the folder was chosen; returns how many.
        var copyExisting: () async -> Int = { 0 }
    }

    /// The Whisper model on this Mac.
    struct SpeechModelActions {
        var download: () -> Void = {}
        var pause: () -> Void = {}
        var remove: () -> Void = {}
    }

    struct DictationActions {
        var toggleHandsFree: () -> Void = {}
        var cancel: () -> Void = {}
        var copyLast: () -> Void = {}
        var requestInputMonitoring: () -> Void = {}
        var prepareSpeechAssets: () -> Void = {}
        /// Takes back the dictation the strip is showing.
        var undoLast: () -> Void = {}
        /// Listens without typing anywhere, and hands over the words or the problem.
        var startTrial: (@escaping (String?, String?) -> Void) -> Void = { _ in }
        var finishTrial: () -> Void = {}
        var endTrial: () -> Void = {}
    }

    struct TaskActions {
        var add: (TaskInputParseResult) -> Void = { _ in }
        var rename: (TaskItem, String) -> Void = { _, _ in }
        /// Saves an edited task (title, notes, dates) from the detail card.
        var save: (TaskItem) -> Void = { _ in }
        var setStatus: (TaskItem, TaskStatus) -> Void = { _, _ in }
        var reschedule: (TaskItem, Date?, Bool) -> Void = { _, _, _ in }
        var postponeToTomorrow: (TaskItem) -> Void = { _ in }
        var setPriority: (TaskItem, TaskPriority) -> Void = { _, _ in }
        var archive: (TaskItem) -> Void = { _ in }
        var restore: (TaskItem) -> Void = { _ in }
        var delete: (TaskItem) -> Void = { _ in }
        var clearHistory: () -> Void = {}
        var connectReminders: () -> Void = {}
        var openSourceMeeting: (UUID) -> Void = { _ in }
    }
}

private struct CrenelActionsKey: EnvironmentKey {
    static let defaultValue = CrenelActions()
}

extension EnvironmentValues {
    var crenelActions: CrenelActions {
        get { self[CrenelActionsKey.self] }
        set { self[CrenelActionsKey.self] = newValue }
    }
}
