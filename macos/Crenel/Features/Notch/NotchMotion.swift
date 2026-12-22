import SwiftUI

// The notch's light and its opening. Movement itself is `Hud.Motion`: the shell, the pages
// and everything on them share it. Nothing here keeps drawing at rest.

extension Hud.Motion {
    /// `1 - e^(-6.7x)(cos 9x + .74 sin 9x)`: the path of the lamps, drawn, not animated.
    static func travelValue(_ x: Double) -> Double {
        guard x < 1 else { return 1 }
        return 1 - exp(-6.7 * x) * (cos(9 * x) + 0.74 * sin(9 * x))
    }
}

// MARK: - Surfaces

/// What the notch is showing. When it changes, the light and the reveal play once.
struct NotchSurface: Equatable {
    enum Tone: Equatable {
        case aqua, amber, good, fault

        var color: Color {
            switch self {
            case .aqua: Hud.Ink.mark
            case .amber: Color(hud: 0xFFB35C)
            case .good: Hud.Ink.ok
            case .fault: Hud.Ink.live
            }
        }

        /// Results and faults also send the six lamps along the edge.
        var signals: Bool { self == .good || self == .fault }
    }

    var id: String
    /// Going to a smaller depth plays the light backwards.
    var depth = 0
    var tone: Tone = .amber
}

struct NotchSurfaceKey: PreferenceKey {
    static let defaultValue: NotchSurface? = nil
    static func reduce(value: inout NotchSurface?, nextValue: () -> NotchSurface?) {
        value = nextValue() ?? value
    }
}

/// Where the six lamps meet: the status lamp in the right ear.
struct NotchSignalTargetKey: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = nextValue() ?? value
    }
}

extension View {
    func notchSurface(_ id: String, depth: Int = 0, tone: NotchSurface.Tone = .amber) -> some View {
        preference(key: NotchSurfaceKey.self, value: NotchSurface(id: id, depth: depth, tone: tone))
    }

    func notchSurface(_ surface: NotchSurface?) -> some View {
        preference(key: NotchSurfaceKey.self, value: surface)
    }

    func notchSignalTarget() -> some View {
        anchorPreference(key: NotchSignalTargetKey.self, value: .center) { $0 }
    }
}

// MARK: - Opening

/// The panel grows out of the notch with the shell and folds back into it.
private struct NotchPanelGrowth: ViewModifier {
    let isIn: Bool
    func body(content: Content) -> some View { content.scaleEffect(isIn ? 1 : 0.94, anchor: .top) }
}

extension AnyTransition {
    static func notchPanel(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .hudFade }
        return .hudFade.combined(with: .modifier(active: NotchPanelGrowth(isIn: false), identity: NotchPanelGrowth(isIn: true))
            .animation(Hud.Motion.move))
    }
}

// MARK: - Light

/// One pass of light, from its start date until its duration is over.
struct NotchLight: Equatable {
    var start = Date()
    var tone: NotchSurface.Tone
    var reversed = false
    var duration = 0.66
}

struct NotchScanView: View {
    let light: NotchLight

    var body: some View {
        NotchClock(start: light.start, duration: light.duration) { t in
            let phase = 1 - pow(1 - t, 2.25)
            GeometryReader { proxy in
                Rectangle().fill(.black).colorEffect(ShaderLibrary.crenelNotchScan(
                    .float2(proxy.size), .float(phase), .float(light.reversed ? 1 : 0), .color(light.tone.color)
                ))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Draws frames from `start` for `duration` seconds, then removes itself or holds its last
/// frame. The timeline is gone afterwards, so an idle notch costs no GPU time.
struct NotchClock<Content: View>: View {
    let start: Date
    let duration: Double
    var holds = false
    @ViewBuilder let content: (Double) -> Content
    @State private var finished: Date?

    var body: some View {
        Group {
            if finished == start {
                if holds { content(1) }
            } else {
                TimelineView(.animation) { context in
                    let t = min(1, max(0, context.date.timeIntervalSince(start) / duration))
                    if t < 1 || holds { content(t) }
                }
            }
        }
        .task(id: start) {
            let left = start.addingTimeInterval(duration).timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled else { return }
            finished = start
        }
    }
}

/// The six lamp cells of the mark, in units of its own grid.
enum NotchCells {
    static let all: [(x: Double, y: Double, opacity: Double)] = [
        (-1, -0.75, 0.72), (-1.5, 0.25, 0.8), (-0.5, 0.75, 0.55),
        (0.5, 0.75, 0.68), (1, -0.75, 0.60), (1.5, 0.25, 1)
    ]
}

/// The setup hero: light guides around the camera's step and the mark's six cells falling
/// into place. 1.32 s, then a still picture.
struct NotchHero: View {
    var start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                frame(1)
            } else {
                NotchClock(start: start, duration: 1.32, holds: true) { frame($0) }
            }
        }
        .frame(height: 172)
        .accessibilityHidden(true)
    }

    private func frame(_ t: Double) -> some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.black).colorEffect(ShaderLibrary.crenelNotchHero(
                    .float2(proxy.size), .float(1 - pow(1 - t, 2.25)), .color(Hud.Ink.mark)
                ))
                Canvas { context, size in Self.drawMark(in: &context, size: size, t: t) }
            }
        }
    }

    static func drawMark(in context: inout GraphicsContext, size: CGSize, t: Double) {
        let side = 19.5
        for (index, cell) in NotchCells.all.enumerated() {
            let local = min(1, max(0, (t - 0.04 * Double(index)) * 1.35))
            let s = Hud.Motion.travelValue(local)
            var layer = context
            layer.translateBy(x: size.width / 2 + cell.x * (20 + 34 * (1 - s)),
                              y: size.height / 2 + 20 * cell.y - 82 * (1 - s))
            layer.scaleBy(x: 1, y: 0.98 + 2 * (1 - s))
            layer.opacity = min(1, local * 4) * cell.opacity
            let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
            var glow = layer
            glow.addFilter(.shadow(color: Hud.Ink.mark.opacity(0.8), radius: (18 + 22 * (1 - s)) / 2))
            glow.fill(Path(box), with: .radialGradient(
                Gradient(stops: [.init(color: Color(hud: 0xBDFFF5), location: 0), .init(color: Hud.Ink.mark, location: 0.49),
                                 .init(color: Color(hud: 0x08776E), location: 1)]),
                center: CGPoint(x: -3, y: -5), startRadius: 0, endRadius: 16))
            layer.fill(Path(CGRect(x: -side / 2, y: -side / 2, width: side, height: 0.7)), with: .color(.white.opacity(0.63)))
            layer.fill(Path(CGRect(x: -side / 2, y: side / 2 - 1.4, width: side, height: 1.4)),
                       with: .color(Color(hud: 0x063C39, opacity: 0.6)))
        }
    }
}

