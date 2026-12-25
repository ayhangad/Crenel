import AppKit
import SwiftUI
import XCTest
@testable import Crenel

/// One spring, one fade, one touch (`Hud.Motion`), and nothing that comes in from a side.
@MainActor
final class MotionTests: XCTestCase {
    /// Lights, gauges and audio levels keep their own time; everything else uses the tokens.
    func testNoViewBringsItsOwnCurve() throws {
        let own: [String: [String]] = [
            "HudTokens.swift": ["static let", ".animation(Hud"],
            "TodaySurface.swift": ["lit = true"], "MeetingDetailSections.swift": ["lit = true"],
            "HudLamps.swift": ["flash = "], "HudInstruments.swift": ["value: fraction"],
            "HudComponents.swift": ["value: levels"], "CrenelComponents.swift": ["value: level)"],
            "CrenelCompactView.swift": ["} animation: { _ in .easeInOut"]
        ]
        let curve = try Regex(#"\.(easeOut|easeIn|easeInOut|smooth|snappy|bouncy|linear|spring|interpolatingSpring|timingCurve)\((duration|response|bounce|[0-9])|\.move\(edge|\.slide\b|\.transition\(\.(opacity|scale|offset|push)"#)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Crenel")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var found: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                guard line.contains(curve), !line.contains(".linear(duration: 0.01)"),
                      !(own[file.lastPathComponent] ?? []).contains(where: line.contains) else { continue }
                found.append("\(file.lastPathComponent):\(number + 1) \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(found, [], "use Hud.Motion.move, .hudFade, hudPage or hudTouch")
    }

    /// The whole notch as the window server draws it: a change starts at once, goes one way,
    /// stays centred under the camera and is over in half a second.
    func testTheNotchMovesOnOneSpring() throws {
        let state = AppState()
        state.updateNotchPanelAvailableSize(CGSize(width: 1512, height: 940))
        state.updateCalendarAccessState(.authorized)
        state.replaceTasks((1...4).map { TaskItem(title: "Task number \($0)", createdAt: Date()) })
        let model = CrenelNotchModel()
        let root = CrenelNotchRootView(model: model, expanded: { AnyView(NotchPanelView().environmentObject(state)) },
                                       compact: { AnyView(Color.black.frame(width: 260, height: 32)) },
                                       onShapeFrameChange: { _ in })
        let host = NSHostingView(rootView: root.frame(width: 560, height: 520).background(Color(red: 0.2, green: 0.4, blue: 1)))
        // Outside every screen.
        let window = NSWindow(contentRect: .init(x: -9_000, y: -9_000, width: 560, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        withoutAnimation { model.presentation = .compact }
        settle(0.8)

        func film(_ name: String, _ change: () -> Void) throws {
            let before = (0..<10).lazy.compactMap { _ in Self.picture(of: window).map(Self.shape(in:)) }.first(where: Self.isWhole) ?? .zero
            let start = Date()
            change()
            var frames: [(time: Double, image: CGImage)] = []
            while Date().timeIntervalSince(start) < 0.9 {
                settle(0.012)
                if let image = Self.picture(of: window) { frames.append((Date().timeIntervalSince(start), image)) }
            }
            try XCTSkipIf(frames.isEmpty, "no window picture on this Mac")
            // Some pictures come out torn: a bar over the window's edge, or nothing at all.
            let pairs = frames.map { ($0, Self.shape(in: $0.image)) }.filter { Self.isWhole($1) }
            frames = pairs.map(\.0)
            let shapes = pairs.map(\.1)
            XCTAssertGreaterThan(shapes.count, 15, name)
            if FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit") {
                print("FILM", name, zip(frames, shapes).map { "\(Int($0.time * 1000)):\(Int($1.minX))-\(Int($1.maxX))x\(Int($1.height))" }.joined(separator: " "))
                for (step, frame) in frames.prefix(32).enumerated() { try export(NSBitmapImageRep(cgImage: frame.image), String(format: "%@-%02d", name, step)) }
            }
            let last = try XCTUnwrap(shapes.last), first = before
            for shape in shapes { XCTAssertEqual(shape.midX, last.midX, accuracy: 4, "\(name) leaves the camera") }
            for side in [\CGRect.height, \CGRect.width] where abs(last[keyPath: side] - first[keyPath: side]) > 8 {
                let sizes = shapes.map { $0[keyPath: side] }, way = last[keyPath: side] - first[keyPath: side]
                let back = zip(sizes, sizes.dropFirst()).map { $1 - $0 }.filter { $0 * way < 0 }.map(abs).reduce(0, +)
                XCTAssertLessThan(back, max(4, abs(way) * 0.04), "\(name) turns back")
                let landed = zip(frames, sizes).first { abs($1 - last[keyPath: side]) < 3 }?.0.time ?? 9
                let set = zip(frames, sizes).first { abs($1 - first[keyPath: side]) > 1 }?.0.time ?? 0
                XCTAssertLessThan(landed - set, 0.7, "\(name) is slow")
                XCTAssertGreaterThan(sizes.filter { min(abs($0 - last[keyPath: side]), abs($0 - first[keyPath: side])) > 3 }.count, 2, "\(name) jumps")
            }
        }
        try film("open") { withAnimation(Hud.Motion.move) { model.presentation = .expanded } }
        try film("tab") { state.selectedTab = .tasks }
        try film("tab2") { state.selectedTab = .meetings }
        try film("tab3") { state.selectedTab = .tasks }
        try film("page") { state.notchRoute = .task(state.tasks[0].id) }
        try film("back") { state.notchRoute = nil }
        try film("close") { withAnimation(Hud.Motion.move) { model.presentation = .compact } }
    }

    /// Window pages and settings sections cross-fade: the pictures in between are neither page.
    func testWindowPagesCrossFade() throws {
        let delegate = AppDelegate()
        let navigation = DesktopNavigation()
        let host = NSHostingView(rootView: DesktopWorkspaceView(delegate: delegate, navigation: navigation).environmentObject(delegate.appState))
        host.sizingOptions = []
        let window = NSWindow(contentRect: .init(x: -9_000, y: -9_000, width: 1_060, height: 746), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        settle(0.8)
        for (name, change) in [("window-tasks", { navigation.section = .tasks }), ("window-settings", { navigation.section = .settings }),
                               ("window-data", { navigation.settingsCategory = .data })] as [(String, () -> Void)] {
            let start = Date()
            change()
            var frames: [(time: Double, image: CGImage)] = []
            while Date().timeIntervalSince(start) < 0.7 {
                settle(0.012)
                if let image = Self.picture(of: window) { frames.append((Date().timeIntervalSince(start), image)) }
            }
            try XCTSkipIf(frames.isEmpty, "no window picture on this Mac")
            let last = try XCTUnwrap(frames.last?.image.dataProvider?.data as Data?)
            let between = frames.filter { ($0.image.dataProvider?.data as Data?) != last }
            XCTAssertGreaterThan(between.count, 2, "\(name) jumps")
            XCTAssertLessThan(between.last?.time ?? 0, 0.65, "\(name) is slow")
            if FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit") {
                for (step, frame) in frames.prefix(14).enumerated() { try export(NSBitmapImageRep(cgImage: frame.image), String(format: "%@-%02d-%03dms", name, step, Int(frame.time * 1000))) }
            }
        }
    }

    func testTheEarSaysHowLongIsLeft() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        func text(_ minutes: Double) -> String {
            NotchClosedText.timeLeft(until: now.addingTimeInterval(minutes * 60), now: now).map { "\($0.value) \($0.unit)" }.joined(separator: " ")
        }
        XCTAssertEqual([4.2, 60, 185, 1_439.5, 1_440, 3_100].map(text), ["05 min", "1 h", "3 h 05 min", "1 d", "1 d", "2 d 4 h"])
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    private typealias WindowPicture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let windowPicture: WindowPicture? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        .map { unsafeBitCast($0, to: WindowPicture.self) }

    /// This test's own window, as composited.
    private static func picture(of window: NSWindow) -> CGImage? {
        windowPicture?(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 4))?.takeRetainedValue()
    }

    private static func isWhole(_ shape: CGRect) -> Bool { shape.minX > 4 && shape.maxX < 556 && shape.height > 0 && shape.height < 500 }

    /// Where the blue backdrop is covered, in points.
    private static func shape(in image: CGImage) -> CGRect {
        let width = 560, height = 520
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func covered(_ x: Int, _ y: Int) -> Bool { pixels[(y * width + x) * 4 + 2] < 90 }
        // The shape's middle, below its flares, and the camera's column.
        let row = 16, columns = (0..<width).filter { covered($0, row) }
        let rows = (0..<height).filter { covered(width / 2, $0) }
        guard let left = columns.first, let right = columns.last, let bottom = rows.last else { return .zero }
        return CGRect(x: left, y: 0, width: right - left + 1, height: bottom + 1)
    }

    private func settle(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func export(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "artifacts/ui-audit/motion")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }
}
