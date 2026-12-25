import SwiftUI

/// The first run in the notch: the stage stays, the step under it changes.
struct SetupSurface: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var crenelActions
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(spacing: 0) {
            SetupStageView(stage: model.stage)
                .overlay(alignment: .topLeading) { stageParts }
                .padding(.horizontal, -Hud.Notch.openInset)
                .padding(.top, -4)
            controls
                .padding(.horizontal, Hud.Layout.rowPad)
                .id(pageID)
                .hudPage(pageID)
        }
        .hudMove(pageID)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshGrants()
        }
        .onChange(of: appState.calendarIntegrationSnapshot) { model.calendarChanged() }
        .onChange(of: appState.liveTelemetry.dictationPartialTranscript) { _, text in model.hear(text) }
    }

    private var pageID: String {
        if model.fault != nil { return "fault" }
        return model.step == .calendar && model.isCalendarConnected ? "calendar.connected" : model.step.rawValue
    }

    /// What stands on the picture itself: the key to hold, the logos on their glass.
    @ViewBuilder private var stageParts: some View {
        if model.step == .dictation {
            SetupKeyArea(isListening: model.isListening, hold: model.hold).offset(x: 34, y: 60)
        } else if model.step == .account, let brand = model.brand {
            Group {
                if brand == .notion { logo(.notion, x: 50) }
                logo(brand.account, x: brand == .notion ? 146 : 74)
            }
            .transition(.hudFade)
        }
    }

    private func logo(_ brand: SetupBrand, x: CGFloat) -> some View {
        SetupLogo(brand: brand, size: 22).offset(x: x - 11, y: 95).accessibilityHidden(true)
    }

    // MARK: Steps

    @ViewBuilder private var controls: some View {
        if let fault = model.fault {
            faultPage(fault)
        } else {
            switch model.step {
            case .welcome: welcome
            case .calendar: calendar
            case .account: account
            case .sound: sound
            case .dictation: dictation
            case .done: word(String(localized: "Crenel is ready"))
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            word(SetupModel.story[model.chapter].title)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(SetupModel.story.indices, id: \.self) { index in
                    Button { model.show(chapter: index) } label: { SetupPip(index: index, current: model.chapter) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(SetupModel.story[index].title)
                        .accessibilityAddTraits(index == model.chapter ? .isSelected : [])
                }
            }
            .frame(height: 16)
            .padding(.top, 16)
            primary("Start", action: model.next).padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
        // Runs only while the panel is there to be seen.
        .task(id: model.chapter) {
            try? await Task.sleep(for: .seconds(SetupModel.story[model.chapter].duration))
            guard !Task.isCancelled else { return }
            model.nextChapter()
        }
    }

    private var calendar: some View {
        VStack(spacing: 0) {
            if !model.isCalendarConnected {
                HStack(spacing: 8) {
                    ForEach(SetupBrand.allCases) { brand in
                        Button { Task { await model.choose(brand) } } label: {
                            VStack(spacing: 10) {
                                SetupLogo(brand: brand, size: 30)
                                Text(verbatim: brand.title).font(.system(size: 13, weight: .medium))
                            }
                            .frame(maxWidth: .infinity).frame(height: 84)
                        }
                        .buttonStyle(SetupCardStyle())
                        .accessibilityLabel("Connect \(brand.title) calendar")
                    }
                }
                .padding(.top, 12)
            }
            footer
        }
    }

    private var account: some View {
        VStack(spacing: 0) {
            word(String(localized: "Turn on Calendars"))
            foot { primary("Open Settings", action: model.openAccounts) }
        }
    }

    private var sound: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                side(.mic, String(localized: "Microphone"), .microphone, isOn: model.hasMicrophone)
                side(.people, String(localized: "Call sound"), .systemAudio, isOn: model.hasCallSound)
            }
            .padding(.top, 12)
            footer
        }
    }

    private func side(_ glyph: HudGlyph, _ title: String, _ capability: SetupCapability, isOn: Bool) -> some View {
        Button { Task { await model.turnOn(capability) } } label: {
            HStack(spacing: 10) {
                HudIcon(glyph, size: 17)
                Text(verbatim: title).font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
                HudSwitch(isOn: isOn, tint: Hud.Ink.signal)
            }
            .padding(.leading, 16).padding(.trailing, 14)
            .frame(height: 48)
        }
        .buttonStyle(SetupCardStyle(isOn: isOn))
        .accessibilityValue(isOn ? "On" : "Off")
    }

    private var dictation: some View {
        VStack(spacing: 0) {
            word(String(localized: "Hold and speak"))
            languageDownload
            footer
        }
    }

    // MARK: Parts

    private func word(_ text: String) -> some View {
        ZStack {
            Text(verbatim: text).hud(.hero).lineLimit(1).id(text).transition(.hudFade)
        }
        .frame(maxWidth: .infinity).frame(height: 24)
        .padding(.top, 20)
        .accessibilityAddTraits(.isHeader)
    }

    /// Back on the left; on the right what goes on.
    private var footer: some View {
        foot {
            if model.isStepDone {
                primary("Continue", action: model.next)
            } else {
                HudButton("Later", kind: .ghost, action: model.next).padding(.trailing, -10)
            }
        }
    }

    private func foot(@ViewBuilder _ trailing: () -> some View) -> some View {
        NotchControls {
            if model.canGoBack {
                HudButton("Back", key: "esc", kind: .ghost, action: model.back).hudShortcut(.cancelAction).padding(.leading, -10)
            }
        } buttons: {
            trailing()
        }
        .padding(.top, 20)
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        HudButton(title, key: "↩", kind: .primary, action: action).hudShortcut(.defaultAction)
    }

    private func faultPage(_ fault: SetupModel.Fault) -> some View {
        VStack(spacing: 0) {
            NotchVerdict(status: fault.kind == .refused ? .off : .err, tint: Hud.Ink.live, title: fault.title, detail: fault.message)
                .padding(.top, 12)
            NotchControls {
                HudButton("Back", key: "esc", kind: .ghost, action: model.dismissFault).hudShortcut(.cancelAction).padding(.leading, -10)
            } buttons: {
                if fault.capability != nil {
                    HudButton("System Settings", key: "↩", kind: .primary) { Task { await model.retry() } }.hudShortcut(.defaultAction)
                } else {
                    primary("Try again", action: model.dismissFault)
                }
            }
            .padding(.top, 20)
        }
    }

    /// The dictation language isn't on this Mac: offered, never fetched by itself.
    @ViewBuilder private var languageDownload: some View {
        switch appState.localModels[.dictationLanguage] {
        case .missing, .failed:
            HStack {
                NotchWord(.wait, String(localized: "Dictation needs its language on this Mac"))
                Spacer(minLength: 12)
                HudButton("Download", size: .small) { crenelActions.downloadLocalModel(.dictationLanguage) }
            }
            .padding(.top, 16)
        case .downloading(let fraction):
            VStack(spacing: 10) {
                NotchWord(.busy, String(localized: "Downloading the language")).frame(maxWidth: .infinity, alignment: .leading)
                NotchTrack(fraction: fraction)
            }
            .padding(.top, 16)
        default: EmptyView()
        }
    }
}

