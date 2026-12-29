import SwiftUI

/// What the recording ear's screenshot control shows.
struct NotchScreenshotEar: Equatable {
    var count: Int
    /// When the last one saved; the control says "Saved" for a moment after.
    var savedAt: Date?
    /// The last press didn't save (no Screen Recording access).
    var failed = false
}

/// A small screenshot glyph in the closed notch's right ear. The ears' "open the panel" tap
/// leaves its frame alone (`NotchPassThroughKey`), so a click here takes the screenshot.
struct NotchScreenshotButton: View {
    let ear: NotchScreenshotEar
    /// The notch's clock (it ticks every second); "Saved" shows for two ticks.
    var now: Date
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let savedDuration: TimeInterval = 2

    private var showsSaved: Bool {
        guard let savedAt = ear.savedAt else { return false }
        let age = max(now, Date()).timeIntervalSince(savedAt)
        return age >= -1 && age < Self.savedDuration
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                HudIcon(.screenshot, size: 14)
                    .foregroundStyle(showsSaved ? Hud.Ink.ok : (ear.failed ? Hud.Ink.signal : (hovering ? Hud.Ink.ink1 : Hud.Ink.ink3)))
                    .scaleEffect(showsSaved && !reduceMotion ? 1.12 : 1)
                if showsSaved {
                    Text("Saved").hud(.meta, Hud.Ink.ok).fixedSize()
                        .transition(.hudFade)
                } else if ear.count > 0 {
                    Text(verbatim: "\(ear.count)").hud(.meta, Hud.Ink.ink3).fixedSize()
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : Hud.Motion.move, value: showsSaved)
        .help(ear.failed ? "Allow Crenel in Screen Recording to take screenshots" : "Screenshot every screen into the transcript")
        .accessibilityLabel("Take screenshot")
        .anchorPreference(key: NotchPassThroughKey.self, value: .bounds) { [$0] }
    }
}

/// Frames inside the closed notch's ears that keep their own clicks.
struct NotchPassThroughKey: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }
}

/// The ears' tap area with holes where controls sit.
struct NotchEarTapShape: Shape {
    var height: CGFloat
    var holes: [CGRect]

    func path(in rect: CGRect) -> Path {
        var path = Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height))
        for hole in holes { path.addRect(hole.insetBy(dx: -3, dy: -3)) }
        return path
    }
}

/// What the strip's buttons do. The app wires these to the same actions the panel uses.
struct NotchStripActions {
    /// Join ↩ on "Starting now".
    var joinMeeting: (URL) -> Bool = { _ in false }
    /// Later esc on "Starting now".
    var dismissStartingMeeting: (Meeting) -> Void = { _ in }
    /// Record ↩ on "Record this call?".
    var startRecording: () -> Void = {}
    /// Not now esc on "Record this call?".
    var dismissPrompt: () -> Void = {}
    /// Keep esc on "The call seems to have ended" / "Call ended".
    var continueRecording: () -> Void = {}
    /// Stop ↩ on the same.
    var confirmMeetingEnded: () -> Void = {}
    /// Open ↩ on the result strip.
    var openStoredMeeting: (StoredMeeting) -> Void = { _ in }
    /// Later esc on the result strip.
    var dismissResult: () -> Void = {}
    /// Retry ↩ (or the failure's own fix) on the failure strip.
    var recoverFromFailure: (AppFailure) -> Void = { _ in }
    /// Settings on a dictation strip that needs a permission.
    var openSettings: () -> Void = {}
    /// Download on a dictation strip that needs the speech model.
    var downloadSpeechModel: () -> Void = {}
    /// Requests the permission a dictation failure names.
    var allowDictationAccess: (DictationFailure) -> Void = { _ in }
    /// Undo ⌘Z on "Inserted", while the result can still be taken back.
    var undoDictation: () -> Void = {}
    /// Restart ↩ on "Crenel 1.2 is ready".
    var restartToUpdate: () -> Void = {}
    /// Later esc on the same.
    var dismissUpdateReady: () -> Void = {}
    /// OK esc on "Update installs after this call".
    var acknowledgeUpdateDuringRecording: () -> Void = {}
    /// What's new ↩ on "You're on Crenel 1.2".
    var showReleaseNotes: (AppUpdateVersion) -> Void = { _ in }
    /// The screenshot glyph in the recording ear.
    var takeScreenshot: () -> Void = {}
    /// Cancel esc while dictating.
    var cancelDictation: () -> Void = {}
    /// Write ↩ while dictating: stop listening and type.
    var finishDictation: () -> Void = {}
    /// Try again ↩ on "No speech detected".
    var retryDictation: () -> Void = {}

