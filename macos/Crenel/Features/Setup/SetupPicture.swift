import AppKit
import SwiftUI

// What the setup's stage shows at any moment, as plain values: where the glass stands, how
// lit it is, which words it carries. `SetupStageView` hands it to the shader. The approved
// picture is artifacts/ux-audit/prototip-son.html; places and times are taken from there.

/// A value on its way to another one, from the moment it was sent.
struct SetupGlide: Equatable {
    private(set) var from = 0.0
    private(set) var to = 0.0
    private(set) var since = Date.distantPast
    var rate = 6.0

    init(_ value: Double = 0, rate: Double = 6) {
        from = value
        to = value
        self.rate = rate
    }

    func value(at now: Date) -> Double {
        let t = max(0, now.timeIntervalSince(since))
        return to + (from - to) * exp(-rate * t)
    }

    mutating func send(to target: Double, at now: Date) {
        guard target != to else { return }
        from = value(at: now)
        to = target
        since = now
    }

    func hasArrived(at now: Date) -> Bool { from == to || now.timeIntervalSince(since) > 6 / rate }
}

/// Words are light in one of three inks.
enum SetupInk: Equatable { case white, amber, quiet }

/// Something written on the stage. The shader bends it, lights it and swells the lines round it.
enum SetupMark: Equatable {
    case text(String, x: Double, y: Double, size: Double, centered: Bool, ink: SetupInk, light: Double)
    case figures(String, x: Double, y: Double, height: Double, ink: SetupInk, light: Double)
    case check(x: Double, y: Double, size: Double, drawn: Double, ink: SetupInk, light: Double)
    case caret(x: Double, y: Double, light: Double)
}

/// One scene of the stage, how it began and what stood there before.
struct SetupPicture: Equatable {
    /// The numbers are the shader's.
    enum Scene: Int, CaseIterable {
        case day, countdown, voices, note, tasks, key, account
    }

    struct Event: Equatable {
        var time: String
        var title: String
    }

    struct Word: Equatable {
        var text: String
        var since: Date
    }

    /// What can change while a scene stands.
    struct Content: Equatable {
        /// The day has run out into its meetings.
        var isFull = false
        var events: [Event] = SetupPicture.sampleEvents
        var microphone = SetupGlide()
        var callSound = SetupGlide()
        var hold = SetupGlide(rate: 9)
        var isHolding = false
        var keyLabel = "fn"
        var words: [Word] = []
        /// Notion's calendar reaches the Mac through its Google account.
        var isNotion = false
        var today = Date()
    }

    /// A piece of glass.
    struct Piece: Equatable {
        /// Middle and half size.
        var x, y, w, h: Double
        var light: Double
        var amber: Double
        var presence: Double
        var corner: Double

        init(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ light: Double, _ amber: Double, _ presence: Double, _ corner: Double? = nil) {
            self.x = x; self.y = y; self.w = w; self.h = h
            self.light = light; self.amber = amber; self.presence = presence
            self.corner = corner ?? min(w, h)
        }

        func mixed(_ other: Piece, place: Double, look: Double) -> Piece {
            func m(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
            return Piece(m(x, other.x, place), m(y, other.y, place), m(w, other.w, place), m(h, other.h, place),
                         m(light, other.light, look), m(amber, other.amber, look), m(presence, other.presence, look),
                         m(corner, other.corner, look))
        }
    }

    /// One drawn moment.
    struct Moment: Equatable {
        var values: [Float]
        var marks: [SetupMark]
        /// The pointer that shows what to switch on.
        var pointer: CGPoint?
        var pointerLight = 0.0
    }

    private struct Before: Equatable {
        var scene: Scene
        var content: Content
        var time: Double
        var pieces: [Piece]
    }

    let scene: Scene
    var content: Content
    let start: Date
    /// Moves for as long as it stands.
    var loops = false
    /// Seconds after which it comes to rest.
    var rest = 3.0
    private var before: Before?
    private var fromHero = false
    /// The clock of the lines, carried over so they never jump.
    private var base = 0.0

