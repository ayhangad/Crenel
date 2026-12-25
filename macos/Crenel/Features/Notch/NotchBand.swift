import SwiftUI

/// The camera band of the open notch (`.band`): the row beside the camera housing is the
/// panel's chrome. Brand on the left, window · pin on the right; the middle belongs to the
/// camera. The tabs (Today · Meetings · Tasks) sit on their own row under it, so they
/// never crowd the housing. Both stay put while the content scrolls.
struct NotchBand: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.crenelActions) private var actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onTogglePin: () -> Void
    var meetingSection = MeetingSection.notes
    /// Setup and permission questions: the name and the way out, nothing else.
    var isPlain = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotchBandRow {
                HStack(spacing: 8) {
                    if isPlain, let setup = appState.setup {
                        SetupBandMark(model: setup)
                    } else {
                        HudMark(width: 21).accessibilityLabel("Crenel")
                    }
                    if isPlain {
                        Text(verbatim: "Crenel").hud(.meta, Hud.Ink.ink2).accessibilityHidden(true)
                    } else {
                        HudIconButton(.search, isOn: appState.notchRoute == .search, help: "Search Crenel") {
                            appState.notchRoute = appState.notchRoute == .search ? nil : .search
                        }
                        .hudShortcut("k", modifiers: .command)
                    }
                }
            } trailing: {
                HStack(spacing: 2) {
                    if !isPlain {
                    Button(action: onTogglePin) {
                        HudIcon(.pin, size: 16)
                            .rotationEffect(.degrees(appState.isNotchPinned ? 0 : 30))
                    }
                    .buttonStyle(HudButtonStyle(kind: .icon, isOn: appState.isNotchPinned))
                    .animation(reduceMotion ? nil : Hud.Motion.touch, value: appState.isNotchPinned)
                    .help(appState.isNotchPinned ? "Unpin panel" : "Keep panel open")
                    .accessibilityLabel(appState.isNotchPinned ? "Unpin panel" : "Keep panel open")
                    .accessibilityValue(appState.isNotchPinned ? "Pinned" : "Not pinned")
                    HudIconButton(.app, help: "Open the desktop app") { actions.openWorkspace(false, meetingSection) }
                    }
                    HudIconButton(.chevronDown, help: "Collapse panel", action: actions.collapsePanel)
                        .rotationEffect(.degrees(180))
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                if showsTabs {
                    tabs.frame(height: Hud.Notch.tabRowHeight).padding(.horizontal, Hud.Layout.edge)
                    if appState.updatePhase.isReady, !isRecording {
                        HudButton("Restart to update", lamp: .teal, size: .mini, action: actions.restartToUpdate)
                            .padding(.leading, Hud.Layout.edge)
                    }
                }
            }
            .hudPage(showsTabs ? "tabs" : "")
        }
    }

    private var showsTabs: Bool { appState.presentedMeetingDetail == nil && appState.notchRoute == nil && !isPlain }

    private var isRecording: Bool {
        if case .recording = appState.meetingFlow { return true }
        return false
    }

    private var tabs: some View {
        let all = Array(AppState.PanelTab.allCases)
        return HStack(spacing: 0) {
            ForEach(all) { tab in
                let selected = appState.selectedTab == tab
                Button { appState.selectedTab = tab } label: {
                    HStack(spacing: 7) {
                        HudIcon(tab == .meetings ? .gauge : tab == .recordings ? .people : .queue, size: 16, solid: selected)
                            .foregroundStyle(selected ? Hud.Ink.signal : Hud.Ink.ink2)
                            .modifier(NotchTabGlow(isSelected: selected))
                        Text(tab.bandTitle).font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Hud.Ink.ink1 : Hud.Ink.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Capsule())
                }
                .buttonStyle(NotchTabStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background { NotchTabSelection(index: all.firstIndex(of: appState.selectedTab) ?? 0, count: all.count) }
        .padding(3).background(Color(hud: 0x161719), in: Capsule())
        .background {
            // ⌘1 / ⌘2 / ⌘3 switch surfaces.
            ForEach(AppState.PanelTab.allCases) { tab in
                Button("") { appState.selectedTab = tab }
                    .keyboardShortcut(tab.keyboardShortcut, modifiers: .command)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Panel tabs")
    }
}

/// The mark lights up as setup goes on.
private struct SetupBandMark: View {
    @ObservedObject var model: SetupModel
    var body: some View { HudMarkProgress(lit: model.progress) }
}

/// The band's grid (`1fr 186px 1fr`): two equal sides and the camera housing between
/// them. On a screen without a notch the sides simply share the row.
struct NotchBandRow<Leading: View, Trailing: View>: View {
    @Environment(\.crenelNotchMetrics) private var metrics
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: metrics.hasPhysicalNotch ? metrics.hardware.width : 0, height: 1)
            trailing.frame(maxWidth: .infinity, alignment: .trailing)
        }
        // Brand and tools on the content edge; the icon buttons' 28 pt boxes overhang so
        // the glyph's ink, not its box, ends on the edge.
        .padding(.leading, Hud.Layout.edge)
        .padding(.trailing, Hud.Layout.edge - (28 - 16) / 2 - Hud.Layout.glyphInset)
        .frame(height: max(metrics.topInset, Hud.Notch.bandHeight))
    }
}

extension AppState.PanelTab {
    fileprivate var keyboardShortcut: KeyEquivalent {
        switch self {
        case .meetings: "1"
        case .recordings: "2"
        case .tasks: "3"
        }
    }

    var bandTitle: String {
        switch self {
        case .meetings: String(localized: "Today")
        case .recordings: String(localized: "Meetings")
        case .tasks: String(localized: "Tasks")
        }
    }
}

// MARK: - Tab selection

/// The one selected plate of the rail. It slides to the new tab, stretches on the way and
/// carries an amber edge on the side it is heading to.
private struct NotchTabSelection: View {
    let index: Int
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Slide { var glow = 0.0 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width / CGFloat(max(1, count))
            Capsule().fill(Color(hud: 0x303033))
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color(white: 1, opacity: 0.09), .clear],
                                                               startPoint: .top, endPoint: .center), lineWidth: 1))
                .shadow(color: .black.opacity(0.34), radius: 1.5, y: 1)
                .keyframeAnimator(initialValue: Slide(), trigger: index) { plate, slide in
                    plate
                        .overlay {
                            Capsule().strokeBorder(Hud.Ink.signal.opacity(0.45 * slide.glow), lineWidth: 5).blur(radius: 5)
                                .clipShape(Capsule())
                        }
                } keyframes: { _ in
                    KeyframeTrack(\.glow) {
                        CubicKeyframe(reduceMotion ? 0 : 1, duration: 0.19)
                        CubicKeyframe(0, duration: 0.19)
                    }
                }
                .frame(width: width)
                .offset(x: width * CGFloat(index))
                .animation(reduceMotion ? nil : Hud.Motion.move, value: index)
        }
        .allowsHitTesting(false)
    }
}

