import SwiftUI

/// The picture at the top of the setup. It stays while the pages under it change, so the
/// glass glides from one step into the next. The model owns it; it survives a folded notch.
@MainActor
final class SetupStage: ObservableObject {
    /// nil: the welcome animation stands there.
    @Published private(set) var picture: SetupPicture?
    @Published private(set) var heroStart = Date()
    /// Nothing moves any more, so nothing is drawn.
    @Published private(set) var isResting = false
    private var sleeper: Task<Void, Never>?

    func showHero() {
        sleeper?.cancel()
        picture = nil
        heroStart = Date()
    }

    func show(_ scene: SetupPicture.Scene, _ content: SetupPicture.Content = .init(), loops: Bool = false, rest: Double = 3) {
        picture = SetupPicture(scene, content, start: Date(), loops: loops, rest: rest, after: picture)
        wake()
    }

    func setVoices(microphone: Bool, callSound: Bool) {
        update(.voices) { content, now in
            content.microphone.send(to: microphone ? 1 : 0, at: now)
            content.callSound.send(to: callSound ? 1 : 0, at: now)
        }
    }

    func setHolding(_ isHolding: Bool) {
        update(.key) { content, now in
            guard content.isHolding != isHolding else { return }
            if isHolding { content.words = [] }
            content.isHolding = isHolding
            content.hold.send(to: isHolding ? 1 : 0, at: now)
        }
    }

    func setKey(_ label: String) {
        update(.key) { content, _ in content.keyLabel = label }
    }

    /// The words so far. The ones already there stay as they are; a corrected word is
    /// replaced in place.
    func say(_ text: String) {
        update(.key) { content, now in
            let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            content.words = words.enumerated().map { i, word in
                .init(text: word, since: i < content.words.count ? content.words[i].since : now)
            }
        }
    }

    func setEvents(_ events: [SetupPicture.Event]) {
        update(.day) { content, _ in content.events = events }
    }

    private func update(_ scene: SetupPicture.Scene, _ change: (inout SetupPicture.Content, Date) -> Void) {
        guard var picture, picture.scene == scene else { return }
        change(&picture.content, Date())
        guard picture != self.picture else { return }
        self.picture = picture
        wake()
    }

    private func wake() {
        sleeper?.cancel()
        if isResting { isResting = false }
        guard let end = picture?.restsAt(Date()) else { return }
        sleeper = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.isResting = true
        }
    }

    deinit { sleeper?.cancel() }
}

struct SetupStageView: View {
    @ObservedObject var stage: SetupStage

    var body: some View {
        ZStack(alignment: .top) {
            if let picture = stage.picture {
                // Leaving the welcome animation it takes over on the same frame; going back it fades.
                SetupField(picture: picture, isResting: stage.isResting)
                    .transition(.asymmetric(insertion: .identity, removal: .hudFade))
                    .zIndex(1)
            } else {
                NotchHero(start: stage.heroStart).id(stage.heroStart).padding(.top, 16)
                    .transition(.identity)
            }
        }
        .frame(width: SetupPicture.size.width, height: SetupPicture.size.height, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// The running picture.
private struct SetupField: View {
    let picture: SetupPicture
    let isResting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hudVisibility) private var visibility

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: isResting || reduceMotion || visibility?.isHidden == true)) { context in
            SetupFrame(moment: picture.moment(at: context.date, calm: reduceMotion))
        }
    }
}

/// One moment, drawn.
struct SetupFrame: View {
    let moment: SetupPicture.Moment

    var body: some View {
        SetupWords(marks: moment.marks).equatable()
            .layerEffect(
                ShaderLibrary.crenelSetupStage(
                    .color(Color(.sRGB, red: 1, green: 0, blue: 0)), .color(Color(.sRGB, red: 0, green: 1, blue: 0)),
                    .color(Color(.sRGB, red: 0, green: 0, blue: 1)), .floatArray(moment.values)
                ),
                maxSampleOffset: SetupWords.sheet
            )
            .frame(height: SetupPicture.size.height, alignment: .top)
            .overlay(alignment: .topLeading) {
                if let pointer = moment.pointer {
                    SetupPointer().fill(.white).stroke(.black, lineWidth: 1)
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
                        .opacity(moment.pointerLight)
                        .offset(x: pointer.x, y: pointer.y)
                }
            }
            .clipped()
    }
}

