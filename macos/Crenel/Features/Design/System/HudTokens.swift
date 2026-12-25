import CoreText
import SwiftUI

/// Crenel's design language — "gece sürüşü" (night drive). Spec: `docs/DESIGN.md`;
/// source of truth: `docs/design/crenel-drive.html`. API reference: `README.md`
/// next to this file.
///
/// A modern macOS product skeleton — one typeface, sentence case, generous space, one
/// primary action — with retro dashboard-instrument details: lit segment numerals, tick
/// gauges, telltale lamps, printed scales. Information is lit, not drawn; unlit parts
/// stay visible as ghosts. A state's shape says what kind it is; colour only says how
/// bad. Nothing jumps: rows keep their size, highlights slide, shapes spring.
enum Hud {
    // MARK: Grid

    enum Space {
        static let x1: CGFloat = 4
        static let x2: CGFloat = 8
        static let x3: CGFloat = 12
        static let x4: CGFloat = 16
        static let x5: CGFloat = 20
        static let x6: CGFloat = 24
        static let x7: CGFloat = 28
        static let x8: CGFloat = 32
    }

    /// The measure model (2026-11-22, C13; spec: `docs/DESIGN.md` › Ölçü modeli).
    /// Every gap is a VISIBLE gap: text is measured cap height to baseline (`hudTrim`),
    /// icons by their ink (a 16 pt glyph is 13 pt of ink, 1.5 pt in from each side).
    /// The rhythm follows the reference: item to item, label to its group and section to
    /// section are close to each other, so the label — not a wide gap — separates sections.
    enum Layout {
        /// Panel edge → content, on every side.
        static let edge: CGFloat = 20
        /// Title ↔ its meta line.
        static let pair: CGFloat = 7
        /// Blocks inside one group (hero ↔ ruler, clock ↔ ramp).
        static let block: CGFloat = 16
        /// Item to item in a list.
        static let item: CGFloat = 20
        /// A section label to the first item under it.
        static let label: CGFloat = 20
        /// The last item of a section to the next section's label.
        static let section: CGFloat = 28
        /// Icon row: padding on every side, so the hover slab sits 10 pt around the ink.
        static let rowPad: CGFloat = 10
        /// Tile row: the tile already carries weight; the slab hugs it by 4 on top, left
        /// and bottom, the trailing value keeps `rowPad`.
        static let tilePad: CGFloat = 4
        /// Space between tile rows: tile to tile 12 = 4 + 4 + 4.
        static let tileGap: CGFloat = 4
        /// The hover slab behind a list row: it reaches `rowPad` past the text on both sides.
        static let slabRadius: CGFloat = 12
        /// Fields and rail items are pills; the shape caps this at half its height.
        static let hitRadius: CGFloat = 999
        /// A text field.
        static let field: CGFloat = 34
        /// The date/time tile of calendar and recording rows.
        static let tile = CGSize(width: 56, height: 36)
        static let tileRadius: CGFloat = 6
        /// A 16 pt glyph's ink starts 1.5 pt inside its box.
        static let glyphInset: CGFloat = 1.5
        /// Geist's line box: 0.295 em above the cap height and 0.295 em below the baseline.
        static let lineExcess: CGFloat = 0.295
    }

    enum Size {
        /// Legacy two-line list row. New screens use `Hud.Row`.
        static let row: CGFloat = 48
        /// `.ico-s` — icons in ears, rows and buttons.
        static let icon: CGFloat = 14
        /// `.ico-xs` — icons inside small buttons and meta lines.
        static let smallIcon: CGFloat = 12
        /// `.ico` — the icon grid itself: band buttons, telltales, task marks.
        static let glyph: CGFloat = 16
        /// Legacy open-panel width; the night-drive panel is `Hud.Notch.openWidth`.
        static let panelWidth: CGFloat = 490
        /// Distance from the panel frame to text (includes the top-corner flare of the
        /// open notch). Hover fills bleed `rowInset` beyond the text.
        static let panelInset: CGFloat = 30
        /// Row padding: text sits 10 pt inside its hover slab.
        static let rowInset: CGFloat = 10
        /// Row and hover-slab radius.
        static let corner: CGFloat = 10
        /// Normal button height.
        static let control: CGFloat = 28
    }

