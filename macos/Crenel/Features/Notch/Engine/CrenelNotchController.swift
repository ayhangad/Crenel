import AppKit
import Combine
import SwiftUI

/// Geometry of the notch on the current screen, shared with every notch view.
struct CrenelNotchMetrics: Equatable {
    /// Hardware notch size; width is zero on screens without a notch.
    var hardware: CGSize = CGSize(width: 0, height: 32)
    var hasPhysicalNotch = false

    /// Height of the band the notch shares with the menu bar.
    var topInset: CGFloat { hardware.height }

    /// The space between the two ears: the camera housing, or a small gap on a screen
    /// without a notch (the floating panel).
    var earGap: CGFloat { hasPhysicalNotch ? hardware.width : Hud.Space.x3 }
}

private struct CrenelNotchMetricsKey: EnvironmentKey {
    static let defaultValue = CrenelNotchMetrics()
}

private struct CrenelNotchOpenedAtKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    var crenelNotchMetrics: CrenelNotchMetrics {
        get { self[CrenelNotchMetricsKey.self] }
        set { self[CrenelNotchMetricsKey.self] = newValue }
    }

    /// When the hosting notch last opened its panel from closed; nil outside a live notch.
    var crenelNotchOpenedAt: Date? {
        get { self[CrenelNotchOpenedAtKey.self] }
        set { self[CrenelNotchOpenedAtKey.self] = newValue }
    }
}

/// The three sizes of the notch (`#nwrap`, `#nwrap.peek`, `#nwrap.open`).
enum CrenelNotchSize: Equatable {
    case compact
    case strip
    case open

    /// Outward flare radius where the notch meets the menu bar.
    var topRadius: CGFloat {
        switch self {
        case .compact: Hud.Notch.topRadius.compact
        case .strip: Hud.Notch.topRadius.strip
        case .open: Hud.Notch.topRadius.open
        }
    }

    var bottomRadius: CGFloat {
        switch self {
        case .compact: Hud.Notch.bottomRadius.compact
        case .strip: Hud.Notch.bottomRadius.strip
        case .open: Hud.Notch.bottomRadius.open
        }
    }
}

/// The bottom edge of the closed notch as a fuse: how much is left, and how urgent.
struct CrenelNotchFuse: Equatable {
    enum Tone: Equatable {
        case white
        case amber
        case red
        case teal

        var color: Color {
            switch self {
            case .white: Hud.Ink.ink1
            case .amber: Hud.Ink.signal
            case .red: Hud.Ink.live
            case .teal: Hud.Ink.ok
            }
        }
    }

    var fraction: Double
    var tone: Tone = .white
}

/// Reported by the closed content to the shape that hosts it.
struct CrenelNotchClosedTraits: Equatable {
    /// Ears plus one line with buttons. A strip never opens the panel on hover.
    var isStrip = false
    /// Nothing may be seen: under the camera housing, or off a screen without one. The
    /// pointer still opens the panel from there.
    var isTucked = false
    var fuse: CrenelNotchFuse?
}

struct CrenelNotchClosedTraitsKey: PreferenceKey {
    static let defaultValue = CrenelNotchClosedTraits()

    static func reduce(value: inout CrenelNotchClosedTraits, nextValue: () -> CrenelNotchClosedTraits) {
        let next = nextValue()
        if next != defaultValue { value = next }
    }
}

extension View {
    /// Tells the notch shape what the closed content is: a strip, and its fuse.
    func crenelNotchClosedTraits(_ traits: CrenelNotchClosedTraits) -> some View {
        preference(key: CrenelNotchClosedTraitsKey.self, value: traits)
    }
}

/// A menu opened from the panel is a window of its own and usually hangs past the panel's
/// edge. The panel stays open under it, and for a moment after a choice so its result is
/// seen and the pointer has time to come back.
struct CrenelNotchMenuHold {
    static let grace: TimeInterval = 2
    private var menu: ObjectIdentifier?
    private var releasesAt: Date?

