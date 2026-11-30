import AppKit
import SwiftUI

/// Renders an agent's Markdown answer: headings, lists, quotes, code blocks, inline styles,
/// and images from the meeting's folder (`![…](screenshots/…png)`).
struct AgentMarkdownView: View {
    let text: String
    /// Relative image paths resolve against this folder.
    var folder: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(AgentMarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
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
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Hud.Ink.ink1)
                    .padding(12)
            }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 1, opacity: 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Hud.Layer.ring))
        case .image(let alt, let path):
            if let image = image(at: path) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 480, maxHeight: 300, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Hud.Layer.ring))
                    if !alt.isEmpty { Text(verbatim: alt).hud(.micro, Hud.Ink.ink3) }
                }
            } else {
                inline("![\(alt)](\(path))").font(Hud.font(13.5, .regular)).foregroundStyle(Hud.Ink.ink2)
            }
        case .rule:
            Rectangle().fill(Hud.Layer.ring).frame(height: 1)
        }
    }

    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return Text(attributed)
        }
        return Text(verbatim: text)
    }

    private func image(at path: String) -> NSImage? {
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else if let folder, !path.contains("://"), !path.contains("..") {
            url = folder.appending(path: path)
        } else {
            return nil
        }
        // Only files of this meeting.
        guard let folder, url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path) else { return nil }
        return NSImage(contentsOf: url)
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