    init(_ scene: Scene, _ content: Content = Content(), start: Date, loops: Bool = false, rest: Double = 3, after previous: SetupPicture? = nil) {
        self.scene = scene
        self.content = content
        self.start = start
        self.loops = loops
        self.rest = rest
        if let previous {
            let time = previous.time(at: start)
            before = Before(scene: previous.scene, content: previous.content, time: time, pieces: previous.pieces(at: start))
            base = previous.base + time
        } else {
            fromHero = true
        }
    }

    static let size = CGSize(width: 496, height: 212)
    private static let pieceCount = 8

    // MARK: Time

    /// Seconds into the scene. A day that doesn't loop slows down before it stops.
    private func time(at now: Date) -> Double {
        let t = max(0, now.timeIntervalSince(start))
        guard scene == .day, !loops, t > rest / 2 else { return t }
        let u = Self.unit((t - rest / 2) / rest)
        return rest / 2 + rest * (u - u * u / 2)
    }

    /// The moment nothing moves any more; nil while it goes on.
    func restsAt(_ now: Date) -> Date? {
        if loops || content.isHolding { return nil }
        if scene == .voices, content.microphone.to + content.callSound.to > 0 { return nil }
        var end = start.addingTimeInterval(rest * 1.5)
        for glide in [content.microphone, content.callSound, content.hold] where !glide.hasArrived(at: now) {
            end = max(end, now.addingTimeInterval(6 / glide.rate))
        }
        if let last = content.words.last?.since { end = max(end, last.addingTimeInterval(0.4)) }
        return end
    }

    /// The still that stands for the scene when motion is reduced.
    private var stillTime: Double {
        switch scene {
        case .countdown: 2.2
        case .note: 3.4
        case .tasks: 4.4
        case .account: 3
        default: 2.5
        }
    }

    // MARK: Scenes

    private struct Pose {
        var pieces: [Piece]
        var needs = SIMD4<Double>(repeating: 0)
        /// How far the mark on the right is lit.
        var mark = 0.0
    }

    private static func pose(_ scene: Scene, _ content: Content, _ t: Double, _ now: Date) -> Pose {
        switch scene {
        case .day:
            let full = content.isFull
            var pieces = [Piece(104, 106, 42, 46, full ? 0.8 : 0.6, 0, 1, 30)]
            for i in 0..<3 {
                let n = Double(i), k = full ? ease((t - 0.30 - n * 0.2) / 0.7) : 0
                // A row nobody has filled yet is dark glass.
                let light = i < content.events.count ? (i == 0 ? 0.9 : 0.30) : 0.08
                pieces.append(Piece(mix(128, 344, k), mix(106 + (n - 1) * 12, 68 + n * 38, k), mix(12, 90, k), mix(10, 13.5, k),
                                    light * k, i == 0 && !content.events.isEmpty ? 1 : 0, full ? ease((t - 0.25 - n * 0.2) / 0.2) : 0))
            }
            return Pose(pieces: pieces, needs: [full ? 1 : 0, 1, content.events.isEmpty ? 0 : 1, 0])
        case .countdown:
            let left = t < 1 ? ease((t - 0.12) / 0.75) : mix(1, 0.4, ease((t - 1) / 0.95))
            return Pose(pieces: [Piece(248, 106, 38, 38, 0.62, 1, 1)], needs: [left, 0, 0, 0])
        case .voices:
            let levels = [content.microphone.value(at: now), content.callSound.value(at: now)]
            let pieces = [0, 1].map { side -> Piece in
                let speaks = voice(t, mine: side == 0), half = 30 + 1.5 * speaks
                return Piece(side == 0 ? 71 : 425, 106, half, half, levels[side] * (0.55 + 0.45 * speaks), Double(side), 1)
            }
            return Pose(pieces: pieces, needs: [levels[0], levels[1], 0, 0])
        case .note:
            return Pose(pieces: [Piece(281, 44, 55, 12.5, 0.7, 0, 1)])
        case .tasks:
            return Pose(pieces: (0..<3).map { i in
                let k = ease((t - done(i)) / 0.3), half = 10.5 + k * (1 - k) * 6
                return Piece(172, 66 + 40 * Double(i), half, half, 0.10 + 0.9 * k, 0, 1)
            })
        case .key:
            let held = content.hold.value(at: now)
            return Pose(pieces: [Piece(80, 106, 34 - held * 2, 34 - held * 2, 0.6 + 0.4 * held, held, 1, 24)], needs: [held, 0, 0, 0])
        case .account:
            let l = t.truncatingRemainder(dividingBy: accountPeriod), away = 1 - ease((l - 4.85) / 0.25)
            let on = ease((l - 1.85) / 0.25) * away
            return Pose(pieces: [Piece(278, 106, 46, 34, 0.10 + 0.7 * on, 0, 1, 26),
                                 Piece(content.isNotion ? 146 : 74, 106, 24, 24, 0.16, 0, 1),
                                 Piece(50, 106, 24, 24, 0.16, 0, content.isNotion ? 1 : 0)],
                        needs: [on, l, content.isNotion ? 74 : 98, ease((l - 1.85) / 0.2) * (1 - ease((l - 4.85) / 0.2))],
                        mark: on * unit((l - 2.3) * 2))
        }
    }

