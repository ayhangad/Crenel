import AppKit
import SwiftUI
import XCTest
@testable import Crenel

final class DesktopWorkspaceTests: XCTestCase {
    func testSidebarSumsTheSystemsUpInOneLine() {
        let ready = DesktopSystem(kind: .microphone, glyph: .mic, state: .teal, help: "Microphone", category: .recording)
        let chosen = DesktopSystem(kind: .calendar, glyph: .calendar, state: .off, help: "Calendar is off", category: .calendar, isChosen: true)
        let unset = DesktopSystem(kind: .reminders, glyph: .queue, state: .off, help: "Reminders isn’t connected", category: .tasks)
        let broken = DesktopSystem(kind: .callAudio, glyph: .speaker, state: .red, paren: true, help: "Call audio is off", category: .general)
        XCTAssertEqual(DesktopSystem.summary([ready, chosen]).title, "All set")
        XCTAssertEqual(DesktopSystem.summary([ready, unset]).title, "Reminders isn’t connected")
        XCTAssertEqual(DesktopSystem.summary([ready, unset, broken]).title, "Call audio is off")
        XCTAssertEqual(DesktopSystem.summary([unset, broken, broken]).title, "2 things need you")
    }

    func testMeetingSearchTrimsWhitespaceAndKeepsOrder() {
        let first = meeting("Ürün değerlendirmesi")
        let second = meeting("Tasarım görüşmesi")
        XCTAssertEqual(DesktopMeetingSearch.filter([first, second], query: "  ürün  ").map(\.id), [first.id])
        XCTAssertEqual(DesktopMeetingSearch.filter([first, second], query: "  ").map(\.id), [first.id, second.id])
        XCTAssertTrue(DesktopMeetingSearch.filter([first, second], query: "olmayan").isEmpty)
    }

    @MainActor
    func testWorkspaceIsNotVisibleUntilExplicitlyOpenedAndClosingDoesNotQuit() {
        let delegate = AppDelegate()
        let controller = DesktopWindowController(delegate: delegate)
        XCTAssertFalse(controller.window?.isVisible ?? true)
        XCTAssertFalse(controller.navigation.isVisible)
        XCTAssertEqual(controller.navigation.section, .today)
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
        XCTAssertEqual(controller.window?.contentMinSize.width, 1_030)
        XCTAssertEqual(controller.window?.contentMinSize.height, 680)
        guard let window = controller.window else { return XCTFail("Window missing") }
        XCTAssertEqual(window.contentView?.frame.size, NSSize(width: 1_060, height: 746))
        window.setContentSize(NSSize(width: 1_030, height: 680))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(window.contentView?.frame.size, NSSize(width: 1_030, height: 680))
    }

    @MainActor
    func testDesktopAndEverySettingsCategoryRenderAtMinimumSize() throws {
        let delegate = AppDelegate()
        delegate.appState.replaceStoredMeetings([
            meeting("Ürün stratejisi ve gelecek adımlar"),
            meeting("Tasarım değerlendirmesi"),
            meeting("Haftalık ekip toplantısı")
        ])
        delegate.appState.replaceTasks([
            TaskItem(title: "Teklif dosyasını paylaş", assignee: "Ayşe"),
            TaskItem(title: "Yeni onboarding tasarımını tamamla", status: .inProgress, assignee: "Deniz")
        ])
        let navigation = DesktopNavigation()
        let minimum = CGSize(width: DesktopWindowController.minimumSize.width, height: DesktopWindowController.minimumSize.height)
        for section in DesktopSection.allCases {
            navigation.section = section
            try render(AnyView(DesktopWorkspaceView(delegate: delegate, navigation: navigation)
                .environmentObject(delegate.appState)), name: section.rawValue, size: minimum)
        }
        for category in SettingsCategory.allCases {
            try render(AnyView(SettingsView(initialCategory: category).environmentObject(AppState())),
                name: "settings-\(category.id)", size: CGSize(width: 754, height: 500))
        }
    }

    /// A link to a section works while Settings is open, and leaves it as the window's choice.
    @MainActor
    func testSettingsFollowsTheWindowsCategory() {
        var category = SettingsCategory.data
        let view = SettingsView(category: Binding(get: { category }, set: { category = $0 }))
        XCTAssertEqual(view.category, .data)
        category = .calendar
        XCTAssertEqual(view.category, .calendar)
        view.category = .ai
        XCTAssertEqual(category, .ai)
    }

    /// Popups close on a click beside them and never keep the app from quitting.
    @MainActor
    func testAClickBesideASheetClosesIt() throws {
        let delegate = AppDelegate()
        let navigation = DesktopNavigation()
        var saved: [String] = []
        var controls = CrenelActions()
        controls.tasks.save = { saved.append($0.title) }
        let host = NSHostingView(rootView: DesktopWorkspaceView(delegate: delegate, navigation: navigation)
            .environment(\.crenelActions, controls).environmentObject(delegate.appState))
        host.sizingOptions = []
        // Outside every screen.
        let window = NSWindow(contentRect: CGRect(x: -9_000, y: -9_000, width: 1_060, height: 746), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        func wait(_ done: () -> Bool) {
            let end = Date().addingTimeInterval(4)
            while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        func click(_ target: NSWindow) throws {
            NSApp.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 8, y: 8), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        wait { window.isVisible }

        navigation.searching = true
        wait { window.attachedSheet != nil }
        let search = try XCTUnwrap(window.attachedSheet)
        wait { !search.preventsApplicationTerminationWhenModal }
        XCTAssertFalse(search.preventsApplicationTerminationWhenModal)
        try click(window)
        XCTAssertFalse(navigation.searching)
        wait { window.attachedSheet == nil }
        XCTAssertNil(window.attachedSheet)

        // A changed task is kept, an unchanged one just closes.
        navigation.editingTask = TaskItem(title: "Unchanged")
        wait { window.attachedSheet != nil && window.attachedSheet?.preventsApplicationTerminationWhenModal == false }
        try click(window)
        XCTAssertNil(navigation.editingTask)
        XCTAssertEqual(saved, [])
        wait { window.attachedSheet == nil }
    }

    @MainActor
    private func render(_ view: AnyView, name: String, size: CGSize) throws {
        let host = NSHostingView(rootView: view)
        // The audit owns the viewport; prevent hosting-view ideal sizing from resizing the window.
        host.sizingOptions = []
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)
        XCTAssertLessThanOrEqual(host.fittingSize.width, size.width + 1, "\(name) yatay taşmamalı")
        if FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit") {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let path = root.appending(path: "artifacts/ui-audit/desktop-\(name).png")
            try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: path)
        }
    }

    private func meeting(_ title: String) -> StoredMeeting {
        StoredMeeting(id: UUID(), title: title, startedAt: Date(timeIntervalSince1970: 1789380000),
            endedAt: Date(timeIntervalSince1970: 1789383600), sourceMeeting: nil,
            audioFileName: "fixture.m4a", processingStatus: .completed)
    }
}