    mutating func began(_ menu: ObjectIdentifier) {
        self.menu = menu
        releasesAt = nil
    }

    mutating func ended(_ menu: ObjectIdentifier, now: Date = Date()) {
        guard self.menu == menu else { return }
        self.menu = nil
        releasesAt = now.addingTimeInterval(Self.grace)
    }

    /// The pointer is back on the panel: from here on hover decides alone.
    mutating func pointerReturned() { releasesAt = nil }

    mutating func reset() { self = Self() }

    func holds(now: Date = Date()) -> Bool {
        menu != nil || releasesAt.map { now < $0 } ?? false
    }
}

@MainActor
final class CrenelNotchModel: ObservableObject {
    enum Presentation: Equatable {
        case hidden
        case compact
        case expanded
    }

    @Published var presentation: Presentation = .hidden
    @Published var metrics = CrenelNotchMetrics()
    /// Bumped to make the compact notch give a small bounce (new information arrived).
    @Published var pulse = 0
    /// The pointer is on the compact notch: it leans in (14×4 pt) before it opens.
    @Published var isApproaching = false
    /// What the closed content last reported: a strip (ears + one line) and a fuse.
    @Published var closedTraits = CrenelNotchClosedTraits()
    /// When the panel last opened from closed. Gauges inside sweep once per open.
    @Published var openedAt: Date?
    /// The notch is being dragged to another place or screen.
    @Published var isDragging = false
}

/// Crenel's notch. One borderless panel at the top of the screen hosts a single shape
/// that morphs between the hardware notch, the closed notch with status, and the open
/// panel. Replaces DynamicNotchKit so shape, motion and hit-testing are ours.
@MainActor
final class CrenelNotchController: ObservableObject {
    /// The pointer is on the notch (or its trigger zone).
    @Published private(set) var isHovering = false
    /// Hover that should open the panel or keep it open. A strip holds buttons, so
    /// hovering it never opens the panel; clicking its ears does.
    @Published private(set) var hoverIntent = false
    /// The closed notch was clicked on its ears.
    var onRequestExpand: (() -> Void)?
    /// The user pressed Escape in an expanded panel (when no text field is active).
    var onRequestCompact: (() -> Void)?
    /// The user started dragging the notch by its top band.
    var onDragBegan: (() -> Void)?
    /// The dragged notch was let go at this point (screen coordinates).
    var onDragEnded: ((CGPoint) -> Void)?

    let model = CrenelNotchModel()
    private var panel: CrenelNotchPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var shapeFrameInWindow: CGRect = .zero
    private var expandedHoverFrame = CGRect.null
    private var lastShapeShrinkAt = Date.distantPast
    private var isPinned = false
    private var menuHold = CrenelNotchMenuHold()
    private var menuObservers: [NSObjectProtocol] = []
    private var hoverPoll: Task<Void, Never>?
    private var mouseMonitors: [Any] = []
    private var screen: NSScreen?
    private var dragMonitor: Any?
    private var globalDragEndMonitor: Any?
    private var keyMonitor: Any?
    private var pressLocation: CGPoint?
    private var lastDragEnd = Date.distantPast
    private var animateNextFrame = false
    /// How far the pointer moves before a press on the notch becomes a drag.
    private static let dragThreshold: CGFloat = 5
    private let expanded: () -> AnyView
    private let compact: () -> AnyView

    /// Maximum panel size. Content smaller than this sizes the shape; the rest of the
    /// window is transparent and lets clicks through.
    static let windowSize = CGSize(width: 860, height: 760)

    init(expanded: @escaping () -> AnyView, compact: @escaping () -> AnyView) {
        self.expanded = expanded
        self.compact = compact
    }

