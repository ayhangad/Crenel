import CoreGraphics
import Foundation
import ScreenCaptureKit

protocol ScreenshotCapturing: Sendable {
    /// Whether macOS already lets Crenel read the screen. Never asks.
    func hasAccess() -> Bool
    /// Asks macOS for Screen Recording access. The first call shows the system prompt; later
    /// calls only answer.
    func requestAccess() -> Bool
    /// One full-resolution image per connected display, without Crenel's own windows.
    func captureDisplays() async throws -> [CGImage]
}

enum ScreenshotCaptureError: Error, Equatable {
    case noDisplays
}

struct ScreenCaptureKitScreenshotter: ScreenshotCapturing {
    func hasAccess() -> Bool { CGPreflightScreenCaptureAccess() }

    func requestAccess() -> Bool { CGRequestScreenCaptureAccess() }

    func captureDisplays() async throws -> [CGImage] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        // The open notch would otherwise sit on top of every screenshot.
        let crenel = content.applications.filter { $0.processID == ownProcess }
        var images: [CGImage] = []
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingApplications: crenel, exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int(filter.contentRect.width * scale)
            configuration.height = Int(filter.contentRect.height * scale)
            configuration.showsCursor = false
            images.append(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration))
        }
        guard !images.isEmpty else { throw ScreenshotCaptureError.noDisplays }
        return images
    }
}
