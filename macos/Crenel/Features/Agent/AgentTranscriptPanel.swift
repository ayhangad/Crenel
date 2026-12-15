import AppKit
import ImageIO
import SwiftUI

/// The meeting's transcript beside the chat, each screenshot under what was being said when
/// it was taken. A click on a screenshot opens it large; "Ask" puts it in the message.
struct AgentTranscriptPanel: View {
    @ObservedObject var model: AgentWorkspaceModel
    let meeting: StoredMeeting
    let folder: URL?
    @State private var transcription: StoredTranscription?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HudIcon(.transcript, size: 13).foregroundStyle(Hud.Ink.ink3)
                Text("Transcript").hudTrimmed(.label)
                Spacer(minLength: 0)
                if let count = meeting.screenshots?.count, count > 0 {
                    HudIcon(.screenshot, size: 12).foregroundStyle(Hud.Ink.ink3)
                    Text(verbatim: "\(count)").hud(.micro, Hud.Ink.ink3)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 52)
            Rectangle().fill(Hud.Layer.ring).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let transcription {
                        rows(transcription.transcript)
                    } else if loaded {
                        Text("No transcript").hud(.meta, Hud.Ink.ink3)
                    } else {
                        HudSpinner()
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.automatic)
        }
        .task(id: meeting.id) {
            loaded = false
            transcription = await model.transcription(of: meeting.id)
            loaded = true
        }
    }

    @ViewBuilder
    private func rows(_ transcript: Transcript) -> some View {
        let shots = meeting.screenshots ?? []
        if transcript.segments.isEmpty {
            Text(verbatim: transcript.text).hud(.read, Hud.Ink.ink2).textSelection(.enabled)
            ForEach(Array(shots.enumerated()), id: \.offset) { _, shot in screenshot(shot) }
        } else {
            let placed = MeetingMarkdownFormatter.placement(of: shots, in: transcript.segments)
            let selectable = TranscriptPresentationPolicy.allowsInlineTextSelection(segmentCount: transcript.segments.count)
            ForEach(Array(transcript.segments.enumerated()), id: \.element.id) { index, segment in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(verbatim: DesktopFormat.speakerName(segment)).hud(.label, Hud.Ink.ink2).lineLimit(1)
                        Text(verbatim: TranscriptTextFormatter.timestamp(segment.startTime)).hud(.micro, Hud.Ink.ink4)
                    }
                    segmentBodyText(segment.text.trimmingCharacters(in: .whitespacesAndNewlines), selectable: selectable)
                    ForEach(Array((placed[index] ?? []).enumerated()), id: \.offset) { _, shot in
                        screenshot(shot).padding(.top, 4)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func segmentBodyText(_ text: String, selectable: Bool) -> some View {
        let base = Text(verbatim: text)
            .font(Hud.font(12.5, .regular))
            .foregroundStyle(Hud.Ink.ink2)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
        if selectable {
            base.textSelection(.enabled)
        } else {
            base
        }
    }

    @ViewBuilder
    private func screenshot(_ shot: MeetingScreenshot) -> some View {
        ForEach(shot.fileNames, id: \.self) { name in
            if let folder {
                let url = folder.appending(path: MeetingScreenshotStore.folderName).appending(path: name)
                AgentScreenshotThumbnail(url: url, caption: "Screenshot · \(TranscriptTextFormatter.timestamp(shot.offset))",
                                         onOpen: { model.preview = url },
                                         onAsk: { model.askAbout(screenshot: name, at: shot.offset) })
            }
        }
    }
}

/// A screenshot thumbnail: hover lifts it and shows "Ask"; click opens it large.
struct AgentScreenshotThumbnail: View {
    let url: URL
    var caption: String?
    var maxHeight: CGFloat = 150
    let onOpen: () -> Void
    var onAsk: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: NSImage?
    @State private var hovering = false

    init(url: URL, caption: String? = nil, maxHeight: CGFloat = 150, onOpen: @escaping () -> Void, onAsk: (() -> Void)? = nil) {
        self.url = url
        self.caption = caption
        self.maxHeight = maxHeight
        self.onOpen = onOpen
        self.onAsk = onAsk
        // Already read once: draw it at once, no placeholder flash while scrolling.
        _image = State(initialValue: AgentImageCache.cached(url))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Button(action: onOpen) {
                    Group {
                        if let image {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        } else {
                            RoundedRectangle(cornerRadius: 8).fill(Color(white: 1, opacity: 0.04))
                                .aspectRatio(16 / 10, contentMode: .fit)
                        }
                    }
                    .frame(maxHeight: maxHeight, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(white: 1, opacity: hovering ? 0.18 : 0.07)))
                    .shadow(color: .black.opacity(hovering ? 0.5 : 0), radius: 10, y: 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open large")
                if hovering, let onAsk {
                    Button(action: onAsk) {
                        HStack(spacing: 5) {
                            HudIcon(.agent, size: 11)
                            Text("Ask").hud(.micro, Hud.Ink.onKey)
                        }
                        .foregroundStyle(Hud.Ink.onKey)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Hud.Ink.ink1))
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help("Ask about this screenshot")
                    .transition(.opacity)
                }
            }
            if let caption {
                Text(verbatim: caption).hud(.micro, Hud.Ink.ink4)
            }
        }
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
        .task(id: url) { if image == nil { image = await AgentImageCache.thumbnail(url) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: caption ?? "Screenshot"))
        .accessibilityActions {
            Button("Open large", action: onOpen)
            if let onAsk {
                Button("Ask about this screenshot", action: onAsk)
            }
        }
    }
}

