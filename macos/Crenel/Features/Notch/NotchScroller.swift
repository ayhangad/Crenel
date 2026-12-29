import SwiftUI

/// Where the open panel is scrolled to. The panel's one scroll view reports here, and a
/// page that knows its own lines (the transcript) says where it wants to be. A class, so
/// scrolling never redraws the panel.
@MainActor
final class NotchScroller {
    enum Place: Equatable {
        case offset(CGFloat)
        /// A line at the top, or in the middle of the page.
        case line(UUID, centered: Bool)
    }

    var offset: CGFloat = 0
    /// Lines on screen; what was there last when a page has none.
    var visible: Set<UUID> = []
    /// The transcript's lines in order.
    var lines: [UUID] = []
    /// The line being spoken right now.
    var spoken: UUID?
    var scrollTo: (UUID, UnitPoint) -> Void = { _, _ in }

    private var saved: [String: Place] = [:]

    /// The first line on screen.
    var top: UUID? { lines.first(where: visible.contains) }

    /// The transcript is remembered by its line: its rows are measured as they appear, so
    /// the same distance is another line the next time.
    func leave(_ page: String) {
        saved[page] = Self.isTranscript(page) ? top.map { .line($0, centered: false) } : .offset(offset)
    }

    /// A new page starts at its top; a tab, a summary and a transcript you come back to are
    /// where you left them. The transcript opens on the spoken line while audio plays.
    func enter(_ page: String) -> Place {
        // Back in the lists: the next meeting starts from its top.
        if page.hasPrefix("tab.") { saved = saved.filter { !$0.key.hasPrefix("meeting.") } }
        if Self.isTranscript(page) {
            if let spoken { return .line(spoken, centered: true) }
            if case .line(let line, _)? = saved[page], lines.contains(line) { return .line(line, centered: false) }
            return .offset(0)
        }
        return page.hasPrefix("tab.") || page.hasPrefix("meeting.") ? saved[page] ?? .offset(0) : .offset(0)
    }

    static func transcriptPage(_ meeting: UUID) -> String { "meeting.\(meeting).transcript" }
    private static func isTranscript(_ page: String) -> Bool { page.hasPrefix("meeting.") && page.hasSuffix(".transcript") }
}

extension EnvironmentValues {
    @Entry var notchScroller: NotchScroller?
}
