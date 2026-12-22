import SwiftUI

// The pieces every notch panel is built from: a page with 16 pt between its parts, a
// heading, lines, a track, quotes and the row of buttons at the bottom. Panels say what
// they show; spacing and type live here.

/// One panel body. Its parts drop in one after another when it appears.
struct NotchPage<Content: View>: View {
    var spacing: CGFloat = Hud.Layout.block
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, Hud.Layout.rowPad)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Title 18, sentence 13 under it.
struct NotchHeading: View {
    let title: String
    var detail: String?

    init(_ title: String, _ detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: title).hud(.hero).lineLimit(1).truncationMode(.tail)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail).hud(.meta).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What happened, with its shape in a well: "Audio file couldn't be read".
struct NotchVerdict: View {
    let status: HudStatus
    var tint: Color?
    let title: String
    var detail: String?

    var body: some View {
        HStack(spacing: 12) {
            HudStatusWell(status, tint: tint).notchSignalTarget()
            NotchHeading(title, detail)
            Spacer(minLength: 0)
        }
    }
}

/// A status shape and one or two words: "Ready", "Working", "Queued".
struct NotchWord: View {
    enum Kind: Equatable { case good, status(HudStatus) }
    let kind: Kind
    let text: String

    init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }

    init(_ status: HudStatus, _ text: String) { self.init(.status(status), text) }

    var body: some View {
        HStack(spacing: 7) {
            switch kind {
            case .good: HudLamp(.teal)
            case .status(.busy): HudBusy()
            case .status(let status): HudStatusShape(status)
            }
            Text(verbatim: text).hud(.meta).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The section word over a group of lines.
struct NotchSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).hud(.section).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// One line of a panel: a glyph, a title, a sentence under it and something at the end.
/// With an action the whole line is a button with the row slab.
struct NotchLine<Trailing: View>: View {
    enum Size { case regular, single, preference }

    var glyph: HudGlyph?
    let title: String
    var detail: String?
    var size: Size
    var isChosen: Bool
    var action: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    init(_ glyph: HudGlyph? = nil, _ title: String, _ detail: String? = nil, size: Size = .regular, isChosen: Bool = false,
         action: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.glyph = glyph
        self.title = title
        self.detail = detail
        self.size = size
        self.isChosen = isChosen
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        if let action {
            Button(action: action) { row }
                .buttonStyle(NotchLineStyle(isChosen: isChosen))
                .padding(.horizontal, -Hud.Layout.rowPad)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
        } else {
            row.padding(.horizontal, -Hud.Layout.rowPad)
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                if let glyph {
                    HudIcon(glyph, size: 16)
                        .foregroundStyle(isChosen ? Hud.Ink.signal : Hud.Ink.ink1)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title).hud(.body).lineLimit(1)
                        .frame(minHeight: 16)
                    if let detail, !detail.isEmpty {
                        Text(verbatim: detail).hud(.meta).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, Hud.Layout.rowPad)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var minHeight: CGFloat {
        switch size {
        case .regular: detail == nil ? 44 : 56
        case .single: 36
        case .preference: 46
        }
    }
}

extension NotchLine where Trailing == EmptyView {
    init(_ glyph: HudGlyph? = nil, _ title: String, _ detail: String? = nil, size: Size = .regular, isChosen: Bool = false,
         action: (() -> Void)? = nil) {
        self.init(glyph, title, detail, size: size, isChosen: isChosen, action: action) { EmptyView() }
    }
}

/// The slab behind a line: brighter while chosen, faint under the pointer.
struct NotchLineStyle: ButtonStyle {
    var isChosen = false

    func makeBody(configuration: Configuration) -> some View {
        Slab(configuration: configuration, isChosen: isChosen)
    }

    private struct Slab: View {
        let configuration: Configuration
        let isChosen: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .modifier(HudFlashesOnHover(hovering: hovering))
                .background(RoundedRectangle(cornerRadius: Hud.Layout.slabRadius, style: .continuous).fill(isChosen || configuration.isPressed ? Hud.Ink.selected : hovering ? Hud.Ink.hover : .clear))
                .onHover { hovering = $0 }
                .animation(reduceMotion ? nil : Hud.Motion.touch, value: hovering)
                .animation(reduceMotion ? nil : Hud.Motion.touch, value: isChosen)
                .animation(reduceMotion ? nil : Hud.Motion.touch, value: configuration.isPressed)
        }
    }
}

/// How far along: amber cells, 5 pt wide, 2 pt apart.
struct NotchTrack: View {
    /// 0…1.
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        cells(Hud.Ink.track)
            .overlay {
                GeometryReader { proxy in
                    cells(Hud.Ink.signal)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: proxy.size.width * min(1, max(0, fraction)))
                        }
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : Hud.Motion.move, value: fraction)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int((min(1, max(0, fraction)) * 100).rounded()))%")
    }

    private func cells(_ color: Color) -> some View {
        Canvas { context, size in
            var x: CGFloat = 0
            while x < size.width {
                context.fill(Path(CGRect(x: x, y: 0, width: min(5, size.width - x), height: size.height)), with: .color(color))
                x += 7
            }
        }
    }
}

/// Text on the soft field.
struct NotchWell<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(.horizontal, 16).padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Hud.Ink.field, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Who said it and when, then the words.
struct NotchQuote: View {
    var speaker: String?
    var time: String?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let source = [speaker, time].compactMap { $0 }.joined(separator: " · ")
            if !source.isEmpty { Text(verbatim: source).hud(.meta) }
            Text(verbatim: text).font(.system(size: 14)).lineSpacing(4).foregroundStyle(Hud.Ink.ink1)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The buttons at the bottom, at the trailing edge; an optional quiet one leads.
struct NotchControls<Leading: View, Buttons: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var buttons: Buttons

    var body: some View {
        HStack(spacing: 8) {
            leading
            Spacer(minLength: 0)
            buttons
        }
    }
}

extension NotchControls where Leading == EmptyView {
    init(@ViewBuilder buttons: () -> Buttons) {
        self.init(leading: { EmptyView() }, buttons: buttons)
    }
}

/// A question answered where it was asked: the row of buttons turns into it. No alert
/// opens over the notch.
struct HudConfirm: View {
    let question: String
    var detail: String?
    let action: LocalizedStringKey
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: question).hud(.label, Hud.Ink.ink1)
                if let detail { Text(verbatim: detail).hud(.meta) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HudButton("Cancel", kind: .ghost, action: onCancel).hudShortcut(.cancelAction)
            HudButton(action, kind: .danger, action: onConfirm)
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The panel closes when the pointer leaves it, unless that would lose what was typed.
    func holdsNotchOpen(_ unsaved: Bool) -> some View { modifier(NotchHold(unsaved: unsaved)) }
}

private struct NotchHold: ViewModifier {
    let unsaved: Bool
    @Environment(\.hudRelief) private var inNotch
    @Environment(\.crenelActions) private var actions

    func body(content: Content) -> some View {
        content
            .onChange(of: unsaved) { _, unsaved in if inNotch { actions.holdNotchOpen(unsaved) } }
            .onDisappear { if inNotch, unsaved { actions.holdNotchOpen(false) } }
    }
}