/// Six short lights leave the shoulders and meet at the status lamp: done, or failed.
struct NotchSignalView: View {
    let light: NotchLight
    /// The status lamp, in this view's space; nil runs along the bottom edge.
    var target: CGPoint?
    var cameraWidth: CGFloat = 0

    static let duration = 0.69

    var body: some View {
        NotchClock(start: light.start, duration: Self.duration) { u in
            Canvas { context, size in draw(in: &context, size: size, u: u) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, u: Double) {
        context.addFilter(.shadow(color: light.tone.color, radius: 4.5))
        let width = size.width
        let end = target?.x ?? width / 2
        let y = target?.y ?? size.height - 3
        for (index, cell) in NotchCells.all.enumerated() {
            let t = min(1, max(0, (u - Double(index) * 0.034) / 0.83))
            guard t > 0, t < 1 else { continue }
            // Closed, the lamps never cross the camera or the words beside it.
            let span = min(58, max(16, (width - 186) * 0.23))
            let from = target != nil
                ? end + (end > width / 2 ? -1 : 1) * span * (0.75 + 0.16 * cell.x)
                : (cell.x < 0 ? 16 : width - 16)
            for trail in stride(from: 6, through: 0, by: -1) {
                let k = max(0, t - Double(trail) * 0.018)
                let s = k * k * (3 - 2 * k)
                let px = from + (end - from) * s
                let py = y + sin(.pi * s) * (target != nil ? cell.y * 12 : -4 + cell.y * 3)
                if target == nil, cameraWidth > 0, py < 32, abs(px - width / 2) < cameraWidth / 2 + 3 { continue }
                let fade = trail == 0 ? 1 : 0.2 * (1 - Double(trail) / 7)
                context.opacity = sin(.pi * t) * (0.5 + cell.opacity * 0.5) * fade
                context.fill(Path(CGRect(x: px - 4, y: py - 1.5, width: 8, height: trail == 0 ? 3 : 1)),
                             with: .color(light.tone.color))
            }
        }
    }
}

/// The light a choice gives off: six reflections cross the row and land on its check.
struct NotchIgnite: ViewModifier {
    let isOn: Bool
    var tone: NotchSurface.Tone = .amber
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let start {
                    NotchClock(start: start, duration: 0.59) { t in
                        Canvas { context, size in
                            context.addFilter(.shadow(color: tone.color, radius: 3.5))
                            for (index, cell) in NotchCells.all.enumerated() {
                                let u = min(1, max(0, (t * 590 - Double(index) * 24) / 460))
                                let s = Hud.Motion.travelValue(u)
                                let x = size.width - 18 - (1 - s) * (size.width - 38) + cell.x * 6 * (1 - s)
                                let y = size.height / 2 + sin(.pi * s) * (size.height / 2 - 4) + cell.y * 5 * (1 - s)
                                context.opacity = max(0, sin(.pi * u)) * cell.opacity
                                context.fill(Path(CGRect(x: x - 4, y: y - 1.5, width: 8, height: 3)), with: .color(tone.color))
                            }
                        }
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: isOn) { _, on in if on, !reduceMotion { start = Date() } }
    }
}

extension View {
    func notchIgnite(_ isOn: Bool, tone: NotchSurface.Tone = .amber) -> some View {
        modifier(NotchIgnite(isOn: isOn, tone: tone))
    }
}