    /// Row geometry (`.row`, `.row-1`, `.trow`, `.group-h`, `.tcol`).
    enum Row {
        /// Two-line row: 50 pt, content top-aligned 9 pt down.
        static let twoLine: CGFloat = 50
        static let twoLineTop: CGFloat = 9
        /// One-line row, vertically centred.
        static let oneLine: CGFloat = 48
        /// Task row: an icon row, 33 = 10 + 13 (glyph ink) + 10.
        static let task: CGFloat = Layout.rowPad * 2 + 16 - 2 * Layout.glyphInset
        /// Settings row (minimum).
        static let setting: CGFloat = 50
        static let gap: CGFloat = 12
        static let inset: CGFloat = 10
        static let radius: CGFloat = 10
        static let groupHeader: CGFloat = 28
        /// Time column on the left of timetable rows.
        static let timeColumn: CGFloat = ClockText.uses24Hours() ? 42 : 58
    }

    /// Notch geometry (`#notch`, `.ears`, `.peek`, `.strip`, `.band`, `.console`).
    enum Notch {
        static let cameraGap: CGFloat = 186
        static let compactHeight: CGFloat = 32
        static let earPadding: CGFloat = 14
        static let earInnerPadding: CGFloat = 8
        static let earGap: CGFloat = 7
        static let earTitleMax: CGFloat = 118
        static let stripWidth: CGFloat = 440
        /// Ears with something to say: the same width as a strip, so the notch never jitters
        /// with the length of a title. Screens without a notch need no camera gap.
        static let earsWidth: CGFloat = 440
        static let flatEarsWidth: CGFloat = 248
        static let stripHeight: CGFloat = 38
        static let stripRadius: CGFloat = 12
        static let stripInset: CGFloat = 8
        static let stripBottom: CGFloat = 10
        static let openWidth: CGFloat = 496
        /// Content containers sit here; rows add `Layout.rowPad`, so text is at `Layout.edge`.
        static let openInset: CGFloat = Layout.edge - Layout.rowPad
        static let openBottom: CGFloat = Layout.edge - Layout.rowPad
        static let bandHeight: CGFloat = 32
        /// The open panel's tab row, under the camera band.
        static let tabRowHeight: CGFloat = 34
        static let consoleHeight: CGFloat = 44
        /// Top (outward flare) radius: compact, strip, open.
        static let topRadius: (compact: CGFloat, strip: CGFloat, open: CGFloat) = (6, 9, 14)
        /// Bottom radius: compact, strip, open.
        static let bottomRadius: (compact: CGFloat, strip: CGFloat, open: CGFloat) = (10, 18, 24)
        /// The compact notch leans in by this much when the pointer enters.
        static let lean = CGSize(width: 14, height: 4)
    }

    /// Desktop window geometry.
    enum Window {
        static let size = CGSize(width: 1060, height: 746)
        static let radius: CGFloat = 12
        static let sidebarWidth: CGFloat = 232
        static let toolbarHeight: CGFloat = 60
        static let settingsRailWidth: CGFloat = 200
        static let meetingListWidth: CGFloat = 300
        static let detailRailWidth: CGFloat = 232
        static let railItem: CGFloat = 38
    }

    // MARK: Radius

    enum Radius {
        /// Buttons, fields, rows and tabs: half the control's height, whatever it is.
        static let pill: CGFloat = 999
        /// Lamps, ruler blocks.
        static let lamp: CGFloat = 2
        /// Keycaps.
        static let key: CGFloat = 4
        /// xs buttons, chips.
        static let xs: CGFloat = 6
        /// Pills, segmented items, small chips.
        static let s: CGFloat = 7
        /// Buttons, selects, fields.
        static let control: CGFloat = 8
        /// Large buttons, rail items, search.
        static let l: CGFloat = 9
        /// Rows, hover slab, frames.
        static let row: CGFloat = 10
        /// Wells, strip, task input.
        static let well: CGFloat = 12
        /// Console.
        static let console: CGFloat = 13
        /// Sheets, settings groups, task card.
        static let sheet: CGFloat = 14
        /// Panels and tiles.
        static let panel: CGFloat = 16
    }

