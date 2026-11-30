import AppKit
import SwiftUI
import XCTest
@testable import Crenel

/// Renders the Agent window with a real conversation. PNGs are written only when
/// `/tmp/CrenelExportUIAudit` exists.
@MainActor
final class AgentWindowGalleryTests: XCTestCase {
    func testAgentWindowGallery() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "AgentGallery-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let meetings = root.appending(path: "Meetings")
        let start = Date().addingTimeInterval(-3_600)
        let stored = [
            StoredMeeting(id: UUID(), title: "Design review", startedAt: start, endedAt: start.addingTimeInterval(2_892),
                          sourceMeeting: nil, audioFileName: "a.m4a", processingStatus: .completed,
                          screenshots: [MeetingScreenshot(offset: 12, takenAt: start, fileNames: ["001.png"])]),
            StoredMeeting(id: UUID(), title: "Weekly sync", startedAt: start.addingTimeInterval(-86_400),
                          endedAt: start.addingTimeInterval(-84_000), sourceMeeting: nil, audioFileName: "b.m4a",
                          processingStatus: .completed)
        ]
        for meeting in stored {
            try FileManager.default.createDirectory(at: meetings.appending(path: meeting.id.uuidString), withIntermediateDirectories: true)
        }
        let appState = AppState()
        appState.replaceStoredMeetings(stored)
        let model = AgentWorkspaceModel(AgentWorkspaceModel.Dependencies(
            store: AgentChatStore(meetingsDirectory: { meetings }),
            runner: GalleryRunner(),
            meetingFolder: { meetings.appending(path: $0.uuidString) },
            loadPreferences: { AgentPreferences(provider: .claudeCode) },
            locate: { URL(filePath: "/usr/bin/\($0.rawValue)") },
            codexModels: { [AgentModelOption(id: "gpt-6.2-sol", title: "GPT-6.2-Sol")] }
        ))
        await model.open(meeting: stored[0].id)
        for _ in 0..<100 where !model.running.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let chatID = try XCTUnwrap(model.selectedChatID)
        model.drafts[chatID] = "List the decisions with owners"
        model.send(in: chatID)
        for _ in 0..<100 where !model.running.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.drafts[chatID] = "And what was on the chart?"

        try export(AgentWorkspaceView(model: model).environmentObject(appState), "agent-window")
    }

    private func export(_ view: some View, _ name: String) throws {
        let size = CGSize(width: 1_180, height: 780)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        let exporting = FileManager.default.fileExists(atPath: "/tmp/CrenelExportUIAudit")
        for _ in 0..<(exporting ? 20 : 2) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard exporting else { return }
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "artifacts/ui-audit/agent/\(name).png")
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: path)
    }
}

private struct GalleryRunner: AgentChatRunning {
    func run(_ turn: AgentChatTurn, executable: URL) -> AsyncStream<AgentChatEvent> {
        AsyncStream { continuation in
            if !turn.resumes {
                continuation.yield(.session("s"))
                continuation.yield(.step("Read meeting.md"))
                continuation.yield(.step("Read 001-00-12.png"))
                continuation.yield(.text("I read the transcript and the screenshot of the roadmap chart.\n\nWhat would you like to do with this meeting?"))
            } else {
                continuation.yield(.step("Searched the meeting’s files"))
                continuation.yield(.text("""
                ## Decisions

                1. **Ship the redesign on Friday**: owner *Ece*.
                2. Keep the old onboarding for one more week: owner *Deniz*.

                ### Open questions
                - Who writes the release notes?
                - Does the chart's Q3 target still hold? `Q3 = 40k`
                """))
            }
            continuation.finish()
        }
    }
}
