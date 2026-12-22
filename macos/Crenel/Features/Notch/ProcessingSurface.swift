import SwiftUI

/// The total one processing run counts to. The ear and the panel read the same number.
enum ProcessingShare {
    static func steps(uploads: Bool) -> [ProcessingSurface.Station] {
        uploads ? [.saving, .uploading, .transcribing, .summarizing] : [.saving, .transcribing, .summarizing]
    }

    /// Finished steps count whole. A step that reports progress counts that much; one that
    /// doesn't counts half while it runs.
    static func fraction(_ station: ProcessingSurface.Station, stepProgress: Double?, uploads: Bool) -> Double {
        let steps = steps(uploads: uploads || station == .uploading)
        let index = steps.firstIndex(of: station) ?? 0
        let part = min(1, max(0, stepProgress ?? 0.5))
        return min(0.99, (Double(index) + part) / Double(steps.count))
    }

    static func percent(_ station: ProcessingSurface.Station, stepProgress: Double?, uploads: Bool) -> Int {
        Int((fraction(station, stepProgress: stepProgress, uploads: uploads) * 100).rounded(.down))
    }
}

/// A recording on its way to notes: how far along, and where each step stands.
struct ProcessingSurface: View {
    enum Station: Int, CaseIterable, Sendable {
        case saving, uploading, transcribing, summarizing

        var glyph: HudGlyph {
            switch self {
            case .saving: .people
            case .uploading: .share
            case .transcribing: .waveform
            case .summarizing: .transcript
            }
        }

        var title: String {
            switch self {
            case .saving: String(localized: "Recording")
            case .uploading: String(localized: "Upload")
            case .transcribing: String(localized: "Transcript")
            case .summarizing: String(localized: "Summary")
            }
        }

        var sentence: String {
            switch self {
            case .saving: String(localized: "Joining the audio tracks")
            case .uploading: String(localized: "Uploading the audio")
            case .transcribing: String(localized: "Turning speech into text")
            case .summarizing: String(localized: "Writing the summary")
            }
        }
    }

    let station: Station
    /// The meeting being processed.
    var title: String?
    /// How much was recorded, in seconds.
    var recorded: TimeInterval?
    /// 0…1 while uploading.
    var uploadProgress: Double?
    /// The transcriber is a service, so the audio is uploaded first.
    var uploads = false
    /// Jobs waiting behind this one; the queue control appears with it.
    var onQueue: (() -> Void)?
    /// nil hides Stop (saving cannot be stopped).
    var onStop: (() -> Void)?

    var body: some View {
        let steps = ProcessingShare.steps(uploads: uploads || station == .uploading)
        let fraction = ProcessingShare.fraction(station, stepProgress: uploadProgress, uploads: uploads)
        NotchPage {
            HStack(alignment: .center, spacing: 12) {
                NotchHeading(headline, station.sentence)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    HudSegmentDigits("\(Int((fraction * 100).rounded(.down)))", height: 30, color: Hud.Ink.signal)
                    Text(verbatim: "%").hud(.body)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int((fraction * 100).rounded(.down))) percent")
            }
            NotchTrack(fraction: fraction)
            VStack(spacing: 5) {
                ForEach(steps, id: \.self) { step in
                    NotchLine(step.glyph, step.title, size: .single) {
                        if step.rawValue < station.rawValue {
                            NotchWord(.good, String(localized: "Ready"))
                        } else if step == station {
                            NotchWord(.busy, String(localized: "Working"))
                        } else {
                            NotchWord(.wait, String(localized: "Queued"))
                        }
                    }
                }
            }
            if onQueue != nil || onStop != nil {
                NotchControls {
                    if let onQueue { HudButton("Queue", kind: .ghost, action: onQueue) }
                } buttons: {
                    if let onStop {
                        HudButton("Stop processing", key: "⌘.", action: onStop).hudShortcut(".")
                    }
                }
            }
        }
    }

    private var headline: String {
        if let title, !title.isEmpty { return title }
        return String(localized: "Recording")
    }
}

/// What is being processed and what waits.
struct ProcessingQueueSurface: View {
    struct Item: Identifiable, Equatable {
        let id: UUID
        let title: String
        let state: ProcessingJob.State
    }

    let items: [Item]
    var onRetry: (UUID) -> Void = { _ in }
    let onClose: () -> Void

    var body: some View {
        NotchPage {
            NotchHeading(String(localized: "Processing queue"), String(localized: "It continues when Crenel opens again."))
            VStack(spacing: 5) {
                ForEach(items) { item in
                    NotchLine(.people, item.title) {
                        switch item.state {
                        case .running: NotchWord(.busy, String(localized: "Working"))
                        case .queued: NotchWord(.wait, String(localized: "Queued"))
                        case .failed:
                            NotchWord(.err, String(localized: "Failed"))
                            HudButton("Try again", size: .small) { onRetry(item.id) }
                        }
                    }
                }
                if items.isEmpty { Text("Nothing is waiting.").hud(.meta).frame(maxWidth: .infinity, alignment: .leading) }
            }
            NotchControls { HudButton("Close", key: "esc", action: onClose).hudShortcut(.cancelAction) }
        }
    }
}