    // MARK: Colour — warm backlit ink; colour means state

    enum Ink {
        static let canvas = Color.black

        // Backlit ink: a hair warm, like a lit instrument face. Never pure grey.
        static let ink1 = Color(drive: 0xF5F5F5, light: 0x202124)
        static let ink2 = Color(drive: 0xB2B3B6, light: 0x585C61)
        static let ink3 = Color(drive: 0x999A9E, light: 0x656970)
        static let ink4 = Color(drive: 0x909196, light: 0x656970)
        static let ink5 = Color(drive: 0x393A3C, light: 0xCFD1D4)
        /// The closed notch at rest: there when you look for it, never asking to be looked at.
        static let ear = Color(hud: 0x85868B)
        static let earDim = Color(hud: 0x66676C)
        /// Unlit annunciator words.
        static let ghostWord = Color(hud: 0x6E6B66)
        /// Text on the lit (primary) key.
        static let onKey = Color(drive: 0x16171A, light: 0xFFFFFF)
        /// Danger ink on a secondary key.
        static let danger = Color(drive: 0xFF7970, light: 0xBD3429)

        // Legacy names for the same scale.
        static let text1 = ink1
        static let text2 = ink2
        static let text3 = ink3
        static let text4 = ink4

        // Surfaces on black: white at low opacity.
        /// Hover slab under a row.
        static let hover = Color.driveOverlay.opacity(0.067)
        /// Field well (text field, select, strip).
        static let field = Color.driveOverlay.opacity(0.051)
        /// Focused field.
        static let fieldFocus = Color.driveOverlay.opacity(0.09)
        /// Quiet button / chip.
        static let quiet = Color.driveOverlay.opacity(0.07)
        /// Selected segment, pill, tray state.
        static let selected = Color.driveOverlay.opacity(0.10)
        static let press = Color(white: 1, opacity: 0.10)
        /// Unlit meter track.
        static let track = Color.driveOverlay.opacity(0.08)
        /// Ghost for unlit instrument parts (6–13 % by instrument).
        static func ghost(_ opacity: Double = 0.09) -> Color { Color(white: 1, opacity: opacity) }

        /// Amber — waiting for you.
        static let signal = Color(drive: 0xFFB45C, light: 0x9C5103)
        /// Red — live capture, error, blocked.
        static let live = Color(drive: 0xFF7970, light: 0xBD3429)
        /// Phosphor teal — ready, connected, inserted (the app icon's colour).
        static let ok = Color(drive: 0x88D9B3, light: 0x127351)
        /// The mark's own teal (`i-mark` in the band and the app tile).
        static let mark = Color(hud: 0x14F0D4)
    }

    /// Lamp colours with their hot cores and the two glow layers (tight, wide).
    enum LampColor: Equatable, Sendable {
        case amber, red, teal, white
        /// Lit but quiet: flat ink-3, no glow (`on-d`).
        case dim
        case off

        var color: Color {
            switch self {
            case .amber: Ink.signal
            case .red: Ink.live
            case .teal: Ink.ok
            case .white: Ink.ink1
            case .dim: Ink.ink3
            case .off: Color(white: 1, opacity: 0.09)
            }
        }

        /// The centre of a lit lamp.
        var core: Color {
            switch self {
            case .amber: Color(hud: 0xFFE2B3)
            case .red: Color(hud: 0xFFC2B8)
            case .teal: Color(hud: 0xB9FFF3)
            case .white: .white
            case .dim, .off: color
            }
        }

        /// Where the core has fully become the lamp colour (radial stop).
        var coreStop: Double { self == .white ? 0.70 : 0.72 }

        /// Tight glow (CSS 5–6 px) and wide spill (CSS 14–16 px) opacities.
        var glow: (tight: Double, wide: Double) {
            switch self {
            case .amber: (0.70, 0.22)
            case .red: (0.75, 0.24)
            case .teal: (0.65, 0.20)
            case .white: (0.60, 0.16)
            case .dim, .off: (0, 0)
            }
        }

