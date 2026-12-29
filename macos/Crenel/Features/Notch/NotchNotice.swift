import SwiftUI

/// A short strip the app puts under the closed notch: one sentence, at most two answers.
/// Used where the calendar, recording and dictation states have nothing of their own to
/// say (preparing for a call, a finished model download, a stopped job).
struct NotchNotice: Equatable, Identifiable {
    struct Answer {
        var title: String
        var key: String?
        var isPrimary = false
        var run: @MainActor () -> Void
    }

    var id: String
    /// Left ear; the mark when nil.
    var glyph: HudGlyph?
    var title: String
    /// Right ear.
    var detail: String?
    /// The shape before the sentence; a green lamp when nil.
    var status: HudStatus?
    var sentence: String
    var answers: [Answer] = []
    /// Seconds until it leaves on its own; nil waits for an answer.
    var lifetime: TimeInterval?
    /// Not worth interrupting a video.
    var isPatient = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.sentence == rhs.sentence && lhs.detail == rhs.detail && lhs.status == rhs.status
    }
}

/// Crenel is waiting for macOS: its permission dialog or System Settings is in front.
struct NotchPermissionWait: Equatable {
    /// System Settings is open rather than a dialog.
    var inSettings = false
}

// MARK: - Ear meter

/// The voice in the ear: thin bars around the middle line, 24 frames a second while sound
/// arrives and a flat row of dots otherwise.
struct NotchEarMeter: View {
    var level: Double
    var width: CGFloat = 52
    var isLive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if isLive, !reduceMotion, level > 0.02 {
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1 / 24)) { context in
                    bars(time: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1_000) * 9)
                }
            } else {
                bars(time: 0)
            }
        }
        .frame(width: width, height: 16)
        .accessibilityHidden(true)
    }

    private func bars(time: Double) -> some View {
        let gain = isLive ? min(1, max(0, level) * 1.5) : 0
        return Canvas { context, size in
            var x: CGFloat = 0
            while x < size.width {
                let wave = abs(sin(x * 0.058 + time * 0.55) * cos(x * 0.24 - time * 0.73))
                let amplitude = wave * gain
                let height = 2 + (size.height - 2) * amplitude
                context.fill(Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: 2.5, height: height), cornerRadius: 0.6),
                             with: .color(amplitude > 0.84 ? Hud.Ink.live : Hud.Ink.signal))
                x += 4.5
            }
        }
    }
}