/// Before the recording runs: the capture is being set up.
struct PreparingSurface: View {
    var onCancel: () -> Void = {}

    var body: some View {
        NotchPage {
            HudActions {
                HudBusy()
                Text("Starting the recording")
            } buttons: {
                HudButton("Cancel", key: "⌘.", action: onCancel).hudShortcut(".")
            }
        }
    }
}

// MARK: - Result

/// What a finished meeting measured. `nil` values print as a dash.
struct MeetingResultStats: Equatable, Sendable {
    var speakers: Int?
    var actionItems: Int?
    /// False when the transcript is there but the notes could not be written.
    var hasNotes = true

    init(speakers: Int? = nil, actionItems: Int? = nil, hasNotes: Bool = true) {
        self.speakers = speakers
        self.actionItems = actionItems
        self.hasNotes = hasNotes
    }

    init(transcription: StoredTranscription) {
        speakers = Set(transcription.transcript.segments.map(\.speakerID)).count
        actionItems = transcription.summary?.actionItems.count
        hasNotes = transcription.summary != nil
    }
}

struct ReadySurface: View {
    var title: String?
    var recorded: TimeInterval?
    var stats: MeetingResultStats?
    /// The first lines of the transcript, shown when the summary failed.
    var transcript: [Quote] = []
    var onDone: () -> Void = {}
    /// nil when the meeting is no longer stored.
    var onOpen: (() -> Void)?
    /// Writes the summary again from the kept transcript.
    var onRetrySummary: (() -> Void)?
    /// "Claude Code" or "Codex"; nil when neither is installed.
    var agentName: String?
    var onContinueInAgent: (() -> Void)?

    struct Quote: Identifiable, Equatable {
        let id: Int
        var speaker: String
        var time: String
        var text: String
    }

    var body: some View {
        if stats?.hasNotes == false { transcriptOnly } else { ready }
    }

    private var ready: some View {
        NotchPage {
            HStack(alignment: .top) {
                NotchHeading(name, facts)
                Spacer(minLength: 0)
                HudIconButton(.close, help: "Done", action: onDone).hudShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                NotchWord(.good, String(localized: "Notes ready"))
                Spacer(minLength: 0)
                if let agentName, let onContinueInAgent {
                    HudButton("Ask", glyph: .agent, action: onContinueInAgent).help("Continue in \(agentName)")
                }
                if let onOpen {
                    HudButton("Open note", key: "↩", kind: .primary, action: onOpen).hudShortcut(.defaultAction)
                }
            }
        }
    }

    private var transcriptOnly: some View {
        NotchPage {
            NotchVerdict(status: .warn, title: String(localized: "Transcript ready"),
                         detail: String(localized: "The summary couldn’t be written. The whole transcript is kept."))
            if !transcript.isEmpty {
                NotchWell {
                    ForEach(transcript) { NotchQuote(speaker: $0.speaker, time: $0.time, text: $0.text) }
                }
            }
            NotchControls {
                HudButton("Close", key: "esc", action: onDone).hudShortcut(.cancelAction)
                if let onOpen { HudButton("Transcript", action: onOpen) }
                if let onRetrySummary {
                    HudButton("Retry summary", key: "↩", kind: .primary, action: onRetrySummary).hudShortcut(.defaultAction)
                }
            }
        }
    }

    private var name: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Meeting") }

    private var facts: String? {
        var parts: [String] = []
        if let recorded { parts.append(String(localized: "\(HudFormat.elapsed(recorded)) recorded")) }
        if let count = stats?.speakers { parts.append(count == 1 ? String(localized: "1 speaker") : String(localized: "\(count) speakers")) }
        if let count = stats?.actionItems { parts.append(count == 1 ? String(localized: "1 action item") : String(localized: "\(count) action items")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Failed, stopped or asking: the shape in its well, what happened, and the way out.
struct FlowOutcomeSurface: View {
    struct Action {
        let title: String
        var glyph: HudGlyph?
        let run: () -> Void
    }

    let status: HudStatus
    var tint: Color?
    let title: String
    var message: String?
    var secondary: Action?
    /// Carries ↩.
    var primary: Action?

    var body: some View {
        NotchPage(spacing: 20) {
            NotchVerdict(status: status, tint: tint, title: title, detail: message)
            NotchControls {
                if let secondary { HudButton(secondary.title, glyph: secondary.glyph, action: secondary.run) }
                if let primary {
                    HudButton(primary.title, glyph: primary.glyph, key: "↩", kind: .primary, action: primary.run)
                        .hudShortcut(.defaultAction)
                }
            }
        }
    }
}
