import SwiftUI

// MARK: - A question over every meeting

@MainActor
final class MeetingQuestionModel: ObservableObject {
    enum State: Equatable { case idle, asking(String), answered(MeetingAnswer), failed(String, String) }

    @Published var draft = ""
    @Published private(set) var state = State.idle
    private var task: Task<Void, Never>?

    var isAsking: Bool { if case .asking = state { true } else { false } }

    func send(_ ask: @escaping (String) async throws -> MeetingAnswer) {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAsking else { return }
        state = .asking(question)
        task = Task { [weak self] in
            do {
                let answer = try await ask(question)
                guard !Task.isCancelled else { return }
                self?.state = .answered(answer)
                self?.draft = ""
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .failed(question, (error as? LocalizedError)?.errorDescription ?? String(localized: "The question couldn’t be answered. Try again."))
            }
        }
    }

    /// Stops waiting, or clears the answer.
    func clear() {
        task?.cancel()
        task = nil
        state = .idle
    }
}

/// "Ask your meetings": the field, the answer and the meetings it came from.
struct DesktopMeetingQuestion: View {
    @ObservedObject var model: MeetingQuestionModel
    let ask: (String) async throws -> MeetingAnswer
    let open: (MeetingAnswer.Source) -> Void
    let openSettings: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ask your meetings").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("Searches every meeting. Matching passages go to your AI when you send the question.").hud(.meta)
            }
            HStack(spacing: 8) {
                TextField("", text: $model.draft, prompt: Text("Ask your meetings").foregroundStyle(Hud.Ink.ink3))
                    .textFieldStyle(.plain).hud(.body).focused($isFocused)
                    .onSubmit(send)
                    .accessibilityLabel("Ask your meetings")
                if model.isAsking {
                    HudBusy()
                    HudIconButton(.close, help: "Stop", action: model.clear)
                } else {
                    HudIconButton(.arrowRight, help: "Send", action: send)
                        .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.leading, 16).padding(.trailing, 5)
            .frame(height: 40)
            .background(isFocused ? Hud.Ink.hover : Hud.Ink.field, in: Capsule())
            result
        }
        .animation(reduceMotion ? nil : Hud.Motion.move, value: model.state)
    }

    private func send() { model.send(ask) }

    @ViewBuilder private var result: some View {
        switch model.state {
        case .idle: EmptyView()
        case .asking(let question):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: question).hud(.title)
                Text("Reading your meetings").hud(.meta)
            }
        case .failed(let question, let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: question).hud(.title)
                Text(verbatim: message).hud(.meta, Hud.Ink.signal)
                HStack(spacing: 8) {
                    HudButton("Try again", action: send)
                    HudButton("AI settings", action: openSettings)
                }
            }
        case .answered(let answer):
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: answer.question).hud(.title).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    HudIconButton(.close, help: "Clear answer", action: model.clear)
                }
                Text(verbatim: answer.text).hud(.read).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(answer.sources) { source in
                        Button { open(source) } label: {
                            HStack(spacing: 10) {
                                HudIcon(.transcript, size: 16).foregroundStyle(Hud.Ink.ink2)
                                Text(verbatim: source.title).hud(.body).lineLimit(1)
                                Text(verbatim: DesktopFormat.format(source.startedAt, "d MMM")).hud(.meta)
                                Spacer(minLength: 8)
                                if let time = source.time {
                                    Text(verbatim: DesktopFormat.runLength(time)).hud(.meta).monospacedDigit()
                                } else {
                                    Text("Notes").hud(.meta)
                                }
                                HudIcon(.chevronRight, size: 14).foregroundStyle(Hud.Ink.ink3)
                            }
                            .frame(height: 44)
                        }
                        .buttonStyle(DriveRowStyle())
                        .driveRule(source.id != answer.sources.last?.id)
                    }
                }
            }
        }
    }
}

// MARK: - Speaker names

/// Invited people to pick from; a name is only used after a click and Save.
struct SpeakerSuggestions: View {
    let names: [String]
    let choose: (String) -> Void

    var body: some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("From the calendar invite").hud(.meta)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(names, id: \.self) { name in
                            Button { choose(name) } label: { HudButtonLabel(name) }
                                .buttonStyle(HudButtonStyle(kind: .secondary, size: .small))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }
}

