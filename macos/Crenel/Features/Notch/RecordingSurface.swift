import AppKit
import SwiftUI

/// Recording: the elapsed time as the one big number, a cell meter per source, the
/// controls, whatever needs saying in one line each, and the last things heard.
struct RecordingSurface: View {
    /// One line under the meters: a status shape and a sentence.
    struct Warning: Identifiable, Equatable {
        let status: HudStatus
        let text: String
        var id: String { text }
    }

    let startedAt: Date
    var isPaused = false
    var onTogglePause: () -> Void = {}
    var inputStatus: String?
    var missingMic = false
    /// The calendar event being recorded, when it is known.
    var title: String?
    /// The event's planned length; the ramp is only drawn when this is known.
    var plannedLength: TimeInterval?
    /// The meeting mic gate; nil when the mic is simply recorded.
    var microphone: MeetingMicrophoneState?
    var microphoneLevel: Double = 0
    var callLevel: Double = 0
    /// The call's audio stream dropped.
    var callFailed = false
    /// Chart recorder samples, one a second, oldest first.
    var levels: [Double] = []
    /// The app whose mute button the mic follows ("Zoom"), when that is verified.
    var muteFollows: String?
    var warnings: [Warning] = []
    /// A fixed clock, for renders and tests.
    var now: Date?
    /// Meters start full and fall: only when the panel opens from closed.
    var ignite = false
    /// Screenshots taken so far, and why the last one failed (nil when it saved).
    var screenshotCount = 0
    var screenshotNote: String?
    /// When the last one saved: the knob and the line say so for a moment.
    var screenshotSavedAt: Date?
    var onScreenshot: () -> Void = {}
    var onToggleMicrophone: () -> Void = {}
    var onStop: () -> Void = {}
    var onDelete: (() -> Void)?

    /// The other side of the call: nil while it is recorded, a sentence when it is not.
    var systemAudioNote: SystemAudioNote?
    /// Opens the recording options; nil hides the control.
    var onOptions: (() -> Void)?
    /// The last things heard; nil when live transcription is off.
    var liveLines: [LiveTranscriptLine]?
    var liveNote: String?
    /// The newest screenshot, small.
    var screenshotThumbnail: NSImage?
    /// Where on the recording's clock the newest screenshot sits.
    var screenshotOffset: TimeInterval?

    /// Mic only, or the moment the call's audio joined.
    enum SystemAudioNote: Equatable {
        /// `canAsk`: macOS has not been asked yet, so the button can ask.
        case micOnly(canAsk: Bool)
        case joined(at: TimeInterval)
    }