    private static let accountPeriod = 5.2
    private static func done(_ task: Int) -> Double { 0.7 + Double(task) * 1.05 }

    private static func words(_ scene: Scene, _ content: Content, _ t: Double, _ now: Date, light: Double, calm: Bool) -> [SetupMark] {
        guard light > 0 else { return [] }
        func say(_ text: String, _ x: Double, _ y: Double, _ size: Double, _ ink: SetupInk = .white, k: Double = 1, centered: Bool = false) -> SetupMark? {
            k > 0 ? .text(text, x: x, y: y, size: size, centered: centered, ink: ink, light: k * light) : nil
        }
        switch scene {
        case .day:
            var marks = [say(HudFormat.cached("EEEE", date: content.today), 104, 82, 12, k: 0.7, centered: true),
                         .figures(HudFormat.cached("d", date: content.today), x: 104, y: 91, height: 29, ink: .white, light: light),
                         say(HudFormat.cached("MMMM", date: content.today), 104, 138, 12, k: 0.7, centered: true)]
            guard content.isFull else { return marks.compactMap { $0 } }
            for (i, event) in content.events.prefix(3).enumerated() {
                let n = Double(i), k = ease((t - 0.75 - n * 0.2) / 0.35), y = 72.4 + n * 38, ink: SetupInk = i == 0 ? .amber : .white
                let title = max(316, 272 + SetupLetters.width(event.time, 12.5) + 9)
                marks.append(say(event.time, 272, y, 12.5, ink, k: k * 0.72))
                marks.append(say(SetupLetters.fitted(event.title, 12.5, to: 424 - title), title, y, 12.5, ink, k: k))
            }
            if content.events.isEmpty {
                marks.append(say(String(localized: "Nothing this week"), 344, 110.4, 12.5, k: ease((t - 0.95) / 0.35) * 0.72, centered: true))
            }
            return marks.compactMap { $0 }
        case .countdown:
            return [.figures("12", x: 248, y: 86, height: 31, ink: .amber, light: light),
                    say(String(localized: "min"), 248, 131, 10.5, .amber, k: 0.75, centered: true)].compactMap { $0 }
        case .voices:
            return [say(String(localized: "You"), 71, 110.4, 12.5, content.microphone.to > 0 ? .white : .quiet, centered: true),
                    say(String(localized: "Others"), 425, 110.4, 12.5, content.callSound.to > 0 ? .amber : .quiet, centered: true)].compactMap { $0 }
        case .note:
            var marks = [say(String(localized: "Design review"), 281, 48.4, 12.5, centered: true)]
            let points = [String(localized: "Turkish comes first"), String(localized: "Keep the first group small"), String(localized: "Next call on Friday")]
            for (i, point) in points.enumerated() {
                let y = 117 + Double(i) * 24, k = ease((t - 1.1 - Double(i) * 0.38) / 0.45)
                if k > 0 { marks.append(.check(x: 232, y: y, size: 8, drawn: k, ink: .amber, light: light)) }
                marks.append(say(point, 246 - (1 - k) * 6, y + 4.4, 12.5, k: k * 0.9))
            }
            return marks.compactMap { $0 }
        case .tasks:
            var marks: [SetupMark?] = []
            let tasks = [String(localized: "Send the group list"), String(localized: "Check the summaries"), String(localized: "Write the plan")]
            for (i, task) in tasks.enumerated() {
                let y = 66 + 40 * Double(i), k = ease((t - done(i)) / 0.3), drawn = unit((t - done(i) - 0.1) / 0.24)
                if drawn > 0 { marks.append(.check(x: 172, y: y, size: 9, drawn: drawn, ink: .white, light: light)) }
                marks.append(say(task, 196, y + 4.5, 13, k: 1 - k * 0.55))
            }
            return marks.compactMap { $0 }
        case .key:
            var marks = [say(content.keyLabel, 80, content.keyLabel.count > 2 ? 110.5 : 112, content.keyLabel.count > 2 ? 14 : 18,
                             content.hold.value(at: now) > 0.5 ? .amber : .white, centered: true)]
            let lines = SetupLetters.lines(content.words.map(\.text), 14.5, width: 142)
            let shown = lines.suffix(5), top = 101 - Double(max(0, shown.count - 2)) * 11
            var end = (x: 290.0, y: top)
            for (row, line) in shown.enumerated() {
                for place in line {
                    let word = content.words[place.index], y = top + Double(row) * 22
                    marks.append(say(word.text, 290 + place.x, y, 14.5, k: calm ? 1 : unit(now.timeIntervalSince(word.since) / 0.18)))
                    end = (290 + place.x + place.width + 4, y)
                }
            }
            if content.isHolding || content.words.isEmpty, calm || sin(t * 5.5) > -0.2 {
                marks.append(.caret(x: end.x + 1, y: end.y - 12.5, light: light))
            }
            return marks.compactMap { $0 }
        case .account:
            return [say(String(localized: "Calendars"), 278, 95, 12.5, centered: true)].compactMap { $0 }
        }
    }