    /// Join and record ⌘R on "Starting now".
    var recordStartingMeeting: (Meeting) -> Void = { _ in }

    /// Nothing is recorded when the call couldn't be opened.
    func joinStartingMeeting(_ meeting: Meeting, records: Bool = false) {
        guard let url = meeting.meetingURL, joinMeeting(url) else { return }
        dismissStartingMeeting(meeting)
        if records { recordStartingMeeting(meeting) }
    }
}

/// The closed notch for one state: two equal ears beside the camera — what on the left,
/// the one number on the right — and, for strip states, one 38 pt line under them.
struct NotchClosedView: View {
    let state: NotchClosedState
    var now = Date()
    /// 0…1, for the ladder: the recording level or the dictation level.
    var level: Double = 0
    /// The app dictation is typing into, when it is known.
    var targetAppName: String?
    var actions = NotchStripActions()
    /// False inside the open panel, where only the strip's line is shown under the band.
    var showsEars = true
    /// The screenshot control in the recording ear; nil hides it.
    var screenshot: NotchScreenshotEar?
    var isPaused = false
    var inputWarning = false

    @Environment(\.crenelNotchMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !showsEars {
                if state.isStrip { NotchStripLine(scanning: isWorking) { strip } }
            } else if state == .idle || state == .tucked {
                // Nothing to say: exactly the hardware notch.
                Color.clear.frame(width: metrics.hardware.width, height: metrics.hardware.height)
            } else if state.isStrip {
                VStack(spacing: 0) {
                    ears(totalWidth: Hud.Notch.stripWidth)
                    if let liveText {
                        NotchLiveDictation(text: liveText) { dictationButtons }
                    } else {
                        NotchStripLine(scanning: isWorking) { strip }
                    }
                }
                .frame(width: Hud.Notch.stripWidth)
                .animation(reduceMotion ? nil : Hud.Motion.move, value: liveText != nil)
            } else {
                ears(totalWidth: metrics.hasPhysicalNotch ? Hud.Notch.earsWidth : Hud.Notch.flatEarsWidth)
            }
        }
        .crenelNotchClosedTraits(state.traits(now: now))
        .environment(\.hudRelief, true)
        .notchSurface(showsEars && state.isStrip || state.surface.tone.signals ? state.surface : nil)
    }

    private func ears(totalWidth: CGFloat?) -> some View {
        let hasScreenshotButton: Bool = {
            if case .recording(_, nil) = state, screenshot != nil, !isPaused { return true }
            return false
        }()
        return NotchFlankLayout(gap: metrics.earGap, totalWidth: totalWidth) {
            HStack(spacing: Hud.Notch.earGap) { leading }
                .padding(.leading, Hud.Notch.earPadding)
                .padding(.trailing, Hud.Notch.earInnerPadding)
            HStack(spacing: Hud.Notch.earGap) { trailing }
                .padding(.trailing, Hud.Notch.earPadding)
                .padding(.leading, Hud.Notch.earInnerPadding)
        }
        .frame(height: metrics.hardware.height > 0 ? metrics.hardware.height : Hud.Notch.compactHeight)
        .accessibilityElement(children: hasScreenshotButton ? .contain : .ignore)
        .accessibilityLabel(accessibilityText)
    }

    // MARK: Left ear — what it is

    @ViewBuilder
    private var leading: some View {
        switch state {
        case .idle, .tucked:
            EmptyView()
        case .standby(.nextEvent(let meeting)):
            icon(meeting.notchGlyph).help(meeting.title)
            title(meeting.title)
        case .standby, .updatePending:
            HudMark(width: 21).accessibilityHidden(true)
        case .tasks:
            icon(.queue)
            word(String(localized: "Tasks"))
        case .updating(let progress):
            icon(.download)
            word(progress == nil ? String(localized: "Preparing") : String(localized: "Update"))
        case .updateReady:
            icon(.download)
            word(String(localized: "Crenel"))
        case .restarting:
            HudMark(width: 21).accessibilityHidden(true)
            word(String(localized: "Restarting"))
        case .updated:
            HudMark(width: 21).accessibilityHidden(true)
        case .meeting(let agenda):
            icon(NotchMeetingEar(agenda, now: now).kind == .live ? .clock : agenda.item.notchGlyph)
                .help(agenda.item.title)
            title(agenda.item.title)
        case .meetingStarting(let meeting):
            icon(meeting.notchGlyph)
            title(meeting.title)
        case .callDetected(let clientID, _):
            icon(.video)
            word(NotchClosedText.clientName(clientID))
        case .recording(let recording, let prompt):
            switch prompt {
            case .ended, .autoStop:
                icon(.video)
                word(prompt == .ended ? String(localized: "Call") : String(localized: "Call ended"))
            case .updateWaiting:
                icon(.download)
                word(String(localized: "Update"))
            case nil:
                if isPaused {
                    icon(.pause)
                    word(String(localized: "Paused"))
                } else if inputWarning {
                    HudStatusShape(.err, size: HudStatusShape.ear)
                    word(String(localized: "Recording"))
                } else {
                    HudLamp(.red, loop: .pulse)
                    clock(since: recording.startedAt)
                }
            }
        case .processing:
            HudBusy()
            word(String(localized: "Processing"))
        case .focus(let task):
            icon(.queue)
            title(task.title)
        case .dictationListening, .dictationWorking, .dictationInserted, .dictationFailed:
            if case .dictationInserted(let summary) = state, summary.delivery == .taskCreated {
                icon(.queue)
                word(String(localized: "Task added"))
            } else {
                icon(.mic)
                word(String(localized: "Dictation"))
            }
        case .ready:
            icon(.transcript)
            word(String(localized: "Finished"))
        case .readyQuiet:
            HudLamp(.teal)
            word(String(localized: "Note ready"))
        case .agentReading:
            icon(.transcript)
            word(String(localized: "Reading"))
        case .waiting(_, let since):
            if let since {
                HudLamp(.red, loop: .pulse)
                clock(since: since)
            } else {
                HudMark(width: 21).accessibilityHidden(true)
                word(verbatim: "Crenel")
            }
        case .setupReady:
            HudMark(width: 21).accessibilityHidden(true)
        case .notice(let notice):
            if let glyph = notice.glyph { icon(glyph) } else { HudMark(width: 21).accessibilityHidden(true) }
            title(notice.title)
        case .failed(let failure, let meetingTitle, _):
            icon(.transcript)
            title(meetingTitle ?? failure.title)
        }
    }

    // MARK: Right ear — the one number

    @ViewBuilder
    private var trailing: some View {
        switch state {
        case .idle, .tucked:
            EmptyView()
        case .standby(.nextEvent(let meeting)):
            timeLeft(until: meeting.startDate)
        case .updating(let progress):
            if let progress {
                number("\(Int((progress * 100).rounded(.down)))", "%")
            } else {
                HudBusy()
            }
        case .updateReady(let version):
            word(verbatim: version.shortVersion)
        case .updated(let version):
            word(String(localized: "Version \(version.shortVersion)"))
        case .updatePending:
            HudLamp(.teal)
            word(String(localized: "Update"))
        case .restarting:
            HudBusy()
        case .standby(.dictationKey(let key)):
            icon(.mic)
            word(verbatim: key)
        case .meeting(let agenda):
            let ear = NotchMeetingEar(agenda, now: now)
            switch ear.kind {
            case .later, .otherDay:
                timeLeft(until: agenda.item.startDate)
            case .hour, .urgent:
                number(String(format: "%02d", ear.minutes), String(localized: "min"))
            case .live:
                number(String(format: "%02d", ear.minutes), String(localized: "min left"))
            }
        case .meetingStarting(let meeting):
            number(String(format: "%02d", max(0, Int((meeting.startDate.timeIntervalSince(now) / 60).rounded(.up)))),
                   String(localized: "min"))
        case .callDetected(_, let meetingTitle):
            if let meetingTitle { title(meetingTitle) } else { word(String(localized: "On a call")) }
        case .recording(let recording, let prompt):
            switch prompt {
            case .autoStop(let deadline):
                number(String(format: "%02d", max(0, Int(deadline.timeIntervalSince(now).rounded(.up)))), String(localized: "s"))
                    .accessibilityLabel("Recording stops soon")
            case .ended, .updateWaiting:
                clock(since: recording.startedAt)
            case nil:
                if isPaused {
                    clock(since: recording.startedAt)
                } else if inputWarning {
                    icon(.mic)
                    word(String(localized: "Check audio"))
                } else {
                    if recording.microphoneState == .closed {
                        HudIcon(.micOff, size: 14).foregroundStyle(Hud.Ink.ink3)
                    }
                    NotchEarMeter(level: level)
                }
                if let screenshot {
                    NotchScreenshotButton(ear: screenshot, now: now, action: actions.takeScreenshot)
                        .disabled(isPaused)
                }
            }
        case .processing(let stage, let uploads):
            number("\(stage.percent(uploads: uploads))", "%")
        case .focus(let task):
            let value = NotchClosedText.focusValue(now.timeIntervalSince(task.startedAt ?? now))
            number(value.digits, value.unit)
        case .tasks(let count):
            number(String(format: "%02d", count), String(localized: "open"))
        case .dictationListening:
            NotchEarMeter(level: level, width: 86)
        case .dictationWorking:
            HudBusy()
        case .dictationInserted(let summary):
            word(summary.destinationWord(fallback: targetAppName) ?? summary.earWord)
        case .dictationFailed(let failure):
            if let accessWord = NotchClosedText.dictationFailure(failure).accessWord { word(accessWord) }
        case .ready(let meeting, _):
            if let meeting { digits(HudFormat.elapsed(meeting.endedAt.timeIntervalSince(meeting.startedAt))) }
        case .readyQuiet(let meeting):
            digits(HudFormat.elapsed(meeting.endedAt.timeIntervalSince(meeting.startedAt)))
        case .agentReading:
            HudLamp(.white, loop: .breathe)
            word(verbatim: "MCP")
        case .waiting(let wait, _):
            icon(.wait)
            word(wait.inSettings ? String(localized: "Waiting for Settings") : String(localized: "Waiting for permission"))
        case .setupReady:
            HudLamp(.teal).notchSignalTarget()
            word(String(localized: "Ready"))
        case .notice(let notice):
            if let detail = notice.detail { word(detail) }
        case .failed:
            word(String(localized: "Failed"))
        }
    }

    private func icon(_ glyph: HudGlyph) -> some View {
        HudIcon(glyph, size: 16, solid: glyph.hasSolid).foregroundStyle(isQuiet ? Hud.Ink.earDim : Hud.Ink.ink2)
    }

    private func digits(_ text: String) -> some View {
        HudSegmentDigits(text, height: 13, color: isQuiet ? Hud.Ink.ear : Hud.Ink.signal, glows: !isQuiet)
    }

    private func clock(since start: Date) -> some View {
        digits(HudFormat.stamp(now.timeIntervalSince(start)))
    }

    /// Every meeting ahead says how long is left, never its clock time: "42 min", "3 h 05 min", "2 d 4 h".
    private func timeLeft(until start: Date) -> some View {
        HStack(spacing: 6) {
            ForEach(NotchClosedText.timeLeft(until: start, now: now), id: \.unit) { number($0.value, $0.unit) }
        }
    }

    private func number(_ value: String, _ unit: String) -> some View {
        HStack(spacing: 6) {
            digits(value)
            Text(verbatim: unit).font(.system(size: 11)).foregroundStyle(isQuiet ? Hud.Ink.earDim : Hud.Ink.ink2).fixedSize()
        }
    }

    // MARK: Strip — one sentence, one meta, at most two buttons

    @ViewBuilder
    private var strip: some View {
        switch state {
        case .meetingStarting(let meeting):
            HudStatusShape(.warn)
            sentence(String(localized: "Starting now"))
            key("Later", "esc") { actions.dismissStartingMeeting(meeting) }
            key("Join and record", "⌘R", printsKey: false) { actions.joinStartingMeeting(meeting, records: true) }
            key("Join", "↩", primary: true) { actions.joinStartingMeeting(meeting) }

        case .callDetected:
            HudStatusShape(.warn)
            sentence(String(localized: "Record this call?"))
            key("Not now", "esc", run: actions.dismissPrompt)
            key("Record", "⌘R", primary: true, run: actions.startRecording)

        case .recording(_, .updateWaiting):
            HudStatusShape(.wait)
            sentence(String(localized: "Update installs after this call"))
            key("OK", "esc", run: actions.acknowledgeUpdateDuringRecording)

        case .updateReady(let version):
            HudLamp(.teal)
            sentence(String(localized: "Crenel \(version.shortVersion) is ready"))
            key("Later", "esc", run: actions.dismissUpdateReady)
            key("Restart", "↩", primary: true, run: actions.restartToUpdate)

        case .updated(let version):
            HudLamp(.teal).notchSignalTarget()
            sentence(String(localized: "Crenel is up to date"),
                     meta: version.changeCount.map { $0 == 1 ? String(localized: "1 change") : String(localized: "\($0) changes") })
            if version.releaseNotesURL != nil {
                key("What’s new", "↩") { actions.showReleaseNotes(version) }
            }

        case .recording(_, .ended):
            HudStatusShape(.warn)
            sentence(String(localized: "Stop recording?"))
            recordingEndButtons

        case .recording(_, .autoStop):
            HudStatusShape(.warn)
            sentence(String(localized: "Recording will stop"))
            recordingEndButtons

        case .dictationListening(let text):
            HudLamp(.white)
            NotchStreamText(text: text, showsCaret: true)
            dictationButtons

        case .dictationWorking(_, let text):
            HudBusy()
            NotchStreamText(text: text.isEmpty ? String(localized: "Writing at the cursor") : text, showsCaret: false, dimmed: true)
            key("Cancel", "esc", run: actions.cancelDictation)

        case .dictationInserted(let summary):
            HudLamp(.teal).notchSignalTarget()
            sentence(summary.text)
            if summary.canUndo { key("Undo", "⌘Z", run: actions.undoDictation) }

        case .dictationFailed(let failure):
            let words = NotchClosedText.dictationFailure(failure)
            HudStatusShape(words.accessWord != nil || failure == .secureTextField ? .off : .warn)
            sentence(words.sentence)
            switch words.fix {
            case .settings:
                key("Close", "esc", run: actions.cancelDictation)
                key("Settings", "↩", primary: true, run: actions.openSettings)
            case .allowAccess:
                key("Close", "esc", run: actions.cancelDictation)
                key("Allow", "↩", primary: true) { actions.allowDictationAccess(failure) }
            case .downloadModel:
                key("Download", "↩", primary: true, run: actions.downloadSpeechModel)
            case .none:
                key("Close", "esc", run: actions.cancelDictation)
                if failure == .noSpeechDetected || failure == .tooShort {
                    key("Try again", "↩", primary: true, run: actions.retryDictation)
                }
            }

        case .ready(let meeting, _):
            HudLamp(.teal).notchSignalTarget()
            // Without a summary there is no note yet, only the words.
            let word = meeting?.summaryNeedsAttention == true ? String(localized: "Transcript ready") : String(localized: "Note ready")
            news(word, of: meeting?.title)
            key("Later", "esc", run: actions.dismissResult)
            if let meeting {
                key("Open note", "↩", primary: true) { actions.openStoredMeeting(meeting) }
            }

        case .failed(let failure, let meetingTitle, let audioSaved):
            HudStatusShape(.err).notchSignalTarget()
            // The ear already carries the failure's title when there is no meeting.
            sentence(meetingTitle == nil ? failure.message : failure.title,
                     meta: audioSaved ? String(localized: "audio is saved") : nil)
            key("Close", "esc", run: actions.dismissResult)
            key(failure.recoveryAction == .openSystemSettings ? "Settings" : failure.isRetryable ? "Try again" : failure.recoveryButtonTitle,
                "↩", primary: true) { actions.recoverFromFailure(failure) }

        case .notice(let notice):
            if let status = notice.status { HudStatusShape(status) } else { HudLamp(.teal).notchSignalTarget() }
            sentence(notice.sentence)
            ForEach(Array(notice.answers.enumerated()), id: \.offset) { _, answer in
                key(answer.title, answer.key, primary: answer.isPrimary, run: answer.run)
            }

        case .idle, .tucked, .standby, .meeting, .recording(_, nil), .processing, .focus, .tasks, .updating, .updatePending,
             .restarting, .readyQuiet, .agentReading, .waiting, .setupReady:
            EmptyView()
        }
    }

    @ViewBuilder
    private var recordingEndButtons: some View {
        key("Keep recording", "esc", run: actions.continueRecording)
        key("Stop", "⌘.", primary: true, run: actions.confirmMeetingEnded)
    }

    @ViewBuilder
    private var dictationButtons: some View {
        key("Cancel", "esc", run: actions.cancelDictation)
        key("Write", "↩", primary: true, run: actions.finishDictation)
    }

    /// One key of the strip, with the shortcut it prints. Three keys in a row leave no room
    /// for every shortcut; the one that isn't printed is in the tooltip.
    @ViewBuilder
    private func key(_ title: String, _ shortcut: String?, primary: Bool = false, printsKey: Bool = true,
                     run: @escaping () -> Void) -> some View {
        let button = NotchStripKey(title, key: printsKey ? shortcut : nil, kind: primary ? .primary : .secondary, size: .small, action: run)
            .help(printsKey ? "" : "\(title) (\(shortcut ?? ""))")
        switch shortcut {
        case "esc": button.keyboardShortcut(.cancelAction)
        case "↩": button.keyboardShortcut(.defaultAction)
        case let shortcut? where shortcut.hasPrefix("⌘"):
            button.keyboardShortcut(KeyEquivalent(Character(shortcut.dropFirst().lowercased())), modifiers: .command)
        default: button
        }
    }

    // MARK: Pieces

    /// Listening with more words than one line holds: the strip grows into the live size.
    private var liveText: String? {
        guard case .dictationListening(let text) = state,
              NotchLiveText.needsLiveSize(text) else { return nil }
        return text
    }

    private var isWorking: Bool {
        if case .dictationWorking = state { return true }
        return false
    }

    /// Only a strip asks for something and gets colour and bright ink.
    private var isQuiet: Bool { !state.isStrip }

    /// A title in the left ear. A long one has no dots: it runs on to the camera and fades
    /// as if it went under it.
    private func title(_ text: String) -> some View {
        let line = Text(verbatim: text)
            .font(.system(size: 12)).foregroundStyle(isQuiet ? Hud.Ink.ear : Hud.Ink.ink1)
            .lineLimit(1).fixedSize()
        return ViewThatFits(in: .horizontal) {
            line.padding(.trailing, Hud.Notch.earInnerPadding)
            Color.clear.frame(height: 16)
                .overlay(alignment: .leading) { line }
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.62), location: 0.35),
                                               .init(color: .black.opacity(0.18), location: 0.7), .init(color: .clear, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: 44)
                    }
                }
        }
        .padding(.trailing, -Hud.Notch.earInnerPadding)
        .layoutPriority(-1)
    }

    /// A short fixed word in an ear.
    private func word(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12)).foregroundStyle(isQuiet ? Hud.Ink.earDim : Hud.Ink.ink2).lineLimit(1).fixedSize()
    }

    private func word(verbatim text: String) -> some View { word(text) }

    /// The strip's sentence; it gives way before the buttons do.
    private func sentence(_ text: String, meta: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: text).font(.system(size: 13, weight: .medium)).foregroundStyle(Hud.Ink.ink1).lineLimit(1)
            if let meta, !meta.isEmpty {
                Text(verbatim: meta).hud(.meta).lineLimit(1).layoutPriority(-1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// News about something named: a long name gives way, the news never does.
    private func news(_ word: String, of name: String?) -> some View {
        HStack(spacing: 0) {
            if let name {
                Text(verbatim: name).lineLimit(1).truncationMode(.tail).help(name)
                Text(verbatim: " · ").foregroundStyle(Hud.Ink.ink3).fixedSize()
            }
            Text(verbatim: word).fixedSize().layoutPriority(1)
        }
        .font(.system(size: 13, weight: .medium)).foregroundStyle(Hud.Ink.ink1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Station cells: passed ones dim, the live one blinks, the rest ghosts.
    static func cells(count: Int, current: Int) -> [HudCells.Cell] {
        (0..<count).map { $0 < current ? .done : ($0 == current ? .current : .off) }
    }

    private var accessibilityText: String {
        switch state {
        case .idle, .tucked: ""
        case .standby(.nextEvent(let meeting)):
            "Next: \(meeting.title), \(NotchClosedText.dayWord(meeting.startDate)) \(HudFormat.clock(meeting.startDate)), in "
                + NotchClosedText.timeLeft(until: meeting.startDate, now: now).map { "\($0.value) \($0.unit)" }.joined(separator: " ")
        case .standby(.dictationKey(let key)): "Hold \(key) to dictate"
        case .updating(let progress):
            progress.map { "Downloading update, \(Int($0 * 100)) percent" } ?? "Preparing update"
        case .updateReady(let version): "Crenel \(version.shortVersion) is ready to install"
        case .updatePending(let version): "Crenel \(version.shortVersion) installs on restart"
        case .restarting: "Restarting to update"
        case .updated(let version): "Updated to Crenel \(version.shortVersion)"
        case .meeting(let agenda): NotchAgendaFormatter.accessibilityText(for: agenda)
        case .meetingStarting(let meeting): "\(meeting.title), starting now"
        case .callDetected(let clientID, _): "\(NotchClosedText.clientName(clientID)), on a call"
        case .recording(let recording, _):
            isPaused ? "Recording paused" : NotchAccessibilityContract.recordingDurationLabel(HudFormat.elapsed(now.timeIntervalSince(recording.startedAt)))
                + ". " + NotchAccessibilityContract.microphoneGateLabel(recording.microphoneState)
        case .processing(let stage, _): "Processing: \(stage.shortTitle)"
        case .focus(let task): "Working on \(task.title)"
        case .tasks(let count): "\(count) open tasks"
        case .dictationListening: "Dictation listening"
        case .dictationWorking: "Dictation writing"
        case .dictationInserted(let summary): summary.message
        case .dictationFailed(let failure): failure.message
        case .ready(let meeting, let actionItems):
            meeting?.summaryNeedsAttention == true ? "\(meeting?.title ?? "Meeting"), transcript ready"
                : "\(meeting?.title ?? "Meeting"), \(NotchClosedText.readySentence(actionItems: actionItems).lowercased())"
        case .readyQuiet(let meeting): "\(meeting.title), note ready"
        case .agentReading: "An agent is reading your meetings"
        case .waiting(let wait, _): wait.inSettings ? "Waiting for System Settings" : "Waiting for permission"
        case .setupReady: "Crenel is ready"
        case .notice(let notice): notice.sentence
        case .failed(let failure, let title, _): "\(title ?? failure.title), failed"
        }
    }
}

// MARK: - Strip line

/// A key on the strip: a `HudButton` that keeps its full width — the sentence beside it
/// gives way, never the button.
struct NotchStripKey: View {
    private let button: HudButton

    init(_ title: LocalizedStringKey, glyph: HudGlyph? = nil, lamp: Hud.LampColor? = nil, key: String? = nil,
         kind: HudButtonStyle.Kind = .secondary, size: HudButtonStyle.Size = .small, action: @escaping () -> Void) {
        button = HudButton(title, glyph: glyph, lamp: lamp, key: key, kind: kind, size: size, action: action)
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, glyph: HudGlyph? = nil, lamp: Hud.LampColor? = nil, key: String? = nil,
                            kind: HudButtonStyle.Kind = .secondary, size: HudButtonStyle.Size = .small,
                            action: @escaping () -> Void) {
        button = HudButton(title, glyph: glyph, lamp: lamp, key: key, kind: kind, size: size, action: action)
    }

    var body: some View {
        button.fixedSize().layoutPriority(2)
    }
}

/// The one line under the ears: a status shape, a sentence, and the buttons at the
/// trailing edge. It sits straight on the notch, without a field behind it.
struct NotchStripLine<Content: View>: View {
    /// A scanner sweeps the line while its text is being worked on.
    var scanning = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 6) { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
            .frame(height: Hud.Notch.stripHeight)
            .hudScanner(scanning, radius: Hud.Notch.stripRadius)
    }
}

/// Dictation with more words than one line holds: up to three lines, newest at the bottom,
/// the oldest words leaving at the top.
struct NotchLiveDictation<Buttons: View>: View {
    let text: String
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                HudLamp(.white).padding(.top, 6)
                Text("\(NotchLiveText.tail(text)) \(Text(verbatim: "▏").foregroundStyle(Hud.Ink.ink2))")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Hud.Ink.ink1)
                    .lineLimit(NotchLiveText.maxLines)
                    .truncationMode(.head)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .bottomLeading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) { Spacer(minLength: 0); buttons }
        }
        .padding(.horizontal, 14).padding(.top, 5).padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
    }
}