        var isLit: Bool { self != .off && self != .dim }
    }

    /// Window layers and raised surfaces.
    enum Layer {
        static let sidebar = Color(drive: 0x212226, light: 0xEEF0F2)
        static let window = Color(drive: 0x1B1C1E, light: 0xFBFBFB)
        static let sheet = Color(drive: 0x252628, light: 0xFFFFFF)
        static let wellTop = Color(drive: 0x161719, light: 0xEBEDEF)
        static let wellBottom = Color(drive: 0x191A1C, light: 0xF1F3F5)
        /// 1 px hairline rings.
        static let ring = Color.driveOverlay.opacity(0.075)
    }

    // MARK: Type — Geist only, sentence case; large sizes tighten, never widen

    enum Face {
        static let regular = "Geist-Regular"
        static let medium = "Geist-Medium"
        static let semibold = "Geist-SemiBold"
    }

    enum Style {
        /// 18 / 600, −0.014 em — the focused event, detail title.
        case hero
        /// 15 / 600, −0.006 em — card and result titles.
        case title
        /// 13 / 500 — row title.
        case body
        /// 12.5 / 500 — tabs, buttons, group headers.
        case label
        /// 12 / 400, ink-3 — second line.
        case meta
        /// 12 / 500, ink-3 — a section label ("Today · 3").
        case section
        /// 10.5 / 500, ink-4 — scale labels, under-unit.
        case micro
        /// 11 / 500, ink-3 — the unit beside a segment number ("min", "left", "%").
        case unit
        /// 13 / 400, line 1.6 — summary, transcript.
        case read
        /// 22 / 600, −0.02 em — desktop page heroes ("Next meeting" title).
        case page
        /// Legacy: emphasised value on the right of a row. Same as `body`.
        case value
        /// Legacy: large live value. New screens use `HudSegmentDigits`.
        case display

        var size: CGFloat {
            switch self {
            case .hero: 18
            case .title: 15
            case .body, .read, .value: 14
            case .label: 13
            case .meta, .section: 13
            case .micro: 10.5
            case .unit: 11
            case .page, .display: 30
            }
        }

        var weight: Weight {
            switch self {
            case .hero, .title, .page, .display: .semibold
            case .body, .label, .section, .micro, .unit, .value: .medium
            case .meta, .read: .regular
            }
        }

        var font: Font { Hud.font(size, weight) }

        /// What Geist's line box adds above the cap height and below the baseline (equal).
        var trim: CGFloat { size * Layout.lineExcess }

        /// Tracking in points (CSS em × size).
        var tracking: CGFloat {
            switch self {
            case .hero: -0.014 * 18
            case .title: -0.006 * 15
            case .page, .display: -0.039 * 30
            default: 0
            }
        }

        /// Extra space between lines so the line box matches the prototype's
        /// line-height (Geist's natural line is ≈ 1.3).
        var lineSpacing: CGFloat { self == .read ? 13 * 0.3 : 0 }

        var defaultColor: Color {
            switch self {
            case .meta, .unit, .section: Ink.ink3
            case .micro: Ink.ink4
            default: Ink.ink1
            }
        }
    }

    enum Weight { case regular, medium, semibold }