    deinit {
        hoverPoll?.cancel()
        for monitor in mouseMonitors { NSEvent.removeMonitor(monitor) }
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        if let globalDragEndMonitor { NSEvent.removeMonitor(globalDragEndMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        for observer in menuObservers { NotificationCenter.default.removeObserver(observer) }
    }

    func setPinned(_ pinned: Bool) {
        isPinned = pinned
        refreshHoverPolling()
    }

    var availableContentSize: CGSize {
        guard let screen else { return CGSize(width: Hud.Notch.openWidth + 40, height: 560) }
        let frame = windowFrame(on: screen)
        return CGSize(width: frame.width - 48, height: frame.height - model.metrics.topInset - 24)
    }

    // MARK: Presentation

    func expand(on screen: NSScreen) async {
        prepare(on: screen)
        set(.expanded)
    }

    func compact(on screen: NSScreen) async {
        prepare(on: screen)
        set(.compact)
        resignInput()
    }

    func hide() async {
        set(.hidden)
        resignInput()
    }

    /// A small bounce when the closed notch shows something new.
    func pulse() {
        model.pulse &+= 1
    }

    private func set(_ presentation: CrenelNotchModel.Presentation) {
        guard model.presentation != presentation else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if presentation == .expanded { model.openedAt = Date() }
        menuHold.reset()
        withAnimation(reduceMotion ? .linear(duration: 0.01) : Hud.Motion.move) {
            model.presentation = presentation
            if presentation != .compact {
                model.isApproaching = false
                model.closedTraits = CrenelNotchClosedTraits()
            }
        }
        expandedHoverFrame = presentation == .expanded ? shapeFrameInWindow : .null
        refreshHoverPolling()
        updateMouseHandling()
    }

    private func refreshHoverPolling() {
        hoverPoll?.cancel()
        hoverPoll = nil
        guard model.presentation == .expanded, !isPinned else { return }
        hoverPoll = Self.pollExpandedHover { [weak self] in
            guard let self else { return false }
            updateMouseHandling()
            return true
        }
    }

    static func pollExpandedHover(interval: Duration = .milliseconds(100),
                                  sample: @escaping @MainActor () -> Bool) -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { return }
                guard sample() else { return }
            }
        }
    }

    /// Gives keyboard focus back to whatever had it before the task field. `resignKey()`
    /// only posts the notification; the window server keeps the panel key, and the app in
    /// front and the panel then both set the cursor. Ordering the panel out is what really
    /// moves key focus; it comes straight back in the same pass (no animation, no redraw
    /// in between), so nothing is seen.
    private func resignInput() {
        guard let panel, panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        Self.releaseKeyFocus(of: panel)
    }

    static func releaseKeyFocus(of panel: NSWindow) {
        guard panel.isKeyWindow else { return }
        let wasVisible = panel.isVisible
        panel.orderOut(nil)
        if wasVisible { panel.orderFrontRegardless() }
    }

    // MARK: Window

    private func prepare(on screen: NSScreen) {
        let panel = self.panel ?? makePanel()
        let screenChanged = self.screen.map { !$0.isSame(as: screen) } ?? true
        self.screen = screen
        model.metrics = Self.metrics(for: screen)
        let frame = windowFrame(on: screen)
        if screenChanged || panel.frame != frame {
            let animate = animateNextFrame && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            panel.setFrame(frame, display: true, animate: animate)
        }
        animateNextFrame = false
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        startMouseTracking()
    }

    private func windowFrame(on screen: NSScreen) -> CGRect {
        let size = CGSize(
            width: min(Self.windowSize.width, screen.frame.width),
            height: min(Self.windowSize.height, screen.frame.height * 0.85)
        )
        return CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func makePanel() -> CrenelNotchPanel {
        let panel = CrenelNotchPanel()
        let root = CrenelNotchRootView(
            model: model,
            expanded: expanded,
            compact: compact,
            onShapeFrameChange: { [weak self] frame in
                self?.shapeFrameDidChange(frame)
            },
            onClosedTraitsChange: { [weak self] traits in
                guard let self, self.model.closedTraits != traits else { return }
                self.model.closedTraits = traits
                self.updateMouseHandling()
            },
            onRequestExpand: { [weak self] in
                // The mouse-up that ends a drag lands on the ears again; it is not a click.
                guard let self, Date().timeIntervalSince(self.lastDragEnd) > 0.3 else { return }
                self.onRequestExpand?()
            }
        )
        let hostingView = NSHostingView(rootView: AnyView(root))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        self.panel = panel
        self.hostingView = hostingView
        return panel
    }

    static func metrics(for screen: NSScreen) -> CrenelNotchMetrics {
        let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = max(0, screen.frame.width - left.width - right.width)
            let height = max(screen.safeAreaInsets.top, menuBarHeight)
            return CrenelNotchMetrics(hardware: CGSize(width: width, height: height), hasPhysicalNotch: true)
        }
        return CrenelNotchMetrics(hardware: CGSize(width: 0, height: menuBarHeight), hasPhysicalNotch: false)
    }

    // MARK: Hover and hit-testing

    private func startMouseTracking() {
        guard mouseMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouseHandling() }
        }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateMouseHandling() }
            return event
        }) {
            mouseMonitors.append(local)
        }
        dragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.handleDrag(event) }
            return event
        }
        globalDragEndMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseUp, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelDragIfActive() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handleKeyDown(event) ?? event }
        }
        startMenuTracking()
    }

    private func startMenuTracking() {
        func observe(_ name: Notification.Name, _ handle: @escaping @MainActor (ObjectIdentifier) -> Void) {
            menuObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                guard let menu = (note.object as? NSMenu).map({ ObjectIdentifier($0) }) else { return }
                MainActor.assumeIsolated { handle(menu) }
            })
        }
        observe(NSMenu.didBeginTrackingNotification) { [weak self] menu in
            // Menus of the desktop window and the menu bar are not the notch's.
            guard let self, model.presentation == .expanded, pointerIsOnShape else { return }
            menuHold.began(menu)
        }
        observe(NSMenu.didEndTrackingNotification) { [weak self] menu in self?.menuHold.ended(menu) }
    }

    private var pointerIsOnShape: Bool {
        guard let panel else { return false }
        return screenRect(fromWindowRect: shapeFrameInWindow, in: panel).contains(NSEvent.mouseLocation)
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard event.keyCode == 53 else { return event } // Escape
        if model.isDragging {
            cancelDragIfActive()
            return nil
        }
        guard let panel, event.window === panel, model.presentation == .expanded else { return event }
        // Let active text inputs handle Escape themselves (e.g. dismissing suggestions).
        if panel.firstResponder is NSTextView { return event }
        if panel.attachedSheet != nil || !(panel.childWindows?.isEmpty ?? true) { return event }
        // A visible Esc button (Done, Keep, Later…) wins; Esc closes the notch only when
        // nothing on the panel answers it. Recording Stop/Cancel use ⌘. instead of Esc.
        if panel.performKeyEquivalent(with: event) { return nil }
        onRequestCompact?()
        return nil
    }

    private func cancelDragIfActive() {
        pressLocation = nil
        guard model.isDragging else { return }
        lastDragEnd = Date()
        animateNextFrame = true
        model.isDragging = false
        onDragEnded?(NSEvent.mouseLocation)
    }

    // MARK: Dragging to another screen

    /// The notch moves by its top band (the ears, or the header of the open panel): press,
    /// drag past a few points, and it follows the pointer as the closed notch. Let go and
    /// it settles at the top of the screen under the pointer.
    private func handleDrag(_ event: NSEvent) {
        if event.type == .rightMouseDown {
            cancelDragIfActive()
            return
        }
        guard let panel, event.window === panel else { return }
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            pressLocation = grabRect(in: panel).contains(mouse) ? mouse : nil
        case .leftMouseDragged:
            guard let press = pressLocation else { return }
            if !model.isDragging {
                guard hypot(mouse.x - press.x, mouse.y - press.y) >= Self.dragThreshold else { return }
                beginDrag()
            }
            // The top centre of the closed notch stays under the pointer.
            panel.setFrameOrigin(CGPoint(
                x: mouse.x - panel.frame.width / 2,
                y: mouse.y - panel.frame.height + model.metrics.topInset / 2
            ))
        case .leftMouseUp:
            pressLocation = nil
            guard model.isDragging else { return }
            lastDragEnd = Date()
            animateNextFrame = true
            model.isDragging = false
            onDragEnded?(mouse)
        default:
            break
        }
    }

    private func beginDrag() {
        model.isDragging = true
        if isHovering { isHovering = false }
        if hoverIntent { hoverIntent = false }
        model.isApproaching = false
        onDragBegan?()
        set(.compact)
        resignInput()
    }

    private func grabRect(in panel: NSWindow) -> CGRect {
        guard model.presentation != .hidden else { return .null }
        let shape = screenRect(fromWindowRect: shapeFrameInWindow, in: panel)
        let band = max(model.metrics.topInset, 24)
        // Exclude trailing window/pin tool buttons on the open panel so clicks don't drag.
        let trailingExclusion: CGFloat = model.presentation == .expanded ? 80 : 0
        let width = max(0, shape.width - trailingExclusion)
        return CGRect(x: shape.minX, y: shape.maxY - band, width: width, height: band)
    }

    static func expandedHoverBounds(previous: CGRect, current: CGRect) -> CGRect {
        previous.union(current)
    }

    private func shapeFrameDidChange(_ frame: CGRect) {
        let shrank = frame.height + 8 < shapeFrameInWindow.height
        shapeFrameInWindow = frame
        if model.presentation == .expanded {
            if shrank { lastShapeShrinkAt = Date() }
            expandedHoverFrame = Self.expandedHoverBounds(previous: expandedHoverFrame, current: frame)
        }
        updateMouseHandling()
    }

    /// The pointer is checked again now, without waiting for it to move. The hover
    /// controller asks this before it closes the panel.
    func pointerIsStillOnNotch() -> Bool {
        updateMouseHandling()
        return hoverIntent
    }

    /// The window only takes the mouse inside the visible shape; elsewhere clicks fall
    /// through to the apps below. Hover uses a slightly larger zone so the notch opens
    /// when the pointer reaches the camera housing.
    private func updateMouseHandling() {
        guard let panel, !model.isDragging else { return }
        let mouse = NSEvent.mouseLocation
        let shape = screenRect(fromWindowRect: shapeFrameInWindow, in: panel)
        let hasPresentedModal = panel.attachedSheet != nil || (panel.childWindows?.contains(where: \.isVisible) ?? false)
        let insideShape = model.presentation != .hidden && (shape.contains(mouse) || hasPresentedModal)
        // Only on a change: re-setting it on every move makes the window server rebuild
        // the panel's mouse handling and delays SwiftUI's hover inside it.
        if panel.ignoresMouseEvents == insideShape {
            panel.ignoresMouseEvents = !insideShape
        }

        // Once the pointer is back inside the settled shrunk shape, release the old tall hover union
        // so moving below the panel later collapses it cleanly.
        if model.presentation == .expanded,
           !expandedHoverFrame.isNull,
           expandedHoverFrame.height > shapeFrameInWindow.height + 8,
           shape.contains(mouse),
           Date().timeIntervalSince(lastShapeShrinkAt) > 0.6 {
            expandedHoverFrame = shapeFrameInWindow
        }

        let hoverZone: CGRect
        switch model.presentation {
        case .expanded:
            hoverZone = shape.union(screenRect(fromWindowRect: expandedHoverFrame.isNull ? shapeFrameInWindow : expandedHoverFrame, in: panel)).insetBy(dx: -10, dy: -10)
        case .compact:
            hoverZone = shape.union(idleTriggerRect(in: panel)).insetBy(dx: -6, dy: -4)
        case .hidden:
            hoverZone = .null
        }
        let onNotch = hoverZone.contains(mouse)
        if onNotch { menuHold.pointerReturned() }
        let hovering = hasPresentedModal || onNotch || (model.presentation == .expanded && menuHold.holds())
        if hovering != isHovering {
            isHovering = hovering
        }

        let intent = Self.hoverIntent(
            isHovering: hovering,
            presentation: model.presentation,
            isStrip: model.closedTraits.isStrip
        )
        if intent != hoverIntent {
            hoverIntent = intent
        }

        // Approach: the compact notch leans in while the pointer waits on it.
        let approaching = intent && model.presentation == .compact
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if approaching != model.isApproaching {
            withAnimation(Hud.Motion.move) { model.isApproaching = approaching }
        }
    }

    /// Hovering opens the compact notch and keeps the open panel open. A strip stays a
    /// strip: its buttons need the pointer, so only a click on its ears opens the panel.
    static func hoverIntent(
        isHovering: Bool,
        presentation: CrenelNotchModel.Presentation,
        isStrip: Bool
    ) -> Bool {
        guard isHovering else { return false }
        switch presentation {
        case .expanded: return true
        case .compact: return !isStrip
        case .hidden: return false
        }
    }

    /// Where the pointer opens the notch even when nothing is shown: the camera housing,
    /// or a band at the top centre on screens without a notch.
    private func idleTriggerRect(in panel: NSWindow) -> CGRect {
        let metrics = model.metrics
        let width = metrics.hasPhysicalNotch ? metrics.hardware.width : 200
        return CGRect(
            x: panel.frame.midX - width / 2,
            y: panel.frame.maxY - metrics.hardware.height,
            width: width,
            height: metrics.hardware.height
        )
    }

    private func screenRect(fromWindowRect rect: CGRect, in window: NSWindow) -> CGRect {
        CGRect(
            x: window.frame.minX + rect.minX,
            y: window.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}

/// Borderless, non-activating panel above the menu bar on every Space. It can become key
/// so the task field accepts typing without activating Crenel.
final class CrenelNotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: CGRect(origin: .zero, size: CrenelNotchController.windowSize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private extension NSScreen {
    func isSame(as other: NSScreen) -> Bool {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (deviceDescription[key] as? NSNumber) == (other.deviceDescription[key] as? NSNumber)
    }
}

// MARK: - Root view

/// The outline drawn on its own, apart from the content. A page change resets the scroll
/// view without animation in the same moment; inside one tree that would now and then
/// cancel the spring and the edge would jump.
private struct NotchShell: View {
    let outline: CrenelNotchOutline
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        outline.fill(color).transaction(value: outline.animatableData) { transaction in
            transaction.disablesAnimations = false
            transaction.animation = reduceMotion ? nil : Hud.Motion.move
        }
    }
}

/// The notch's outline at the top middle of the whole window; its four numbers move together.
struct CrenelNotchOutline: Shape {
    var width: CGFloat
    var height: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(width, height), .init(topRadius, bottomRadius)) }
        set {
            (width, height) = (newValue.first.first, newValue.first.second)
            (topRadius, bottomRadius) = (newValue.second.first, newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        CrenelNotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
            .path(in: CGRect(x: rect.midX - width / 2, y: rect.minY, width: max(0, width), height: max(0, height)))
    }
}

