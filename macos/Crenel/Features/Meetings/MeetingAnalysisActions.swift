import Foundation

struct MeetingAnalysisActions {
    var availableAudio: () async -> [StoredMeeting] = { [] }
    var calendarEvents: (Date) async -> [Meeting]? = { _ in nil }
    var saveRecording: ([UUID], String, Meeting?) async -> SettingsActionResult = { _, _, _ in
        .failed(message: "Couldn’t save this recording.")
    }
    var renameSpeaker: (UUID, String, String) async -> SettingsActionResult = { _, _, _ in .failed(message: "Couldn’t update the recording.") }
    var importAction: (UUID, ActionItem) async -> SettingsActionResult = { _, _ in .failed(message: "Couldn’t add the task.") }
}
