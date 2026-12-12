import Foundation

struct StoredMeeting: Identifiable, Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    enum ProcessingStatus: String, Codable, Equatable, Sendable {
        case recorded
        case processing
        case completed
        case failed
    }

    let schemaVersion: Int
    let id: UUID
    var title: String
    let startedAt: Date
    let endedAt: Date
    var sourceMeeting: Meeting?
    var intervals: [RecordingInterval]?
    let audioFileName: String
    let microphoneFileName: String?
    let systemAudioFileName: String?
    var processingStatus: ProcessingStatus
    var summaryNeedsAttention: Bool? = nil
    /// Screenshots taken from the notch while recording, oldest first; nil when none.
    var screenshots: [MeetingScreenshot]? = nil

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID,
        title: String,
        startedAt: Date,
        endedAt: Date,
        sourceMeeting: Meeting?,
        audioFileName: String,
        microphoneFileName: String? = nil,
        systemAudioFileName: String? = nil,
        processingStatus: ProcessingStatus = .recorded,
        screenshots: [MeetingScreenshot]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.sourceMeeting = sourceMeeting
        self.audioFileName = audioFileName
        self.microphoneFileName = microphoneFileName
        self.systemAudioFileName = systemAudioFileName
        self.processingStatus = processingStatus
        self.screenshots = screenshots
    }

    var duration: TimeInterval {
        max(0, endedAt.timeIntervalSince(startedAt))
    }
}

/// One press of the screenshot button during a recording: every display, saved as PNG in
/// the meeting's `screenshots` folder.
struct MeetingScreenshot: Codable, Equatable, Sendable {
    /// Seconds from the start of the recording, on the transcript's clock.
    var offset: TimeInterval
    var takenAt: Date
    /// File names inside `screenshots/`, one per display.
    var fileNames: [String]
}

enum RecordingEditError: LocalizedError {
    case invalidTitle, invalidSelection
    var errorDescription: String? {
        switch self {
        case .invalidTitle: "Use a title between 1 and 180 characters."
        case .invalidSelection: "Choose at least two different recordings."
        }
    }
}
