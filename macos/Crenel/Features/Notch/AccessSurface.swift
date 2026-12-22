import SwiftUI

/// Why a permission is needed, in one sentence, and the way to System Settings. While a
/// recording runs its clock stays on top.
struct AccessSurface: View {
    struct Recording: Equatable {
        let startedAt: Date
        var isPaused = false
        var pausedOffset: TimeInterval = 0
    }

    let request: NotchAccessRequest
    var recording: Recording?
    /// A fixed clock, for renders and tests.
    var now: Date?
    let onSkip: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        NotchPage {
            if let recording, request.isDuringRecording { hint(recording) }
            HStack(alignment: .top, spacing: 14) {
                HudIcon(request.capability.hudGlyph, size: 20)
                    .foregroundStyle(Hud.Ink.signal)
                    .frame(width: 24, height: 24)
                    .notchSignalTarget()
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: request.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Hud.Ink.ink1)
                    Text(verbatim: request.message).hud(.meta).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            NotchControls {
                HudButton(request.skipTitle, key: "esc", kind: .ghost, action: onSkip).hudShortcut(.cancelAction)
                HudButton("Open Settings", key: "↩", kind: .primary, action: onOpenSettings).hudShortcut(.defaultAction)
            }
        }
    }

    private func hint(_ recording: Recording) -> some View {
        HStack(spacing: 8) {
            if recording.isPaused { HudIcon(.pause, size: 12) } else { HudLamp(.red, form: .dot, loop: .pulse) }
            if let now {
                clock(at: now, recording)
            } else {
                TimelineView(.periodic(from: recording.startedAt, by: 1)) { clock(at: $0.date, recording) }
            }
            Spacer(minLength: 0)
            Text(recording.isPaused ? "Recording is paused" : "Recording goes on").hud(.meta)
        }
        .accessibilityElement(children: .combine)
    }

    private func clock(at date: Date, _ recording: Recording) -> some View {
        HudSegmentDigits(HudFormat.stamp(max(0, date.timeIntervalSince(recording.startedAt) - recording.pausedOffset)),
                         height: 13, color: Hud.Ink.signal)
    }
}

extension SetupCapability {
    var hudGlyph: HudGlyph {
        switch self {
        case .calendar: .calendar
        case .reminders: .queue
        case .microphone: .mic
        case .notifications: .bell
        case .systemAudio: .speaker
        case .screenRecording: .screenshot
        case .accessibility: .accessibility
        case .inputMonitoring: .keyboard
        }
    }
}