private struct SetupPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([(0, 0), (0, 14.2), (3.3, 11.1), (5.5, 16.2), (7.9, 15.2), (5.8, 10.2), (10.2, 10.2)].map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
}

/// The sheet of words under the shader: white, amber and quiet ink in one colour channel
/// each. Under the stage lie the two soft quarter-size copies the shader reads the glow from.
private struct SetupWords: View, Equatable {
    let marks: [SetupMark]

    static let sheet = CGSize(width: 496, height: 269)

    var body: some View {
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            guard !marks.isEmpty else { return }
            var sharp = context
            sharp.clip(to: Path(CGRect(origin: .zero, size: SetupPicture.size)))
            draw(in: &sharp)
            for (x, blur) in [(0.0, 0.44), (132.0, 1.15)] {
                var copy = context
                copy.clip(to: Path(CGRect(x: x, y: 216, width: 124, height: 53)))
                copy.addFilter(.blur(radius: blur))
                copy.drawLayer { layer in
                    layer.translateBy(x: x, y: 216)
                    layer.scaleBy(x: 0.25, y: 0.25)
                    draw(in: &layer)
                }
            }
        }
        .frame(width: Self.sheet.width, height: Self.sheet.height)
    }

    private func color(_ ink: SetupInk) -> Color {
        switch ink {
        case .quiet: Color(.sRGB, red: 1, green: 0, blue: 0)
        case .white: Color(.sRGB, red: 0, green: 1, blue: 0)
        case .amber: Color(.sRGB, red: 0, green: 0, blue: 1)
        }
    }

    private func draw(in context: inout GraphicsContext) {
        context.blendMode = .plusLighter
        for mark in marks {
            var layer = context
            switch mark {
            case let .text(text, x, y, size, centered, ink, light):
                layer.opacity = light
                let resolved = layer.resolve(Text(verbatim: text).font(.system(size: size)).foregroundStyle(color(ink)))
                let box = resolved.measure(in: CGSize(width: 1_000, height: 100))
                layer.draw(resolved, in: CGRect(x: centered ? x - box.width / 2 : x, y: y - resolved.firstBaseline(in: box),
                                                width: box.width + 1, height: box.height))
            case let .figures(text, x, y, height, ink, light):
                let art = HudSegmentArt(text: text, cells: 0), scale = height / 18
                let place = CGAffineTransform(a: 1, b: 0, c: -tan(7 * .pi / 180), d: 1, tx: 2.2, ty: 0)
                    .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                    .concatenating(CGAffineTransform(translationX: x - art.width * scale / 2, y: y))
                layer.opacity = light
                layer.fill(art.lit.applying(place), with: .color(color(ink)))
                layer.opacity = light * 0.07
                layer.fill(art.ghost.applying(place), with: .color(color(ink)))
            case let .check(x, y, size, drawn, ink, light):
                var path = Path()
                path.addLines([(-0.5, 0.04), (-0.14, 0.40), (0.52, -0.38)].map { CGPoint(x: x + $0.0 * size, y: y + $0.1 * size) })
                layer.opacity = light
                layer.stroke(path.trimmedPath(from: 0, to: drawn), with: .color(color(ink)),
                             style: StrokeStyle(lineWidth: size * 0.16, lineCap: .round, lineJoin: .round))
            case let .caret(x, y, light):
                layer.opacity = light
                layer.fill(Path(roundedRect: CGRect(x: x, y: y, width: 1.6, height: 16), cornerRadius: 0.8), with: .color(color(.amber)))
            }
        }
    }
}