    // MARK: Drawing

    /// The six cells of the mark, where the welcome animation leaves them.
    private static let cells = NotchCells.all.map { (x: 248 + 20 * $0.x, y: 102 + 20 * $0.y, light: $0.opacity) }
    private static let hero = seats([1, 0, 2, 3, 4, 5].map { Piece(cells[$0].x, cells[$0].y, 9.75, 9.75, cells[$0].light, 0, 1, 0) })

    /// Every scene has eight seats; the ones it doesn't use wait inside a piece, unseen.
    private static func seats(_ pieces: [Piece]) -> [Piece] {
        (0..<pieceCount).map { i in
            guard i >= pieces.count else { return pieces[i] }
            var spare = pieces[i % pieces.count]
            spare.presence = 0
            return spare
        }
    }

    private func pieces(at now: Date) -> [Piece] {
        let t = time(at: now), to = Self.seats(Self.pose(scene, content, t, now).pieces)
        guard let from = fromHero ? Self.hero : before?.pieces else { return to }
        return to.indices.map { i in
            let x = Self.unit((t - 0.02 * Double(i)) / 0.95)
            var piece = from[i].mixed(to[i], place: fromHero ? Self.ease(x * 1.25) : Hud.Motion.travelValue(x), look: Self.ease(x * 1.7))
            if !fromHero, to[i].presence < 0.01, from[i].presence > 0.01 {
                piece.presence = from[i].presence * (1 - Self.ease(t / 0.3))
            }
            return piece
        }
    }