/// A screenshot filling its frame (cropped), drawn from the cache at once when it can be.
struct AgentThumbnailImage: View {
    let url: URL
    @State private var image: NSImage?

    init(url: URL) {
        self.url = url
        _image = State(initialValue: AgentImageCache.cached(url))
    }

    var body: some View {
        ZStack {
            Color(white: 1, opacity: 0.04)
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            }
        }
        .clipped()
        .task(id: url) { if image == nil { image = await AgentImageCache.thumbnail(url) } }
    }
}

/// An attached screenshot in the message box, with its remove button.
struct AgentAttachmentTile: View {
    let url: URL
    let onOpen: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                AgentThumbnailImage(url: url)
                    .frame(width: 84, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(white: 1, opacity: 0.1)))
            }
            .buttonStyle(.plain)
            Button(action: onRemove) {
                HudIcon(.close, size: 8).foregroundStyle(Hud.Ink.onKey)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Hud.Ink.ink1))
            }
            .buttonStyle(.plain)
            .offset(x: 6, y: -6)
            .opacity(hovering ? 1 : 0.85)
            .help("Remove")
        }
        .onHover { hovering = $0 }
        .padding(.top, 6)
        .padding(.trailing, 6)
    }
}

/// Downscaled screenshots, read off the main thread and kept while the app runs.
enum AgentImageCache {
    static func screenshotURL(_ name: String, in folder: URL) -> URL {
        folder.appending(path: MeetingScreenshotStore.folderName).appending(path: name)
    }

    private static let cache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()
    private static let largeCache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 12
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    static func cached(_ url: URL, large: Bool = false) -> NSImage? {
        (large ? largeCache : cache).object(forKey: url as NSURL)
    }

    static func thumbnail(_ url: URL, maxPixels: Int = 900) async -> NSImage? {
        let cache = maxPixels > 900 ? largeCache : cache
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                      kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

/// A screenshot over the whole window. Click or esc closes it.
struct AgentImagePreview: View {
    let url: URL
    let onClose: () -> Void
    @State private var image: NSImage?

    init(url: URL, onClose: @escaping () -> Void) {
        self.url = url
        self.onClose = onClose
        _image = State(initialValue: AgentImageCache.cached(url, large: true) ?? AgentImageCache.cached(url))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 14) {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Hud.Layer.ring))
                        .shadow(color: .black.opacity(0.6), radius: 30, y: 10)
                } else {
                    HudSpinner()
                }
                HStack(spacing: 8) {
                    Text(verbatim: url.lastPathComponent).hud(.micro, Hud.Ink.ink3)
                    Spacer(minLength: 0)
                    HudButton("Show in Finder", size: .small) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    HudButton("Close", key: "esc", size: .small, action: onClose)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(48)
        }
        .task(id: url) {
            if let large = await AgentImageCache.thumbnail(url, maxPixels: 3_200) { image = large }
        }
    }
}
