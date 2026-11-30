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
        // A real screenshot file for the transcript panel and the chat.
        let shots = meetings.appending(path: stored[0].id.uuidString).appending(path: "screenshots")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try Self.chart().write(to: shots.appending(path: "001.png"))
        let transcript = Transcript(text: "", languageCode: "en", segments: [
            TranscriptSegment(speakerID: "speaker_0", speakerName: "Ece", startTime: 2, endTime: 10,
                              text: "Let's look at where we are on the roadmap before we decide anything."),
            TranscriptSegment(speakerID: "speaker_1", speakerName: "Deniz", startTime: 10, endTime: 40,
                              text: "Here is the chart. Q3 is the big jump, forty thousand active users."),
            TranscriptSegment(speakerID: "speaker_0", speakerName: "Ece", startTime: 40, endTime: 70,
                              text: "Then we ship the redesign on Friday and keep the old onboarding one more week.")
        ])
        let appState = AppState()
        appState.replaceStoredMeetings(stored)
        let model = AgentWorkspaceModel(AgentWorkspaceModel.Dependencies(
            store: AgentChatStore(meetingsDirectory: { meetings }),
            runner: GalleryRunner(),
            meetingFolder: { meetings.appending(path: $0.uuidString) },
            loadPreferences: { AgentPreferences(provider: .claudeCode) },
            locate: { URL(filePath: "/usr/bin/\($0.rawValue)") },
            codexModels: { [AgentModelOption(id: "gpt-6.2-sol", title: "GPT-6.2-Sol")] },
            loadTranscription: { _ in StoredTranscription(transcript: transcript) }
        ))
        await model.open(meeting: stored[0].id)
        for _ in 0..<100 where !model.running.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let chatID = try XCTUnwrap(model.selectedChatID)
        model.drafts[chatID] = "What does this chart say about Q3?"
        model.attach("001.png", to: chatID)
        model.send(in: chatID)
        for _ in 0..<100 where !model.running.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.drafts[chatID] = "Draft a follow-up email"

        // Loads off the main thread; the render must not race it.
        let thumbnail = await AgentImageCache.thumbnail(shots.appending(path: "001.png"))
        XCTAssertNotNil(thumbnail, "screenshots load as thumbnails")
        _ = await AgentImageCache.thumbnail(shots.appending(path: "001.png"), maxPixels: 3_200)
        try export(AgentWorkspaceView(model: model).environmentObject(appState), "agent-window")
        try export(AgentModelMenu(tools: [.claudeCode, .codex], tool: .claudeCode, canChangeTool: true,
                                  models: AgentModelCatalog.claude, selected: "sonnet", onModel: { _ in })
                    .fixedSize(), "agent-model-menu", size: CGSize(width: 300, height: 330))
        try export(AgentModelMenu(tools: [.claudeCode, .codex], tool: .codex, canChangeTool: false,
                                  models: [AgentModelOption(id: "gpt-6.2-sol", title: "GPT-6.2-Sol", detail: "Fast, go-to model for coding and everyday work."),
                                           AgentModelOption(id: "gpt-6.2-astra", title: "GPT-6.2-Astra", detail: "Our most capable model for complex coding and professional work.")],
                                  selected: "gpt-6.2-sol", onModel: { _ in })
                    .fixedSize(), "agent-model-menu-codex", size: CGSize(width: 300, height: 240))
        model.preview = shots.appending(path: "001.png")
        try export(AgentWorkspaceView(model: model).environmentObject(appState), "agent-preview")
    }

    /// A small bar chart, as a stand-in screenshot.
    private static func chart() throws -> Data {
        let size = NSSize(width: 1_280, height: 800)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor(white: 0.96, alpha: 1).setFill(); rect.fill()
            NSColor(white: 0.2, alpha: 1).setFill()
            NSString(string: "Active users by quarter").draw(at: NSPoint(x: 80, y: 700),
                withAttributes: [.font: NSFont.systemFont(ofSize: 44, weight: .semibold)])
            for (index, height) in [180.0, 260, 330, 560].enumerated() {
                (index == 3 ? NSColor.systemOrange : NSColor.systemBlue).setFill()
                NSBezierPath(roundedRect: NSRect(x: 140 + Double(index) * 260, y: 100, width: 170, height: height),
                             xRadius: 10, yRadius: 10).fill()
            }
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        return try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }

    private func export(_ view: some View, _ name: String, size: CGSize = CGSize(width: 1_320, height: 800)) throws {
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
                continuation.yield(.text("I read the transcript and the roadmap chart from 00:12.\n\nWhat would you like to do with this meeting?"))
            } else {
                continuation.yield(.step("Read 001.png"))
                continuation.yield(.text("""
                The chart in screenshots/001.png shows Q3 as the big jump.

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