    /// - Parameter calm: motion is reduced: the scene's still, whatever the clock says.
    func moment(at now: Date, calm: Bool) -> Moment {
        let now = calm ? now.addingTimeInterval(3_600) : now
        let t = calm ? stillTime : time(at: now), pose = Self.pose(scene, content, t, now)
        let before = calm ? nil : before, home = fromHero && !calm
        let told = before.map { $0.time + t } ?? 0
        let k = before == nil ? 1 : Self.ease(t / 0.6), morph = home ? Self.ease((t - 0.05) / 0.95) : 1
        let solid = home ? 1 - Self.ease((t - 0.25) / 0.45) : 0
        let goo = calm ? 7 : (7 + 22 * (1 - Self.ease((t - 0.25) / 1.25))) * (1 - solid)
        let pieces = calm ? Self.seats(pose.pieces) : pieces(at: now)
        let oldPose = before.map { Self.pose($0.scene, $0.content, told, now) }

        var values: [Double] = [
            calm ? 2 : base + t, t, told, morph,
            k, before?.scene == .countdown ? 1 : 0, scene == .countdown ? 1 : 0,
            (scene == .account ? k : 0) + (before?.scene == .account ? 1 - k : 0),
            solid, goo, Double((before?.scene ?? scene).rawValue), Double(scene.rawValue)
        ]
        for needs in [oldPose?.needs ?? pose.needs, pose.needs] { values += [needs.x, needs.y, needs.z, needs.w] }
        for piece in pieces { values += [piece.x, piece.y, piece.w, piece.h] }
        for piece in pieces { values += [piece.light, piece.amber, piece.presence, piece.corner] }
        let mark = scene == .account ? pose.mark : before?.scene == .account ? oldPose?.mark ?? 0 : 0
        for (i, cell) in NotchCells.all.enumerated() {
            values += [431 + cell.x * 14, 106 + cell.y * 14, Double(i) / 6 < mark ? cell.opacity : 0, 0]
        }

        var marks: [SetupMark] = []
        if let before {
            marks += Self.words(before.scene, before.content, told, now, light: 1 - Self.unit(t / 0.18), calm: false)
        }
        let light = calm ? 1 : Self.ease((t - (home ? 0.55 : 0.28)) / 0.35)
        marks += Self.words(scene, content, t, now, light: light, calm: calm)

        var moment = Moment(values: values.map(Float.init), marks: marks)
        if scene == .account {
            let l = t.truncatingRemainder(dividingBy: Self.accountPeriod), go = Self.ease((l - 0.7) / 0.9), out = Self.ease((l - 3) / 0.9)
            moment.pointer = CGPoint(x: Self.mix(Self.mix(420, 278, go), 420, out),
                                     y: Self.mix(Self.mix(196, 119, go), 196, out) + (l > 1.75 && l < 1.95 ? 1 : 0))
            moment.pointerLight = light
        }
        return moment
    }

    // MARK: Curves

    private static func unit(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func ease(_ x: Double) -> Double { let x = unit(x); return x * x * (3 - 2 * x) }
    private static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    /// The same turns the shader draws, so a side swells while its waves leave it.
    private static func voice(_ t: Double, mine: Bool) -> Double {
        unit(0.5 + 1.3 * sin(t * 1.5 + (mine ? 0.6 : 3.7))) * (0.35 + 0.65 * abs(sin(t * (mine ? 7.3 : 6.1)) * cos(t * (mine ? 2.6 : 3.4))))
    }

    static var sampleEvents: [Event] {
        let day = Calendar.current.startOfDay(for: Date())
        return [(15.5, String(localized: "Design review")), (16.25, String(localized: "Research plan")), (17, String(localized: "Product planning"))].map {
            Event(time: HudFormat.clock(day.addingTimeInterval($0.0 * 3_600)), title: $0.1)
        }
    }
}

/// Measures the stage's own type: the system face at a given size.
enum SetupLetters {
    static func width(_ text: String, _ size: Double) -> Double {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
    }

    static func fitted(_ text: String, _ size: Double, to width: Double) -> String {
        guard Self.width(text, size) > width else { return text }
        var short = text
        while !short.isEmpty, Self.width(short + "…", size) > width { short.removeLast() }
        return short.trimmingCharacters(in: .whitespaces) + "…"
    }

    static func lines(_ words: [String], _ size: Double, width: Double) -> [[(index: Int, x: Double, width: Double)]] {
        var lines: [[(index: Int, x: Double, width: Double)]] = [], x = 0.0
        for (index, word) in words.enumerated() {
            let w = Self.width(word, size)
            if lines.isEmpty || (x > 0 && x + w > width) {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append((index, x, w))
            x += w + 4
        }
        return lines
    }
}