    static func font(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight == .semibold ? .semibold : weight == .medium ? .medium : .regular)
    }

    // MARK: Motion

    /// The whole app moves in three ways. Pick by what happens, never by taste:
    /// something already on screen changes place or size: `move`; something appears or
    /// leaves: `.hudFade` (`HudPages` for pages), where it stands; the pointer acts:
    /// `touch`. Nothing slides in from a side. Lights, gauges and loops are not motion of
    /// the interface and keep their own periods.
    enum Motion {
        /// The one spring: the notch's shape, plates, lists, rows, knobs, progress. Parts
        /// that move together share it, so they start and land together.
        static let spring = Spring(response: 0.36, dampingRatio: 0.88)
        static let move = Animation.spring(spring)
        /// New content fades in at its place while the shape is already on its way.
        static let appear = Animation.easeOut(duration: appearDuration).delay(0.05)
        static let appearDuration: Double = 0.2
        /// Leaving is twice as quick, so old and new are never read together.
        static let vanish = Animation.easeOut(duration: 0.1)
        /// One page into another in the same place: both fade together, so the window
        /// never goes dark between them.
        static let page = Animation.easeInOut(duration: 0.22)
        /// Hover, press, focus, selection colour.
        static let touch = Animation.easeOut(duration: 0.14)

        /// Ignition: gauges sweep to full (0.42 s) and settle to their value (0.52 s),
        /// both ease-out cubic.
        static let igniteUp = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.42)
        static let igniteDown = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.52)
        static let igniteUpDuration: Double = 0.42
        static let igniteDownDuration: Double = 0.52
        /// Pointer enters the compact notch: lean, then open after this delay.
        static let leanDelay: Double = 0.18
        /// Buttons, chips: colour and fill changes.
        static let hover = Animation.easeOut(duration: 0.15)
        /// Toggle knob, annunciator words.
        static let toggle = Animation.easeInOut(duration: 0.2)
        /// A card opening in place of its row.
        static let card = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.22)
        /// Onboarding lamps light this far apart.
        static let lampSequence: Double = 0.42
        /// Result strips close after 8 s; the "inserted" strip after 3 s.
        static let stripDismiss: Double = 8
        static let insertedDismiss: Double = 3

        // Loop periods.
        static let pulsePeriod: Double = 1.4
        static let breathePeriod: Double = 1.8
        static let blinkPeriod: Double = 1.1
        static let busyPeriod: Double = 1.05
        static let caretPeriod: Double = 1.0
        static let scanPeriod: Double = 1.6
        /// VU peak cell holds this long before it falls.
        static let peakHold: Double = 0.7
    }

    // MARK: Fonts

    /// Registers the bundled Geist faces once, on first use of any Hud font.
    private static let fontsReady: Void = {
        for name in [Face.regular, Face.medium, Face.semibold] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    /// Registers the bundled Geist faces with the process. Safe to call repeatedly.
    static func registerFonts() {
        _ = fontsReady
    }
}