enum NotchLiveText {
    static let maxLines = 3
    /// About what one strip line holds beside the destination app.
    static let oneLineCharacters = 46

    static func needsLiveSize(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count > oneLineCharacters
    }

    /// The last words that fit in three lines: whole words, so the head never starts mid-word.
    static func tail(_ text: String, limit: Int = oneLineCharacters * maxLines) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let suffix = trimmed.suffix(limit)
        guard let space = suffix.firstIndex(of: " ") else { return "…" + suffix }
        return "…" + suffix[suffix.index(after: space)...]
    }
}

/// Dictated words as they arrive (`.stream`): pinned to the right, the oldest fading out
/// on the left, a lit caret after the newest.
struct NotchStreamText: View {
    let text: String
    var showsCaret = false
    /// The text dims while it is being cleaned up.
    var dimmed = false

    var body: some View {
        // The row keeps its width; the words overflow to the left and are clipped there.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                // Short text starts at the left; once it is longer than the line the
                // newest words stay in view and the oldest fade out.
                ViewThatFits(in: .horizontal) {
                    words.frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear
                        .overlay(alignment: .trailing) { words }
                        .clipped()
                        .mask(
                            LinearGradient(
                                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }

    private var words: some View {
        HStack(alignment: .center, spacing: 3) {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(dimmed ? Hud.Ink.ink3 : Hud.Ink.ink1)
                .lineLimit(1)
                .fixedSize()
            if showsCaret { HudCaret() }
        }
    }
}

// MARK: - Helpers

extension Meeting {
    /// The kind of thing it is: a call, a place, or just a calendar item.
    var notchGlyph: HudGlyph {
        if meetingURL != nil { return .video }
        if location?.isEmpty == false { return .place }
        return .calendar
    }
}

private extension DictationResultSummary {
    var earWord: String {
        switch delivery {
        case .insertedViaAccessibility, .insertedViaPaste: String(localized: "Inserted")
        case .replacedSelection: String(localized: "Replaced")
        case .taskCreated: String(localized: "Task added")
        }
    }

    /// Where the words went: the app's name, or Tasks.
    func destinationWord(fallback: String?) -> String? {
        if delivery == .taskCreated { return String(localized: "Tasks") }
        if let appName, !appName.isEmpty { return appName }
        return fallback
    }
}