/// A tab brightens under the pointer and dims while pressed.
private struct NotchTabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .brightness(configuration.isPressed || hovering ? 0.16 : 0)
                .onHover { hovering = $0 }
                .hudTouch(hovering: hovering, pressed: configuration.isPressed, gives: true)
        }
    }
}

/// The chosen tab's icon flares, then settles into a faint amber light.
private struct NotchTabGlow: ViewModifier {
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .shadow(color: Hud.Ink.signal.opacity(isSelected ? 0.15 : 0), radius: 5)
            .keyframeAnimator(initialValue: 0.0, trigger: isSelected) { icon, flare in
                icon.brightness(0.3 * flare).shadow(color: Hud.Ink.signal.opacity(0.75 * flare), radius: 6)
            } keyframes: { _ in
                MoveKeyframe(isSelected && !reduceMotion ? 1 : 0)
                CubicKeyframe(0, duration: 0.39)
            }
    }
}

// MARK: - Ignition

private struct NotchPanelIgnitesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True for views created while the notch panel is opening from closed. Pass it to
    /// `HudGauge(ignite:)` / `HudVUMeter(ignite:)` so instruments sweep once per open and
    /// not again on a tab change.
    var notchPanelIgnites: Bool {
        get { self[NotchPanelIgnitesKey.self] }
        set { self[NotchPanelIgnitesKey.self] = newValue }
    }
}

enum NotchPanelIgnition {
    /// Views created within this long of the panel opening take part in the ignition.
    static let window: TimeInterval = 0.6

    static func ignites(openedAt: Date?, now: Date = Date(), reduceMotion: Bool) -> Bool {
        guard let openedAt, !reduceMotion else { return false }
        let elapsed = now.timeIntervalSince(openedAt)
        return elapsed >= 0 && elapsed < window
    }
}