/// Draws the one notch shape and places the current content inside it. The shape's size
/// follows the content: content appears at its final size and the shape grows around it,
/// clipping, which is what makes the transition read as the notch itself changing shape.
///
/// Three sizes: compact (ears), strip (ears + one line) and open (the panel). Width, height
/// and corners ride the same spring as the content on them (`Hud.Motion.move`), so a row that
/// opens and the edge that makes room for it land together.
struct CrenelNotchRootView: View {
    @ObservedObject var model: CrenelNotchModel
    let expanded: () -> AnyView
    let compact: () -> AnyView
    let onShapeFrameChange: (CGRect) -> Void
    var onClosedTraitsChange: (CrenelNotchClosedTraits) -> Void = { _ in }
    var onRequestExpand: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactSize: CGSize = .zero
    /// Starts at the shortest page: the outline sets off before the first page is measured,
    /// and from here it only ever grows on.
    @State private var expandedSize: CGSize = CGSize(width: Hud.Notch.openWidth, height: 200)
    @State private var closedTraits = CrenelNotchClosedTraits()
    @State private var bounce = false
    @State private var light: NotchLight?
    @State private var signal: NotchLight?
    @State private var surface: NotchSurface?

    var body: some View {
        let metrics = model.metrics
        let notchSize = self.notchSize
        let size = shapeSize(metrics: metrics, notchSize: notchSize)
        let top = notchSize.topRadius
        let bottom = notchSize.bottomRadius

        // The content stands still under the camera and one outline grows over it. It is not
        // laid out inside the outline: it would hang on the moving left edge and come in
        // from the side. The flares sit outside the body, so the outline is wider than its
        // content by one top radius on each side (`#nwrap::before`, `::after`).
        let outline = CrenelNotchOutline(width: size.width + 2 * top, height: size.height, topRadius: top, bottomRadius: bottom)
        Color.clear
                .overlay { NotchShell(outline: outline, color: Color(hud: 0x030303)) }
                .overlay(alignment: .top) {
                    ZStack(alignment: .top) {
                        switch model.presentation {
                        case .expanded:
                            expanded()
                                .fixedSize()
                                .onGeometryChange(for: CGSize.self, of: \.size) { newSize in
                                    // A turn later: a page built for the first time reports its size inside
                                    // its own insertion, which has no animation to give.
                                    DispatchQueue.main.async {
                                        withAnimation(motion(Hud.Motion.move)) { expandedSize = newSize }
                                    }
                                }
                                .onPreferenceChange(NotchSurfaceKey.self) { surfaceDidChange($0) }
                                .transition(.notchPanel(reduceMotion: reduceMotion))
                        case .compact:
                            compact()
                                .fixedSize()
                                .onGeometryChange(for: CGSize.self, of: \.size) { newSize in
                                    guard compactSize != .zero else { compactSize = newSize; return }
                                    withAnimation(motion(Hud.Motion.move)) { compactSize = newSize }
                                }
                                .onPreferenceChange(NotchSurfaceKey.self) { surfaceDidChange($0) }
                                .onPreferenceChange(CrenelNotchClosedTraitsKey.self) { traits in
                                    withAnimation(motion(Hud.Motion.move)) { closedTraits = traits }
                                    onClosedTraitsChange(traits)
                                }
                                // The ears open the panel on click; a strip's buttons sit
                                // below them and keep their own clicks.
                                .overlayPreferenceValue(NotchPassThroughKey.self, alignment: .top) { anchors in
                                    GeometryReader { proxy in
                                    Color.clear
                                        .frame(height: max(metrics.hardware.height, 1))
                                        .contentShape(NotchEarTapShape(height: max(metrics.hardware.height, 1),
                                                                       holes: anchors.map { proxy[$0] }), eoFill: true)
                                        .onTapGesture(perform: onRequestExpand)
                                        .accessibilityElement()
                                        .accessibilityLabel("Open Crenel")
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityAction(.default, onRequestExpand)
                                    }
                                }
                                .transition(.hudFade)
                        case .hidden:
                            EmptyView()
                        }
                    }
                }
                .overlay(alignment: .top) {
                    // A pass of light over what just changed; gone within a second.
                    if let light, !reduceMotion, model.presentation != .hidden {
                        NotchScanView(light: light).padding(.top, 30)
                            .frame(width: size.width + 2 * top, height: size.height)
                    }
                }
                .overlayPreferenceValue(NotchSignalTargetKey.self) { target in
                    if let signal, !reduceMotion, model.presentation != .hidden {
                        GeometryReader { proxy in
                            NotchSignalView(light: signal,
                                            target: model.presentation == .compact ? target.map { proxy[$0] } : nil,
                                            cameraWidth: metrics.hasPhysicalNotch ? metrics.hardware.width : 0)
                        }
                        .frame(width: size.width + 2 * top, height: size.height)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
                .overlay(alignment: .top) {
                    // The bottom edge as a fuse, between the corner radii.
                    if model.presentation == .compact, let fuse = closedTraits.fuse {
                        HudFuse(fraction: fuse.fraction, color: closedTraits.isStrip ? fuse.tone.color : Hud.Ink.earDim)
                            .frame(width: size.width)
                            .frame(height: size.height, alignment: .bottom)
                            .transition(.hudFade)
                    }
                }
                .mask { NotchShell(outline: outline, color: .black) }
                .contentShape(outline)
                .shadow(
                    color: .black.opacity(model.presentation == .expanded || model.isDragging ? 0.55 : 0),
                    radius: 24,
                    y: 10
                )
                .opacity(isTucked || model.presentation == .hidden && !metrics.hasPhysicalNotch ? 0 : 1)
                .scaleEffect(bounce ? 1.04 : 1, anchor: .top)
                .overlay(alignment: .top) {
                    Color.clear.frame(width: size.width + 2 * top, height: size.height)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("notchWindow")) }) { frame in
                            onShapeFrameChange(frame)
                        }
                        .allowsHitTesting(false)
                }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named("notchWindow"))
        .environment(\.crenelNotchMetrics, metrics)
        .environment(\.crenelNotchOpenedAt, model.openedAt)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.presentation) { _, presentation in
            if presentation == .expanded {
                light = NotchLight(tone: surface?.tone == .fault ? .fault : .aqua, duration: 0.74)
            }
            guard presentation != .compact, closedTraits != CrenelNotchClosedTraits() else { return }
            closedTraits = CrenelNotchClosedTraits()
        }
        .onChange(of: model.pulse) { _, _ in
            guard !reduceMotion, model.presentation == .compact else { return }
            withAnimation(Hud.Motion.move) { bounce = true }
            withAnimation(Hud.Motion.move.delay(0.16)) { bounce = false }
        }
    }

    /// The content named a new surface: a strip or a panel page lights up once, a result or
    /// a fault also sends the six lamps to its status lamp. Plain ears stay dark.
    private func surfaceDidChange(_ next: NotchSurface?) {
        let previous = surface
        guard next != previous else { return }
        surface = next
        guard let next, next.id != previous?.id, !reduceMotion else { return }
        let opening = model.presentation == .expanded && previous == nil
        if !opening, model.presentation == .expanded || closedTraits.isStrip {
            light = NotchLight(tone: next.tone, reversed: next.depth < (previous?.depth ?? 0))
        }
        if next.tone.signals { signal = NotchLight(tone: next.tone) }
    }

    private var isTucked: Bool {
        model.presentation == .compact && closedTraits.isTucked && !model.isApproaching && !model.isDragging
    }

    private var notchSize: CrenelNotchSize {
        switch model.presentation {
        case .expanded: .open
        case .compact: closedTraits.isStrip ? .strip : .compact
        case .hidden: .compact
        }
    }

    /// Size of the notch body, without the flares.
    private func shapeSize(metrics: CrenelNotchMetrics, notchSize: CrenelNotchSize) -> CGSize {
        let notch = CGSize(width: max(metrics.hardware.width, metrics.hasPhysicalNotch ? 0 : 120), height: metrics.hardware.height)
        switch model.presentation {
        case .hidden:
            return notch
        case .compact:
            // Without a housing to go under, it leaves through the top edge.
            if isTucked { return CGSize(width: notch.width, height: metrics.hasPhysicalNotch ? notch.height : 0) }
            guard compactSize.width > 0 else { return notch }
            // Approach: the compact notch leans in before it opens. A strip never does.
            let lean = model.isApproaching && notchSize == .compact ? Hud.Notch.lean : .zero
            return CGSize(
                width: max(compactSize.width, metrics.hardware.width) + lean.width,
                height: max(compactSize.height, notch.height) + lean.height
            )
        case .expanded:
            return expandedSize
        }
    }

    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .linear(duration: 0.01) : animation
    }
}