// MARK: - Pieces

/// The calendar's own logo.
struct SetupLogo: View {
    let brand: SetupBrand
    let size: CGFloat

    /// Apple's comes from the Calendar app on this Mac. The system's icon is an HDR image; it
    /// is flattened, or the whole panel would be drawn in high dynamic range.
    private static let appleCalendar: NSImage = {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Calendar.app"), side = 128
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return icon }
        let box = CGRect(x: 0, y: 0, width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: box)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { NSImage(cgImage: $0, size: box.size) } ?? icon
    }()

    var body: some View {
        Group {
            if brand == .apple {
                // The app icon carries its own margin.
                Image(nsImage: Self.appleCalendar).resizable().scaleEffect(1.18)
            } else {
                Image("Logo\(brand.title)").resizable()
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
    }
}

/// One mark of the story's scale: past ones amber, the current one tall and lit.
private struct SetupPip: View {
    let index: Int
    let current: Int
    @State private var hovering = false

    var body: some View {
        let isOn = index == current
        RoundedRectangle(cornerRadius: 1)
            .fill(isOn ? Color(hud: 0xFFD9A4) : index < current ? Hud.Ink.signal : .white)
            .opacity(isOn ? 1 : index < current ? 0.55 : hovering ? 0.5 : 0.2)
            .frame(width: 1.7, height: isOn ? 14 : 6)
            .hudGlow(Hud.Ink.signal, tight: 1, wide: 3.5, wideOpacity: 0.4, enabled: isOn)
            .frame(width: 11, height: 16, alignment: .bottom)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .hudMove(current)
    }
}

/// A tile or a switch card: soft glass with a lit edge.
private struct SetupCardStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View { Card(configuration: configuration, isOn: isOn) }

    private struct Card: View {
        let configuration: Configuration
        let isOn: Bool
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            configuration.label
                .foregroundStyle(isOn || hovering ? Hud.Ink.ink1 : Hud.Ink.ink2)
                .background(LinearGradient(colors: [.white.opacity(hovering ? 0.09 : 0.05), .white.opacity(hovering ? 0.06 : 0.03)],
                                           startPoint: .top, endPoint: .bottom), in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.05)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .contentShape(shape)
                .onHover { hovering = $0 }
                .hudTouch(hovering: hovering, pressed: configuration.isPressed, gives: true)
        }
    }
}

/// The drawn key is a real one: it listens while it is held.
private struct SetupKeyArea: View {
    let isListening: Bool
    let hold: (Bool) -> Void
    @GestureState private var isPressed = false

    var body: some View {
        Color.clear
            .frame(width: 92, height: 92)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .gesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, pressed, _ in pressed = true })
            .onChange(of: isPressed) { _, pressed in hold(pressed) }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isListening ? "Stop listening" : "Try dictation")
            .accessibilityAction { hold(!isListening) }
    }
}