extension Color {
    init(drive dark: UInt32, light: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let driveOverlay = Color(drive: 0xFFFFFF, light: 0x151A24)

    /// `Color(drive: 0xF5F5F5, light: 0x202124)` — an sRGB hex colour.
    init(hud hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// `color-mix(in srgb, self p%, white)`.
    func hudMixedWithWhite(_ whiteFraction: Double) -> Color {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        let f = whiteFraction
        return Color(
            .sRGB,
            red: Double(c.redComponent) * (1 - f) + f,
            green: Double(c.greenComponent) * (1 - f) + f,
            blue: Double(c.blueComponent) * (1 - f) + f,
            opacity: Double(c.alphaComponent)
        )
    }
}

// MARK: - Environment

private struct HudSurfaceKey: EnvironmentKey {
    static let defaultValue: Color = .black
}

extension EnvironmentValues {
    /// The colour behind the content (CSS `--surface`): icon cut-outs — the mic-off
    /// slash, corner badges — are drawn in it. Black in the notch; set it to
    /// `Hud.Layer.sidebar` / `.window` / `.sheet` on desktop layers.
    var hudSurface: Color {
        get { self[HudSurfaceKey.self] }
        set { self[HudSurfaceKey.self] = newValue }
    }
}

extension View {
    /// Applies a type style: font, tracking, line height and colour (the style's own
    /// ink when `color` is nil). Digits are tabular so times never shift.
    func hud(_ style: Hud.Style, _ color: Color? = nil) -> some View {
        font(style.font)
            .monospacedDigit()
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(color ?? style.defaultColor)
    }

    /// Trims a one-line text to its cap height and baseline, so the gaps around it are
    /// the gaps you see (CSS `text-box: trim-both cap alphabetic`). Descenders still draw.
    func hudTrim(_ style: Hud.Style) -> some View {
        padding(.vertical, -style.trim)
    }

    /// Type style and trim together: the usual form inside rows and labels.
    func hudTrimmed(_ style: Hud.Style, _ color: Color? = nil) -> some View {
        hud(style, color).lineLimit(1).hudTrim(style)
    }

    /// Declares the surface colour for icon cut-outs below this view.
    func hudSurface(_ color: Color) -> some View {
        environment(\.hudSurface, color)
    }

    /// Two-layer bloom, as a lit part behind glass: a tight core glow and a wide faint
    /// spill. Radii are the prototype's `drop-shadow(0 0 Npx …)` values, whose blur is a
    /// standard deviation — the same unit as SwiftUI's shadow radius. (`box-shadow` and
    /// `text-shadow` blurs are twice their deviation, so those are halved where used.)
    func hudGlow(_ color: Color, tight: CGFloat = 2, tightOpacity: Double = 0.6,
                 wide: CGFloat = 7, wideOpacity: Double = 0.22, enabled: Bool = true) -> some View {
        self
            .shadow(color: enabled ? color.opacity(tightOpacity) : .clear, radius: tight)
            .shadow(color: enabled ? color.opacity(wideOpacity) : .clear, radius: wide)
    }

    /// Light bleed (`.bleed`): a radial spill of the readout's colour behind it — 10 % at
    /// the centre, 3 % at 60 %, gone at the edge — reaching `inset` points past the view.
    /// Gauges have it built in; use this behind the recording clock (red).
    func hudBleed(_ color: Color, inset: CGFloat = 30) -> some View {
        background {
            EllipticalGradient(
                stops: [.init(color: color.opacity(0.10), location: 0), .init(color: color.opacity(0.03), location: 0.6),
                        .init(color: color.opacity(0), location: 1)],
                center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
            )
            .padding(-inset)
            .allowsHitTesting(false)
        }
    }

    /// A page change inside the notch, whose shape follows the page: the old page is gone,
    /// the new one fades in at its place. The first page just stands. Windows use `HudPages`.
    func hudPage(_ id: String) -> some View { modifier(HudPageChange(id: id)) }

    /// What this value adds, removes or resizes moves with everything around it.
    func hudMove(_ value: some Equatable) -> some View { modifier(HudMove(value: value)) }

    /// How anything answers the pointer. Buttons, pills and tiles also give 3 % under a
    /// press; full-width rows only light up.
    func hudTouch(hovering: Bool, pressed: Bool = false, gives: Bool = false) -> some View {
        modifier(HudTouch(hovering: hovering, pressed: pressed, gives: gives))
    }
}

extension AnyTransition {
    /// A window's page into the next one (`HudPages`).
    static var hudPage: AnyTransition { .opacity.animation(Hud.Motion.page) }

    /// The only way things appear and leave.
    static var hudFade: AnyTransition {
        .asymmetric(insertion: .opacity.animation(Hud.Motion.appear), removal: .opacity.animation(Hud.Motion.vanish))
    }
}

/// Pages that replace each other in one place: the old one fades out while the new one
/// fades in over it. A page is rebuilt when `id` changes, so what must outlive it belongs
/// to its parent.
struct HudPages<Content: View>: View {
    let id: AnyHashable
    var alignment = Alignment.top
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: alignment) {
            content.id(id).transition(.hudPage)
        }
    }
}

private struct HudMove<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View { content.animation(reduceMotion ? nil : Hud.Motion.move, value: value) }
}

private struct HudTouch: ViewModifier {
    let hovering: Bool
    let pressed: Bool
    let gives: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(gives && pressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : Hud.Motion.touch, value: hovering)
            .animation(reduceMotion ? nil : Hud.Motion.touch, value: pressed)
    }
}

private struct HudPageChange: ViewModifier {
    let id: String
    @State private var last: String
    @State private var changes = 0
    /// Not from nothing: an empty frame between two pages reads as a blink.
    private static let start = 0.3

    init(id: String) {
        self.id = id
        _last = State(initialValue: id)
    }

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: changes) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                MoveKeyframe(Self.start)
                LinearKeyframe(1, duration: Hud.Motion.appearDuration, timingCurve: .easeOut)
            }
            // Never a bright frame of the new page before its fade begins.
            .opacity(last == id ? 1 : Self.start)
            .onChange(of: id) { _, new in
                last = new
                changes += 1
            }
    }
}
