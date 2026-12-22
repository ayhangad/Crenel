import Foundation

/// A piece of a meeting small enough to quote, with where it was said.
struct MeetingPassage: Equatable, Sendable {
    let meetingID: UUID
    let title: String
    let startedAt: Date
    /// Seconds on the recording's clock; nil when the passage is the written notes.
    let time: TimeInterval?
    let text: String
}

/// Reads finished meetings for questions and outside agents. It never writes.
actor MeetingLibrary {
    private let repository: any MeetingRepository

    init(repository: any MeetingRepository) { self.repository = repository }

    /// Meetings with a transcript, newest first.
    func meetings() async throws -> [StoredMeeting] {
        try await repository.loadAll()
            .filter { $0.processingStatus == .completed }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func meeting(_ id: UUID) async throws -> StoredMeeting? {
        try await meetings().first { $0.id == id }
    }

    func transcription(of id: UUID) async throws -> StoredTranscription? {
        try await repository.loadTranscription(for: id)
    }

    func notes(of id: UUID) async throws -> String? {
        try await repository.loadMarkdown(for: id)
    }

    /// The passages that share the most words with `query`, best first, within `budget`
    /// characters. A question without any matching word gets the newest meetings' notes,
    /// so "what did we decide this week" still has something to read.
    func passages(matching query: String, budget: Int, limit: Int = 40, fallsBackToRecent: Bool = true) async throws -> [MeetingPassage] {
        let terms = MeetingWords.terms(in: query)
        var candidates: [(passage: MeetingPassage, counts: [Int], length: Int)] = []
        var recent: [MeetingPassage] = []
        for meeting in try await meetings() {
            try Task.checkCancellation()
            guard let stored = try? await repository.loadTranscription(for: meeting.id) else { continue }
            let pieces = Self.pieces(of: meeting, stored)
            if recent.count < 12, let first = pieces.first { recent.append(first) }
            guard !terms.isEmpty else { continue }
            let titleWords = MeetingWords.words(in: meeting.title)
            for piece in pieces {
                let words = MeetingWords.words(in: piece.text)
                let counts = terms.map { term in
                    words.reduce(0) { $0 + (term.matches($1) ? 1 : 0) } + (titleWords.contains(where: term.matches) ? 1 : 0)
                }
                if counts.contains(where: { $0 > 0 }) { candidates.append((piece, counts, words.count)) }
            }
        }
        guard !candidates.isEmpty else { return fallsBackToRecent ? Self.fit(recent, budget: budget, limit: limit) : [] }

        // BM25: a rare word says more than a common one, and long passages don't win by length.
        let total = Double(candidates.count)
        let average = max(1, candidates.reduce(0.0) { $0 + Double($1.length) } / total)
        let weights = terms.indices.map { index -> Double in
            let holding = Double(candidates.filter { $0.counts[index] > 0 }.count)
            return log(1 + (total - holding + 0.5) / (holding + 0.5))
        }
        var scored: [(passage: MeetingPassage, score: Double)] = candidates.map { candidate in
            let length: Double = 0.25 + 0.75 * Double(candidate.length) / average
            var score = 0.0
            for (index, held) in candidate.counts.enumerated() {
                let count = Double(held)
                score += weights[index] * count * 2.2 / (count + 1.2 * length)
            }
            return (candidate.passage, score)
        }
        scored.sort { $0.score == $1.score ? $0.passage.startedAt > $1.passage.startedAt : $0.score > $1.score }
        let ranked = scored.map(\.passage)
        return Self.fit(ranked, budget: budget, limit: limit)
    }

    private static func fit(_ passages: [MeetingPassage], budget: Int, limit: Int) -> [MeetingPassage] {
        var left = budget
        var result: [MeetingPassage] = []
        for passage in passages where result.count < limit {
            guard passage.text.count <= left else { continue }
            left -= passage.text.count
            result.append(passage)
        }
        return result
    }

    /// The notes first, then the transcript in turns of about `size` characters.
    static func pieces(of meeting: StoredMeeting, _ stored: StoredTranscription, size: Int = 700) -> [MeetingPassage] {
        func passage(_ text: String, at time: TimeInterval?) -> MeetingPassage {
            MeetingPassage(meetingID: meeting.id, title: meeting.title, startedAt: meeting.startedAt, time: time, text: text)
        }
        var result: [MeetingPassage] = []
        if let summary = stored.summary {
            let notes = [summary.overview] + summary.decisions
            let text = notes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
            if !text.isEmpty { result.append(passage(String(text.prefix(size * 3)), at: nil)) }
        }
        guard !stored.transcript.segments.isEmpty else {
            var rest = Substring(stored.transcript.text)
            while !rest.isEmpty {
                result.append(passage(String(rest.prefix(size)), at: nil))
                rest = rest.dropFirst(size)
            }
            return result
        }
        var lines: [String] = [], start: TimeInterval = 0, length = 0
        func flush() {
            guard !lines.isEmpty else { return }
            result.append(passage(lines.joined(separator: "\n"), at: start))
            lines = []
            length = 0
        }
        for segment in stored.transcript.segments {
            var rest = Substring(segment.text.trimmingCharacters(in: .whitespacesAndNewlines))
            let name = MeetingSpeakers.name(of: segment)
            while !rest.isEmpty {
                let part = rest.prefix(size)
                rest = rest.dropFirst(size)
                if length + part.count > size { flush() }
                if lines.isEmpty { start = segment.startTime }
                lines.append("\(name): \(part)")
                length += part.count
            }
        }
        flush()
        return result
    }
}

/// Words for matching. Turkish and English endings are ignored by comparing beginnings.
enum MeetingWords {
    struct Term: Equatable, Sendable {
        let stem: String
        func matches(_ word: String) -> Bool { word.hasPrefix(stem) }
    }

    /// Words that carry a question rather than its subject.
    private static let common: Set<String> = Set("""
    the and for are was were what when where who why how did does our you your with that this from have has had will would \
    can could should about into any all meeting meetings \
    ne neyi neden nasil nerede kim kimin hangi mi mu bir bu su ve ile icin de da ki en cok daha gibi olan olarak \
    zaman biz ben sen siz bizim bana bize var yok toplanti toplantida toplantilarda
    """.split(separator: " ").map(String.init))

    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "İ", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func words(in text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func terms(in question: String) -> [Term] {
        var seen = Set<String>()
        return words(in: question).compactMap { word in
            guard !common.contains(word), word.count > 1 else { return nil }
            // "deneyeceğiz" and "denedik" share "dene"; short words must match as written.
            let stem = word.count > 5 ? String(word.prefix(max(4, word.count * 3 / 5))) : word
            return seen.insert(stem).inserted ? Term(stem: stem) : nil
        }
    }
}

/// What to call the people in a transcript.
enum MeetingSpeakers {
    struct Speaker: Identifiable, Equatable {
        let id: String
        /// "Speaker 1", whatever the person was named.
        let label: String
        let name: String?
        /// A name from the calendar invite. It is only offered; the user confirms it.
        var suggestion: String?
    }

    static func label(for speakerID: String) -> String {
        if speakerID == LocalTranscriptSpeaker.microphone.id { return String(localized: "Microphone") }
        if speakerID == LocalTranscriptSpeaker.systemAudio.id { return String(localized: "Participants") }
        guard let number = speakerID.split(separator: "_").last.flatMap({ Int($0) }) else { return String(localized: "Speaker \(speakerID)") }
        // Services count voices from zero ("speaker_0"); voices told apart here start at one.
        return String(localized: "Speaker \(String(speakerID.hasPrefix("speaker_") ? number + 1 : number))")
    }

    static func name(of segment: TranscriptSegment) -> String {
        let name = segment.speakerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? label(for: segment.speakerID) : name
    }

    /// Whoever spoke, in order. When one unnamed voice and one unnamed guest are left, the
    /// guest is suggested for that voice; more than one can't be told apart, so none is.
    static func list(in transcript: Transcript, invited: [String], owner: MeetingOwner = .current()) -> [Speaker] {
        var speakers: [Speaker] = [], seen = Set<String>()
        for segment in transcript.segments where seen.insert(segment.speakerID).inserted {
            let name = transcript.segments.lazy.filter { $0.speakerID == segment.speakerID }.compactMap(\.speakerName)
                .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let isGeneric = name.map { MeetingOwner.isGenericSpeakerName($0) } ?? true
            speakers.append(Speaker(id: segment.speakerID, label: isGeneric ? name ?? label(for: segment.speakerID) : label(for: segment.speakerID),
                                    name: isGeneric ? nil : name))
        }
        let open = speakers.indices.filter { speakers[$0].name == nil && !owner.speakerIDs.contains(speakers[$0].id) }
        let guests = unusedGuests(speakers, invited: invited, owner: owner)
        // The user's own voice is known only on the microphone track; without it, a lone
        // unnamed voice could be the user.
        let knowsOwner = speakers.contains { owner.speakerIDs.contains($0.id) || owner.isOwner(name: $0.name) }
        if open.count == 1, guests.count == 1, knowsOwner { speakers[open[0]].suggestion = guests[0] }
        return speakers
    }

    /// Invited people no voice carries yet, without the user.
    static func unusedGuests(_ speakers: [Speaker], invited: [String], owner: MeetingOwner = .current()) -> [String] {
        let used = Set(speakers.compactMap { $0.name.map(MeetingWords.fold) })
        var seen = Set<String>()
        return invited.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
            let key = MeetingWords.fold($0)
            return !key.isEmpty && !used.contains(key) && !owner.isOwner(name: $0) && seen.insert(key).inserted
        }
    }
}