    var onEnableSystemAudio: () -> Void = {}
    /// Set when Accessibility is refused: mute has to be handled by hand.
    var onEnableMuteSync: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hudVisibility) private var hudVisibility
    @State private var showsScreenshotSaved = false

    var body: some View {
        NotchPage {
            header
            if hasNotes { notes }
            if let liveLines {
                NotchSection(String(localized: "Live transcript")) { live(liveLines) }
            }
            if screenshotNote == nil, screenshotCount > 0 { proof }
        }
        .task(id: screenshotSavedAt) {
            guard let screenshotSavedAt else {
                showsScreenshotSaved = false
                return
            }
            let remaining = 2.0 - Date().timeIntervalSince(screenshotSavedAt)
            guard remaining > 0 else {
                showsScreenshotSaved = false
                return
            }
            showsScreenshotSaved = true
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            showsScreenshotSaved = false
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Text(verbatim: title ?? String(localized: "Quick recording")).hud(.hero).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if isPaused { HudIcon(.pause, size: 12) } else { HudLamp(.red, form: .dot, loop: .pulse) }
                    Text(isPaused ? "Paused" : "Recording").hud(.meta, Hud.Ink.ink1)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 18) {
                clock { elapsed in
                    let text = HudFormat.stamp(elapsed)
                    HudSegmentDigits(text, height: text.count > 5 ? 32 : 39, color: Hud.Ink.signal)
                        .accessibilityLabel(NotchAccessibilityContract.recordingDurationLabel(text))
                }
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    let micOff = isPaused || microphone == .closed || microphone == .unknown
                    meter(missingMic ? "No input" : micOff && !isPaused ? "Mic off" : "Mic",
                          level: micOff || missingMic ? 0 : microphoneLevel)
                    meter("Call", level: isPaused || callFailed || isMicOnly ? 0 : callLevel)
                }
                .frame(maxWidth: 230)
            }
            HStack(spacing: 6) {
                if let microphone {
                    HudIconButton(microphone == .open ? .mic : .micOff, help: "Toggle microphone", action: onToggleMicrophone)
                        .accessibilityLabel(NotchAccessibilityContract.microphoneGateLabel(microphone)).disabled(isPaused)
                }
                HudIconButton(showsScreenshotSaved ? .check : .screenshot, tint: showsScreenshotSaved ? Hud.Ink.ok : nil,
                              help: "Take screenshot", action: onScreenshot)
                    .disabled(isPaused)
                if let onOptions {
                    HudIconButton(.more, help: "Recording options", action: onOptions)
                }
                Spacer(minLength: 0)
                HudButton(isPaused ? "Resume" : "Pause", glyph: isPaused ? .play : .pause, action: onTogglePause)
                Button(action: onStop) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1).fill(Hud.Ink.live).frame(width: 9, height: 9)
                        Text("Stop")
                    }
                }
                .buttonStyle(HudButtonStyle(kind: .primary))
                .contextMenu {
                    if let onDelete { Button("Delete recording", role: .destructive, action: onDelete) }
                }
                .accessibilityLabel("Stop recording")
            }
            .padding(.leading, -8)
        }
    }

    private var isMicOnly: Bool {
        if case .micOnly = systemAudioNote { return true }
        return false
    }

    private func meter(_ title: LocalizedStringKey, level: Double) -> some View {
        HStack(spacing: 8) {
            Text(title).hud(.meta, Hud.Ink.ink2).lineLimit(1).frame(width: 56, alignment: .leading)
            Canvas { context, size in
                let count = Int(size.width / 6)
                for i in 0..<count {
                    let progress = Double(i) / Double(count)
                    let color = progress < level ? (progress > 0.86 ? Hud.Ink.live : Hud.Ink.signal) : Color(hud: 0x35312B)
                    context.fill(Path(CGRect(x: i * 6, y: 0, width: 4, height: 8)), with: .color(color))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue("\(Int(min(1, max(0, level)) * 100))%")
    }

    // MARK: What needs saying

    private var showsFollow: Bool {
        !isPaused && warnings.isEmpty && muteFollows != nil && microphone != nil && microphone != .unknown
    }

    private var hasNotes: Bool {
        inputStatus != nil || showsFollow || screenshotNote != nil || !warnings.isEmpty
            || systemAudioNote != nil || onEnableMuteSync != nil
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let inputStatus {
                if !isPaused, missingMic || callFailed {
                    warning(.init(status: .warn, text: inputStatus))
                } else {
                    Text(verbatim: inputStatus).hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            switch systemAudioNote {
            case .micOnly(let canAsk):
                NotchLine(.speaker, String(localized: "Mic only"), String(localized: "The call’s audio isn’t in this recording.")) {
                    HudButton(canAsk ? "Add call audio" : "Open Settings", size: .small, action: onEnableSystemAudio)
                }
            case .joined(let offset):
                NotchWord(.good, String(localized: "Call audio added at \(HudFormat.stamp(offset))."))
            case nil: EmptyView()
            }
            if let onEnableMuteSync {
                NotchLine(.accessibility, String(localized: "Manage mute manually"),
                          String(localized: "Crenel can’t read mute in Zoom or Meet.")) {
                    HudButton("Settings", size: .small, action: onEnableMuteSync)
                }
            }
            if showsFollow, let muteFollows {
                NotchWord(.good, String(localized: "Your mic follows mute in \(muteFollows)"))
            }
            if let screenshotNote { warning(.init(status: .warn, text: screenshotNote)) }
            ForEach(warnings) { warning($0) }
        }
    }

    private func warning(_ warning: Warning) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HudStatusShape(warning.status)
                .frame(width: 13)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            Text(verbatim: warning.text).hud(.meta, Hud.Ink.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func live(_ lines: [LiveTranscriptLine]) -> some View {
        if let liveNote {
            Text(verbatim: liveNote).hud(.meta).fixedSize(horizontal: false, vertical: true)
        } else if lines.isEmpty {
            Text("Waiting for speech.").hud(.meta)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(lines.suffix(3)) { line in
                    NotchQuote(speaker: line.source.label, time: HudFormat.stamp(line.offset), text: line.text)
                        .opacity(line.isFinal ? 1 : 0.7)
                        .transition(.hudFade)
                }
            }
            .animation(reduceMotion ? nil : Hud.Motion.move, value: lines)
        }
    }

    /// The newest screenshot and where it went.
    private var proof: some View {
        HStack(spacing: 9) {
            if let screenshotThumbnail {
                Image(nsImage: screenshotThumbnail).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityHidden(true)
            }
            HudIcon(.camera, size: 16).foregroundStyle(showsScreenshotSaved ? Hud.Ink.ok : Hud.Ink.ink2)
            Group {
                if let screenshotOffset, screenshotCount == 1 {
                    Text("Screenshot linked in the transcript · \(HudFormat.stamp(screenshotOffset))")
                } else if screenshotCount == 1 {
                    Text("1 screenshot, linked in the transcript")
                } else {
                    Text("\(screenshotCount) screenshots, linked in the transcript")
                }
            }
            .hud(.meta, Hud.Ink.ink2).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, screenshotThumbnail == nil ? 9 : 4)
        .background(Hud.Ink.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// The elapsed time, ticking once a second unless the clock is fixed or tab is hidden.
    @ViewBuilder
    private func clock<Content: View>(@ViewBuilder _ content: @escaping (TimeInterval) -> Content) -> some View {
        if let now {
            VStack(alignment: .leading, spacing: 0) { content(max(0, now.timeIntervalSince(startedAt))) }
        } else {
            TimelineView(HudPausableSchedule(from: startedAt, by: 1, paused: hudVisibility?.isHidden == true)) { context in
                VStack(alignment: .leading, spacing: Hud.Layout.block) { content(max(0, context.date.timeIntervalSince(startedAt))) }
            }
        }
    }

}

// MARK: - From the app's state

extension RecordingSurface {
    /// The one-line warnings of a running recording, most important first.
    static func warnings(
        gate: MeetingMicrophoneGate?,
        clientName: String?,
        capture: RecordingCaptureStatus,
        safetyMessage: String?
    ) -> [Warning] {
        var warnings: [Warning] = []
        if let warning = capture.muteWarning {
            warnings.append(Warning(status: .warn, text: warning))
        }
        if let gate, gate.state == .unknown {
            switch gate.events.last?.source {
            case .processChanged:
                warnings.append(Warning(status: .warn, text: "Meeting app changed. Your mic is off until it’s verified."))
            case .systemInterruption:
                warnings.append(Warning(status: .warn, text: "Mac is going to sleep. Mic is off and the recording is ending."))
            default:
                if let clientName {
                    warnings.append(Warning(status: .warn, text: "Couldn’t read \(clientName)’s mute state, so your mic is kept off"))
                } else {
                    warnings.append(Warning(status: .warn, text: "Couldn’t read the mute state, so your mic is kept off"))
                }
            }
        }
        switch capture.microphone.connectionState {
        case .disconnected(let deviceName):
            warnings.append(Warning(status: .err, text: "\(deviceName) disconnected. Reconnect it or stop the recording."))
        case .recovered(let deviceName):
            warnings.append(Warning(status: .warn, text: "Microphone changed. Recording continues with \(deviceName)."))
        case .pipelineStalled, .writerFailed, .pipelineReconnecting:
            warnings.append(Warning(status: .err, text: "The microphone stopped. Stopping to keep what’s recorded."))
        case .pipelineRecovered, .preparing, .ready:
            break
        }
        switch capture.systemAudio.connectionState {
        case .pipelineReconnecting, .writerFailed:
            if let message = capture.systemAudio.connectionState.message {
                warnings.append(Warning(status: .warn, text: message))
            }
        case .pipelineStalled, .disconnected:
            warnings.append(Warning(status: .err, text: "Call audio stopped. Stopping to keep what’s recorded."))
        case .pipelineRecovered, .recovered:
            warnings.append(Warning(status: .warn, text: "Call audio is back."))
        case .preparing, .ready:
            break
        }
        if let safetyMessage, !safetyMessage.isEmpty, !warnings.contains(where: { $0.text == safetyMessage }) {
            warnings.append(Warning(status: .err, text: safetyMessage))
        }
        return warnings
    }

    static func clientName(_ clientID: MeetingClientID?) -> String? {
        switch clientID {
        case .zoom: "Zoom"
        case .googleMeetChrome: "Google Meet"
        case .unsupported, nil: nil
        }
    }
}