/// Who is who, above the transcript: "Speaker 1", a name to edit, and the invite's guess.
struct DesktopSpeakerNames: View {
    let transcript: Transcript
    let invited: [String]
    let isBusy: Bool
    var failure: String?
    let save: (String, String) -> Void

    var body: some View {
        let speakers = MeetingSpeakers.list(in: transcript, invited: invited)
        let guests = MeetingSpeakers.unusedGuests(speakers, invited: invited)
        VStack(alignment: .leading, spacing: 0) {
            Text(guests.isEmpty ? "Speakers" : "Speakers · names from the calendar invite are suggestions").hud(.meta).padding(.bottom, 4)
            ForEach(speakers) { speaker in
                DesktopSpeakerRow(speaker: speaker, guests: guests, isBusy: isBusy) { save(speaker.id, $0) }
                    .id("\(speaker.id)|\(speaker.name ?? "")")
                    .driveRule(speaker.id != speakers.last?.id)
            }
            if let failure {
                Text(verbatim: failure).hud(.meta, Hud.Ink.signal).padding(.top, 8)
            } else {
                Text("Editing a name updates every line.").hud(.meta).padding(.top, 8)
            }
        }
        .padding(.horizontal, Hud.Layout.rowPad)
        .padding(.bottom, 8)
    }
}

private struct DesktopSpeakerRow: View {
    let speaker: MeetingSpeakers.Speaker
    let guests: [String]
    let isBusy: Bool
    let save: (String) -> Void
    @State private var name: String
    @FocusState private var isFocused: Bool

    init(speaker: MeetingSpeakers.Speaker, guests: [String], isBusy: Bool, save: @escaping (String) -> Void) {
        self.speaker = speaker
        self.guests = guests
        self.isBusy = isBusy
        self.save = save
        _name = State(initialValue: speaker.name ?? "")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isChanged: Bool { !trimmed.isEmpty && trimmed != speaker.name }

    var body: some View {
        HStack(spacing: 10) {
            HudIcon(.people, size: 16).foregroundStyle(Hud.Ink.ink2)
            Text(verbatim: speaker.label).hud(.meta).frame(width: 84, alignment: .leading)
            TextField("", text: $name, prompt: Text(verbatim: speaker.suggestion ?? String(localized: "Name")).foregroundStyle(Hud.Ink.ink3))
                .textFieldStyle(.plain).hud(.body).focused($isFocused)
                .onSubmit { if isChanged { save(trimmed) } }
                .accessibilityLabel(Text(verbatim: speaker.label))
            if isChanged {
                HudButton("Save", kind: .primary, size: .small) { save(trimmed) }
            } else if name.isEmpty, let suggestion = speaker.suggestion {
                HudButton("Use this name", size: .small) { save(suggestion) }
            } else if speaker.name == nil, !guests.isEmpty {
                Menu {
                    ForEach(guests, id: \.self) { guest in Button(guest) { save(guest) } }
                } label: { HudButtonLabel("Invited", trailingGlyph: .chevronDown) }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(HudButtonStyle(kind: .secondary, size: .small)).fixedSize()
            } else {
                HudIconButton(.edit, help: "Edit name") { isFocused = true }
            }
        }
        .frame(height: 44)
        .disabled(isBusy)
    }
}

// MARK: - Live transcript

/// Every line heard so far, following the newest one.
struct DesktopLiveTranscript: View {
    let feed: LiveTranscriptFeed

    var body: some View {
        if feed.isOn {
            VStack(alignment: .leading, spacing: 10) {
                Text("Live transcript").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if feed.lines.isEmpty {
                    Text(verbatim: feed.note ?? String(localized: "Words appear here as people speak.")).hud(.meta)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(feed.lines) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(verbatim: DesktopFormat.runLength(line.offset)).hud(.meta).monospacedDigit().frame(width: 48, alignment: .leading)
                                    Text(verbatim: line.source.label).hud(.label).frame(width: 40, alignment: .leading)
                                    Text(verbatim: line.text).hud(.read, line.isFinal ? Hud.Ink.ink1 : Hud.Ink.ink3)
                                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .defaultScrollAnchor(.bottom)
                    .frame(maxHeight: 300)
                    Text("This is a draft. The full transcript is written after the recording.").hud(.meta)
                }
            }
        }
    }
}
