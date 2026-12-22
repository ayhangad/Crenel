import AppKit
import SwiftUI

/// Renders an agent's Markdown answer: headings, lists, quotes, code blocks, inline styles,
/// and images from the meeting's folder (`![…](screenshots/…png)`).
struct AgentMarkdownView: View {
    let text: String
    /// Relative image paths resolve against this folder.
    var folder: URL?
    var onOpenImage: (URL) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(AgentMarkdownBlock.cachedParse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: AgentMarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            inline(text).font(Hud.font(level <= 1 ? 17 : (level == 2 ? 15 : 13.5), .semibold))
                .foregroundStyle(Hud.Ink.ink1)
                .padding(.top, 4)
        case .paragraph(let text):
            inline(text).font(Hud.font(13.5, .regular)).foregroundStyle(Hud.Ink.ink1)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        case .item(let marker, let text, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: marker).font(Hud.font(13.5, .medium)).foregroundStyle(Hud.Ink.ink3)
                    .frame(minWidth: 14, alignment: .trailing)
                inline(text).font(Hud.font(13.5, .regular)).foregroundStyle(Hud.Ink.ink1)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 18)
        case .quote(let text):
            HStack(spacing: 10) {
                Capsule().fill(Hud.Ink.ink4).frame(width: 2)
                inline(text).font(Hud.font(13.5, .regular)).foregroundStyle(Hud.Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .code(let code):
            ZStack(alignment: .topTrailing) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(verbatim: code)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Hud.Ink.ink1)
                        .padding(12)
                        .padding(.trailing, 28)
                }
                AgentCopyChip(text: code, label: "Copy code")
                    .padding(6)
            }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 1, opacity: 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Hud.Layer.ring))
        case .image(let alt, let path):
            if let url = imageURL(at: path) {
                AgentScreenshotThumbnail(url: url, caption: alt.isEmpty ? nil : alt, maxHeight: 220,
                                         onOpen: { onOpenImage(url) })
                    .frame(maxWidth: 360, alignment: .leading)
            } else {
                inline("![\(alt)](\(path))").font(Hud.font(13.5, .regular)).foregroundStyle(Hud.Ink.ink2)
            }
        case .rule:
            Rectangle().fill(Hud.Layer.ring).frame(height: 1)
        }
    }

    private func inline(_ text: String) -> Text {
        if let attributed = AgentMarkdownBlock.cachedInline(text) {
            return Text(attributed)
        }
        return Text(verbatim: text)
    }

    private func imageURL(at path: String) -> URL? {
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else if let folder, !path.contains("://"), !path.contains("..") {
            url = folder.appending(path: path)
        } else {
            return nil
        }
        // Only files of this meeting.
        guard let folder, url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}

enum AgentMarkdownBlock: Equatable {
    case heading(Int, String)
    case paragraph(String)
    /// Marker ("•", "1."), text, nesting depth.
    case item(String, String, Int)
    case quote(String)
    case code(String)
    case image(alt: String, path: String)
    case rule

    @MainActor private static var blockCache: [String: [AgentMarkdownBlock]] = [:]
    @MainActor private static var inlineCache: [String: AttributedString] = [:]

    @MainActor
    static func cachedParse(_ markdown: String) -> [AgentMarkdownBlock] {
        if let cached = blockCache[markdown] { return cached }
        let parsed = parse(markdown)
        if blockCache.count >= 256 { blockCache.removeAll(keepingCapacity: true) }
        blockCache[markdown] = parsed
        return parsed
    }

    @MainActor
    static func cachedInline(_ text: String) -> AttributedString? {
        if let cached = inlineCache[text] { return cached }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let attributed = try? AttributedString(markdown: text, options: options) else { return nil }
        if inlineCache.count >= 1024 { inlineCache.removeAll(keepingCapacity: true) }
        inlineCache[text] = attributed
        return attributed
    }

    static func parse(_ markdown: String) -> [AgentMarkdownBlock] {
        var blocks: [AgentMarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flush() {
            let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph.removeAll()
        }

        for raw in markdown.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }

            if let heading = line.firstMatch(of: /^(#{1,6})\s+(.+)$/) {
                flush(); blocks.append(.heading(heading.1.count, String(heading.2))); continue
            }
            if line == "---" || line == "***" || line == "___" { flush(); blocks.append(.rule); continue }
            if let image = line.firstMatch(of: /^!\[([^\]]*)\]\(([^)\s]+)\)$/) {
                flush(); blocks.append(.image(alt: String(image.1), path: String(image.2))); continue
            }
            let depth = (raw.prefix { $0 == " " }.count) / 2
            if let bullet = line.firstMatch(of: /^[-*+]\s+(.+)$/) {
                flush(); blocks.append(.item("•", String(bullet.1), depth)); continue
            }
            if let numbered = line.firstMatch(of: /^(\d+[.)])\s+(.+)$/) {
                flush(); blocks.append(.item(String(numbered.1), String(numbered.2), depth)); continue
            }
            if let quote = line.firstMatch(of: /^>\s?(.*)$/) {
                flush(); blocks.append(.quote(String(quote.1))); continue
            }
            paragraph.append(line)
        }
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        flush()
        return blocks
    }
}

struct AgentCopyChip: View {
    let text: String
    var label: String = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                copied = false
            }
        } label: {
            HudIcon(copied ? .check : .copy, size: 12)
                .foregroundStyle(copied ? Hud.Ink.ok : Hud.Ink.ink3)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(white: 1, opacity: 0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(copied ? "Copied" : label)
        .accessibilityLabel(copied ? "Copied" : label)
    }
}
