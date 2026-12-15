import Foundation

enum MeetingMarkdownFormatter {
    static func markdown(
        meeting: StoredMeeting,
        transcription: StoredTranscription
    ) -> String {
        var sections = [
            "# \(escapedHeading(meeting.title))",
            metadata(meeting: meeting, transcription: transcription)
        ]

        if let summary = transcription.summary {
            sections.append(summaryMarkdown(summary))
        }
        sections.append(transcriptMarkdown(transcription.transcript, screenshots: meeting.screenshots ?? []))
        return sections.joined(separator: "\n\n") + "\n"
    }

    static func notes(_ summary: MeetingSummary) -> String {
        summaryMarkdown(summary) + "\n"
    }

    private static func metadata(
        meeting: StoredMeeting,
        transcription: StoredTranscription
    ) -> String {
        let language = transcription.transcript.languageCode?.uppercased() ?? "Auto"
        return [
            "- Date: \(meeting.startedAt.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: AppLanguage.locale)))",
            "- Duration: \(TranscriptTextFormatter.timestamp(meeting.duration))",
            "- Language: \(language)"
        ].joined(separator: "\n")
    }

    private static func summaryMarkdown(_ summary: MeetingSummary) -> String {
        let overview = summary.overview.trimmingCharacters(in: .whitespacesAndNewlines)
        let decisions = summary.decisions.isEmpty
            ? "- No explicit decisions found."
            : summary.decisions.map { "- \(singleLine($0))" }.joined(separator: "\n")
        let actions = summary.actionItems.isEmpty
            ? "- No explicit action items found."
            : summary.actionItems.map(actionMarkdown).joined(separator: "\n")

        return """
        ## Summary

        \(overview.isEmpty ? "The transcript doesn’t have enough content to summarize." : overview)

        ## Decisions

        \(decisions)

        ## Action items

        \(actions)
        """
    }

    private static func transcriptMarkdown(_ transcript: Transcript, screenshots: [MeetingScreenshot]) -> String {
        guard !transcript.segments.isEmpty else {
            var body = "## Transcript\n\n\(transcript.text.trimmingCharacters(in: .whitespacesAndNewlines))"
            if !screenshots.isEmpty {
                body += "\n\n" + screenshots.map(screenshotMarkdown).joined(separator: "\n\n")
            }
            return body
        }

        let placed = placement(of: screenshots, in: transcript.segments)
        let body = transcript.segments.enumerated().map { index, segment in
            let speaker = segment.speakerName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = speaker.flatMap { $0.isEmpty ? nil : $0 }
                ?? TranscriptTextFormatter.fallbackSpeakerName(segment.speakerID)
            let time = TranscriptTextFormatter.timestamp(segment.startTime)
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            var block = "### \(escapedHeading(displayName)) · \(time)\n\n\(text)"
            for screenshot in placed[index] ?? [] {
                block += "\n\n" + screenshotMarkdown(screenshot)
            }
            return block
        }
        .joined(separator: "\n\n")
        return "## Transcript\n\n\(body)"
    }

    /// Each screenshot goes under the segment being spoken when it was taken: the last one
    /// that started at or before it, or the first segment for one taken before anyone spoke.
    static func placement(of screenshots: [MeetingScreenshot], in segments: [TranscriptSegment]) -> [Int: [MeetingScreenshot]] {
        guard !segments.isEmpty else { return [:] }
        var placed: [Int: [MeetingScreenshot]] = [:]
        for screenshot in screenshots.sorted(by: { $0.offset < $1.offset }) {
            let index = segments.lastIndex { $0.startTime <= screenshot.offset } ?? 0
            placed[index, default: []].append(screenshot)
        }
        return placed
    }

    /// `![Screenshot · 12:34](screenshots/001-12-34.png)`, a path relative to `meeting.md`.
    static func screenshotMarkdown(_ screenshot: MeetingScreenshot) -> String {
        let time = TranscriptTextFormatter.timestamp(screenshot.offset)
        return screenshot.fileNames.enumerated().map { index, name in
            let label = screenshot.fileNames.count > 1 ? "Screenshot \(index + 1) · \(time)" : "Screenshot · \(time)"
            return "![\(label)](\(MeetingScreenshotStore.folderName)/\(name))"
        }
        .joined(separator: "\n")
    }

    private static func actionMarkdown(_ action: ActionItem) -> String {
        var details: [String] = []
        if let assignee = action.assignee?.trimmingCharacters(in: .whitespacesAndNewlines),
           !assignee.isEmpty {
            details.append("Owner: \(assignee)")
        }
        if action.assignee == nil, let speakerID = action.speakerID {
            details.append("Owner: \(TranscriptTextFormatter.fallbackSpeakerName(speakerID))")
        }
        if let time = action.sourceTime {
            details.append("Source: \(TranscriptTextFormatter.timestamp(time))")
        }
        if let dueDate = action.dueDate {
            details.append("Due: \(dueDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: AppLanguage.locale)))")
        }
        let suffix = details.isEmpty ? "" : " _(\(details.joined(separator: ", ")))_"
        return "- \(singleLine(action.title))\(suffix)"
    }

    private static func singleLine(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func escapedHeading(_ value: String) -> String {
        singleLine(value).replacingOccurrences(of: "#", with: "\\#")
    }
}
