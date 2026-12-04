import AppKit
import AVKit
import InkdownCore
import PDFKit
import SwiftUI
import WebKit

// MARK: - Embedded notes

/// A lightweight excerpt of a note referenced with `![[Note#Heading]]`.
struct EmbeddedNotePreview: Equatable {
    var id: UUID
    var title: String
    var folder: String
    var excerpt: String
}

// MARK: - Web content

enum MarkdownWebContent: Equatable {
    case html(String)
    case mermaid(String)
    /// A standalone HTML preview: full documents load untouched, while
    /// snippets are wrapped in a minimal, appearance-aware page.
    case htmlPreview(String)
}

/// Renders raw HTML and Mermaid diagrams in an isolated web surface. The rest
/// of the page remains native; only content that genuinely needs a browser
/// engine is handed to WebKit.
struct MarkdownWebView: NSViewRepresentable {
    let content: MarkdownWebContent
    let baseURL: URL?
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.underPageBackgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.allowsMagnification = false
        // The page itself paints transparent (or an opaque paper colour) and
        // `underPageBackgroundColor` is public. Avoid the private
        // `drawsBackground` KVC used previously: it is undocumented and an
        // App Store review risk.
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let signature = "\(colorScheme == .dark ? "dark" : "light")|\(content.signature)"
        guard context.coordinator.signature != signature else { return }
        context.coordinator.signature = signature
        let html: String
        switch content {
        case .html(let source):
            html = htmlDocument(
                body: MarkdownHTMLContainer.expandingMarkdown(source),
                dark: colorScheme == .dark,
                baseURL: baseURL
            )
        case .htmlPreview(let source):
            html = previewDocument(source: source, dark: colorScheme == .dark)
        case .mermaid(let source):
            html = mermaidDocument(
                source: source,
                dark: colorScheme == .dark
            )
        }
        view.loadHTMLString(html, baseURL: baseURL)
    }

    private func htmlDocument(body: String, dark: Bool, baseURL: URL?) -> String {
        let background = dark ? "transparent" : "transparent"
        let text = dark ? "#eeeae2" : "#26241f"
        let border = dark ? "#4a453d" : "#ded9cf"
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'; connect-src 'none'; img-src file: data:; media-src file: data:; style-src 'unsafe-inline'; font-src data: file:">
        <style>
        :root { color-scheme: \(dark ? "dark" : "light"); }
        html, body { background: \(background); color: \(text); margin: 0; padding: 0; }
        body { font: 15px/1.55 -apple-system, BlinkMacSystemFont, "New York", Georgia, serif; overflow-wrap: anywhere; }
        * { max-width: 100%; box-sizing: border-box; }
        img, video, iframe { max-width: 100%; }
        iframe { border: 0; }
        a { color: #9b5a2c; }
        table { border-collapse: collapse; width: 100%; }
        th, td { border: 1px solid \(border); padding: 5px 7px; text-align: left; }
        details { padding: 7px 9px; border: 1px solid \(border); border-radius: 5px; }
        summary { cursor: default; font-weight: 600; }
        pre { overflow: auto; padding: 9px; border-radius: 5px; background: rgba(127,127,127,0.12); }
        kbd { font-family: "SF Mono", Menlo, monospace; font-size: 0.88em; padding: 1px 4px; border: 1px solid \(border); border-radius: 3px; }
        mark { background: rgba(255, 214, 84, 0.42); color: inherit; }
        blockquote { margin: 0.6em 0; padding-left: 12px; border-left: 3px solid \(border); }
        </style>
        </head>
        <body>\(body)</body>
        </html>
        """
    }

    private func previewDocument(source: String, dark: Bool) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("<!doctype") || lowered.contains("<html") {
            // Raw HTML is user content. Scripts in it stay inert, so a crafted
            // note cannot run code inside the app's WebKit surface.
            return blockingScripts(in: trimmed)
        }

        let background = dark ? "#11100e" : "#fbfaf7"
        let text = dark ? "#eeeae2" : "#26241f"
        let border = dark ? "#4a453d" : "#ded9cf"
        let accent = dark ? "#7dce9f" : "#2f6b4f"
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'; connect-src 'none'; img-src file: data:; media-src file: data:; style-src 'unsafe-inline'; font-src data: file:">
        <style>
        :root { color-scheme: \(dark ? "dark" : "light"); }
        html, body { margin: 0; padding: 0; background: \(background); color: \(text); }
        body { padding: 16px; font: 15px/1.55 -apple-system, BlinkMacSystemFont, "New York", Georgia, serif; overflow-wrap: anywhere; }
        * { max-width: 100%; box-sizing: border-box; }
        img, video, iframe { max-width: 100%; }
        iframe { border: 0; }
        a { color: \(accent); }
        table { border-collapse: collapse; width: 100%; }
        th, td { border: 1px solid \(border); padding: 5px 7px; text-align: left; }
        pre { overflow: auto; padding: 9px; border-radius: 5px; background: rgba(127,127,127,0.12); }
        button, input, select, textarea { font: inherit; color: inherit; }
        </style>
        </head>
        <body>\(trimmed)</body>
        </html>
        """
    }

    private func mermaidDocument(source: String, dark: Bool) -> String {
        let escaped = source
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let script: String
        if let url = AppResources.inkdown.url(forResource: "mermaid.min", withExtension: "js"),
           let contents = try? String(contentsOf: url, encoding: .utf8) {
            script = contents.replacingOccurrences(
                of: "</script",
                with: "<\\/script",
                options: .caseInsensitive
            )
        } else {
            script = ""
        }
        let background = dark ? "#11100e" : "#fbfaf7"
        let text = dark ? "#eeeae2" : "#26241f"
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'; connect-src 'none'; img-src data:; media-src data:; style-src 'unsafe-inline'; font-src data:">
        <style>
        html, body { margin: 0; padding: 12px; background: \(background); color: \(text); }
        body { font: 13px -apple-system, BlinkMacSystemFont, sans-serif; overflow: auto; }
        .mermaid { display: flex; justify-content: center; }
        svg { max-width: 100%; height: auto; }
        .error { color: #b4553d; font-family: "SF Mono", Menlo, monospace; white-space: pre-wrap; }
        </style>
        </head>
        <body>
        <pre class="mermaid">\(escaped)</pre>
        <script>\(script)</script>
        <script>
        (function() {
          try {
            if (window.mermaid) {
              mermaid.initialize({
                startOnLoad: true,
                securityLevel: 'strict',
                theme: '\(dark ? "dark" : "default")',
                fontFamily: '-apple-system, BlinkMacSystemFont, sans-serif'
              });
            } else {
              document.body.innerHTML = '<div class="error">Mermaid renderer unavailable.</div>';
            }
          } catch (error) {
            document.body.innerHTML = '<div class="error">' + String(error) + '</div>';
          }
        })();
        </script>
        </body>
        </html>
        """
    }

    /// Adds a CSP to a complete HTML document without trusting its markup.
    private func blockingScripts(in document: String) -> String {
        let meta = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'; connect-src 'none'; img-src file: data:; media-src file: data:; style-src 'unsafe-inline'; font-src data: file:\">"
        if let head = document.range(of: "<head", options: .caseInsensitive),
           let close = document.range(of: ">", range: head.upperBound..<document.endIndex) {
            return document.replacingCharacters(in: close.upperBound..<close.upperBound, with: meta)
        }
        if let html = document.range(of: "<html", options: .caseInsensitive),
           let close = document.range(of: ">", range: html.upperBound..<document.endIndex) {
            return document.replacingCharacters(
                in: close.upperBound..<close.upperBound,
                with: "<head>\(meta)</head>"
            )
        }
        return "<head>\(meta)</head>\(document)"
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var signature: String?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            switch navigationAction.navigationType {
            case .linkActivated:
                // Links leave the embedded preview rather than replacing the
                // note content with an arbitrary page.
                if let url = navigationAction.request.url,
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https", "mailto"].contains(scheme) {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
            case .formSubmitted, .formResubmitted, .backForward:
                decisionHandler(.cancel)
            default:
                decisionHandler(.allow)
            }
        }
    }
}

private extension MarkdownWebContent {
    var signature: String {
        switch self {
        case .html(let source): "html:\(source)"
        case .mermaid(let source): "mermaid:\(source)"
        case .htmlPreview(let source): "html-preview:\(source)"
        }
    }
}

/// Obsidian permits Markdown inside block-level HTML containers. We preserve
/// the surrounding element and render its inner Markdown with the same parser
/// used by the rest of the page.
private enum MarkdownHTMLContainer {
    static func expandingMarkdown(_ source: String) -> String {
        DocumentExport.expandingHTMLContainers(source)
    }
}

// MARK: - Embed cards

struct MarkdownEmbedView: View {
    let embed: MarkdownEmbed
    let image: NSImage?
    let remoteImageURL: URL?
    let assetURL: URL?
    let displaySize: CGSize
    let noteFolder: URL?
    let notePreview: ((MarkdownEmbed) -> EmbeddedNotePreview?)?
    let onOpenNote: ((UUID) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(RemoteImagePreferences.key) private var loadRemoteImages = false

    var body: some View {
        Group {
            if image != nil || remoteImageURL != nil {
                imageContent
            } else {
                switch embed.kind {
                case .image:
                    imageContent
                case .pdf:
                if let assetURL {
                    PDFPreview(url: assetURL, page: embed.page)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
                        )
                } else {
                    unavailable("PDF unavailable")
                }
            case .audio:
                if let assetURL {
                    MediaPreview(url: assetURL, isVideo: false)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
                        )
                } else {
                    unavailable("Audio unavailable")
                }
            case .video:
                if let assetURL {
                    MediaPreview(url: assetURL, isVideo: true)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
                        )
                } else {
                    unavailable("Video unavailable")
                }
            case .note:
                noteCard
                case .file:
                    fileCard
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var imageContent: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: displaySize.width, height: displaySize.height)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else if let remoteImageURL {
            if loadRemoteImages {
                AsyncImage(url: remoteImageURL) { phase in
                    if let loaded = phase.image {
                        loaded
                            .resizable()
                            .scaledToFit()
                    } else if phase.error != nil {
                        unavailable(embed.displayTitle)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: displaySize.width, height: displaySize.height)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                RemoteImagePlaceholder(width: displaySize.width, height: displaySize.height) {
                    loadRemoteImages = true
                }
            }
        } else {
            unavailable(embed.displayTitle)
        }
    }

    private var noteCard: some View {
        let preview = notePreview?(embed)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "doc.text")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(preview?.title ?? embed.target)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let folder = preview?.folder, !folder.isEmpty {
                    Text(folder)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if let heading = embed.heading {
                    Text("Section · \(heading)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.accent.opacity(0.85))
                        .lineLimit(1)
                }
                if let excerpt = preview?.excerpt, !excerpt.isEmpty {
                    Text(excerpt)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                } else if preview == nil {
                    Text("This note is not in the vault yet.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            if let id = preview?.id, let onOpenNote {
                Button("Open") { onOpenNote(id) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Theme.accent.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Theme.accent.opacity(0.2), lineWidth: 0.8)
        )
    }

    private var fileCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "paperclip")
                .foregroundStyle(Theme.secondaryInk)
            Text(embed.displayTitle)
                .font(.system(size: 11.5))
                .lineLimit(2)
            Spacer(minLength: 0)
            if let assetURL, URLPolicy.canOpenAsset(assetURL, notesFolder: noteFolder) {
                Button("Open") { URLPolicy.openAsset(assetURL, notesFolder: noteFolder) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Theme.hairline.opacity(0.8), lineWidth: 0.8)
        )
    }

    private func unavailable(_ title: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "paperclip")
            Text(title)
                .lineLimit(2)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.secondaryInk)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Theme.hairline.opacity(0.8), lineWidth: 0.8)
        )
    }
}

// MARK: - Native media

private struct PDFPreview: NSViewRepresentable {
    let url: URL
    let page: Int?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
            if let page, let document = view.document,
               page > 0, page <= document.pageCount,
               let destination = document.page(at: page - 1) {
                view.go(to: destination)
            }
        }
    }
}

private struct MediaPreview: NSViewRepresentable {
    let url: URL
    let isVideo: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.player = AVPlayer(url: url)
        view.allowsPictureInPicturePlayback = false
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        guard let current = view.player?.currentItem?.asset as? AVURLAsset,
              current.url != url else { return }
        view.player = AVPlayer(url: url)
    }
}
