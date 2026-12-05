import AppKit
import InkdownCore
import SwiftUI

struct RichTextView: NSViewRepresentable {
    let attributed: NSAttributedString
    let height: CGFloat
    var exclusionPaths: [CGRect] = []

    /// The workspace publishes on every keystroke, so this view is updated
    /// often even when its paragraph did not change. Remember what the text
    /// view already holds to skip deep attributed-string comparisons and
    /// needless TextKit invalidation.
    final class Coordinator {
        var attributed: NSAttributedString?
        var exclusionPaths: [CGRect]?
        var containerWidth: CGFloat = -1
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(
            size: NSSize(width: 10, height: CGFloat.greatestFiniteMagnitude)
        )
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)

        let view = NSTextView(
            frame: NSRect(x: 0, y: 0, width: 10, height: max(1, height)),
            textContainer: container
        )
        view.isEditable = false
        view.isSelectable = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 0, height: 0)
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.isRichText = true
        view.importsGraphics = false
        view.allowsImageEditing = false
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        let coordinator = context.coordinator
        // The layout cache hands back the same immutable string for an
        // unchanged paragraph, so identity is enough to skip the deep compare.
        if coordinator.attributed !== attributed {
            coordinator.attributed = attributed
            if let storage = view.textStorage, !storage.isEqual(to: attributed) {
                storage.setAttributedString(attributed)
            }
        }
        if coordinator.exclusionPaths != exclusionPaths {
            coordinator.exclusionPaths = exclusionPaths
            view.textContainer?.exclusionPaths = exclusionPaths.map { NSBezierPath(rect: $0) }
        }
        if abs(view.frame.height - height) > 0.5 {
            view.frame.size.height = height
        }
        let width = view.bounds.width
        if abs(coordinator.containerWidth - width) > 0.5 {
            coordinator.containerWidth = width
            view.textContainer?.containerSize = NSSize(
                width: max(1, width),
                height: CGFloat.greatestFiniteMagnitude
            )
        }
    }
}

// MARK: - Preview

struct MarkdownPreview: View {
    let markdown: String
    let width: CGFloat
    let fontSize: CGFloat
    let noteFolder: URL?
    var obstacles: [CGRect] = []
    var notePreview: ((MarkdownEmbed) -> EmbeddedNotePreview?)? = nil
    var onOpenNote: ((UUID) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(RemoteImagePreferences.key) private var loadRemoteImages = false
    @State private var expandedCollapsedCallouts: Set<Int> = []

    var body: some View {
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: markdown,
            width: width,
            fontSize: fontSize,
            noteFolder: noteFolder,
            obstacles: obstacles
        )
        VStack(alignment: .leading, spacing: 0) {
            ForEach(layout.blocks) { block in
                blockView(block)
                    .padding(.bottom, block.spacingAfter)
            }
        }
        .frame(width: width, alignment: .topLeading)
        .id(colorScheme)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownRenderedBlock) -> some View {
        switch block.block {
        case .heading, .paragraph:
            if let attributed = block.attributed {
                RichTextView(
                    attributed: attributed,
                    height: block.textHeight,
                    exclusionPaths: block.exclusionPaths
                )
                .frame(width: block.textWidth, height: block.textHeight, alignment: .topLeading)
                .allowsHitTesting(false)
            }

        case .quote:
            HStack(alignment: .top, spacing: 11) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.accent.opacity(0.42))
                    .frame(width: 2.5, height: max(12, block.textHeight - 2))
                if let body = block.quoteBody {
                    MarkdownPreview(
                        markdown: body,
                        width: block.textWidth,
                        fontSize: fontSize,
                        noteFolder: noteFolder
                    )
                    .frame(width: block.textWidth, height: block.quoteBodyHeight, alignment: .topLeading)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: block.height, alignment: .topLeading)

        case .bulletList, .orderedList:
            if let attributed = block.attributed {
                RichTextView(
                    attributed: attributed,
                    height: block.textHeight,
                    exclusionPaths: block.exclusionPaths
                )
                .frame(width: block.textWidth, height: block.textHeight, alignment: .topLeading)
                .allowsHitTesting(false)
            }

        case .code(let language, let content):
            let codeLabel = language.flatMap { $0.isEmpty ? nil : $0 } ?? "Code"
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(codeLabel.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(Theme.secondaryInk.opacity(0.72))
                    Spacer(minLength: 0)
                    if isHTMLCode(language) {
                        HTMLCodePreviewButton(source: content, baseURL: noteFolder)
                    }
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(content, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.secondaryInk.opacity(0.75))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Copy code")
                    .accessibilityLabel("Copy code")
                }
                .padding(.horizontal, 11)
                .frame(height: 24)

                Rectangle()
                    .fill(Theme.hairline.opacity(0.65))
                    .frame(height: 0.7)

                if let attributed = block.attributed {
                    RichTextView(
                        attributed: attributed,
                        height: block.textHeight,
                        exclusionPaths: block.exclusionPaths
                    )
                    .frame(width: block.textWidth, height: block.textHeight, alignment: .topLeading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.codeBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.75), lineWidth: 0.8)
            )
            .frame(width: width, height: block.height, alignment: .topLeading)

        case .rule:
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)
            }
            .frame(width: width, height: block.height, alignment: .center)

        case .math:
            if let image = block.mathImage {
                HStack {
                    Spacer(minLength: 0)
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: block.mathSize.width, height: block.mathSize.height)
                    Spacer(minLength: 0)
                }
                .frame(width: width, height: block.height, alignment: .center)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LaTeX could not be typeset")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.pageAccent)
                    Text("$$ \(rawMath(block.block)) $$")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(width: width, height: block.height, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.accent.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Theme.accent.opacity(0.2), lineWidth: 0.8)
                )
            }

        case .table(let headers, let alignments, let rows):
            MarkdownTableView(
                headers: headers,
                alignments: alignments,
                rows: rows,
                width: width
            )
            .frame(width: width, height: block.height, alignment: .topLeading)

        case .image(let alt, _):
            if let image = block.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: block.imageSize.width, height: block.imageSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else if let url = block.remoteImageURL {
                if loadRemoteImages {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFit()
                        } else if phase.error != nil {
                            missingImageLabel(alt.isEmpty ? "Image unavailable" : alt)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .frame(width: block.imageSize.width, height: block.imageSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    RemoteImagePlaceholder(width: block.imageSize.width, height: block.imageSize.height) {
                        loadRemoteImages = true
                    }
                }
            } else {
                missingImageLabel(alt.isEmpty ? "Image unavailable" : alt)
            }

        case .html(let html):
            MarkdownWebView(
                content: .html(html),
                baseURL: noteFolder,
                height: block.height
            )
            .frame(width: width, height: block.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
            )

        case .mermaid(let source):
            MarkdownWebView(
                content: .mermaid(source),
                baseURL: nil,
                height: block.height
            )
            .frame(width: width, height: block.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
            )

        case .embed(let embed):
            MarkdownEmbedView(
                embed: embed,
                image: block.image,
                remoteImageURL: block.remoteImageURL,
                assetURL: block.embedURL,
                displaySize: block.imageSize,
                noteFolder: noteFolder,
                notePreview: notePreview,
                onOpenNote: onOpenNote
            )
            .frame(width: max(block.imageSize.width, min(width, 420)), height: block.height, alignment: .topLeading)

        case .callout(let kind, _, _, let collapsed):
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.accent.opacity(0.055))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: calloutSymbol(kind))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 1)
                        if let attributed = block.attributed {
                            RichTextView(
                                attributed: attributed,
                                height: block.textHeight,
                                exclusionPaths: []
                            )
                            .frame(
                                width: max(20, block.textWidth - 21),
                                height: block.textHeight,
                                alignment: .topLeading
                            )
                            .allowsHitTesting(false)
                        }
                    }
                    if collapsed != true, let body = block.calloutBody, block.calloutBodyHeight > 0 {
                        MarkdownPreview(
                            markdown: body,
                            width: block.textWidth,
                            fontSize: max(9, fontSize * 0.94),
                            noteFolder: noteFolder
                        )
                        .frame(width: block.textWidth, height: block.calloutBodyHeight, alignment: .topLeading)
                        .allowsHitTesting(false)
                    }
                }
                .padding(11)
            }
            .frame(width: width, height: block.height, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                if collapsed == true, block.calloutBody != nil {
                    Button {
                        expandedCollapsedCallouts.insert(block.id)
                    } label: {
                        Image(systemName: "chevron.down.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .help("Show callout")
                    .popover(isPresented: Binding(
                        get: { expandedCollapsedCallouts.contains(block.id) },
                        set: { shown in
                            if shown {
                                expandedCollapsedCallouts.insert(block.id)
                            } else {
                                expandedCollapsedCallouts.remove(block.id)
                            }
                        }
                    )) {
                        ScrollView {
                            MarkdownPreview(
                                markdown: block.calloutBody ?? "",
                                width: min(460, max(260, block.textWidth - 24)),
                                fontSize: max(10, fontSize * 0.94),
                                noteFolder: noteFolder
                            )
                            .padding(14)
                        }
                        .frame(width: min(500, max(300, block.textWidth)), height: min(460, max(140, block.calloutBodyHeight + 28)))
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Theme.accent.opacity(0.16), lineWidth: 0.8)
            )

        case .footnote:
            if let attributed = block.attributed {
                RichTextView(
                    attributed: attributed,
                    height: block.textHeight,
                    exclusionPaths: block.exclusionPaths
                )
                .frame(width: block.textWidth, height: block.textHeight, alignment: .topLeading)
                .allowsHitTesting(false)
            }

        case .frontmatter:
            if let attributed = block.attributed {
                RichTextView(
                    attributed: attributed,
                    height: block.textHeight,
                    exclusionPaths: block.exclusionPaths
                )
                .frame(width: block.textWidth, height: block.textHeight, alignment: .topLeading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.codeBackground)
                )
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func missingImageLabel(_ text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "photo")
            Text(text)
                .lineLimit(1)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.secondaryInk)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.025))
        )
    }

    private func calloutSymbol(_ kind: String) -> String {
        switch kind {
        case "warning", "caution", "danger": "exclamationmark.triangle"
        case "tip", "hint", "success": "lightbulb"
        case "question", "help": "questionmark.circle"
        case "quote": "quote.opening"
        case "todo": "checklist"
        default: "info.circle"
        }
    }

    private func rawMath(_ block: MarkdownBlock) -> String {
        if case .math(let latex) = block { return latex }
        return ""
    }

    private func isHTMLCode(_ language: String?) -> Bool {
        guard let language else { return false }
        let normalized = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["html", "htm", "xhtml"].contains(normalized)
    }
}

/// Opens the rendered result of an HTML code block in a sheet, using the same
/// WebKit surface as inline HTML and Mermaid content.
private struct HTMLCodePreviewButton: View {
    let source: String
    let baseURL: URL?

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label("Preview", systemImage: "eye")
                .labelStyle(.iconOnly)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.secondaryInk.opacity(0.75))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Preview HTML")
        .accessibilityLabel("Preview HTML")
        .sheet(isPresented: $isPresented) {
            HTMLCodePreviewSheet(source: source, baseURL: baseURL)
        }
    }
}

private struct HTMLCodePreviewSheet: View {
    let source: String
    let baseURL: URL?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                Text("HTML Preview")
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Theme.page)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.8)

            MarkdownWebView(
                content: .htmlPreview(source),
                baseURL: baseURL,
                height: 500
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 700, height: 560)
        .background(Theme.page)
    }
}

/// Measures wrapped table cells with the same attributed text the rows use,
/// so the layout cache and the SwiftUI view agree on multi-line row height.
@MainActor
enum MarkdownTableMetrics {
    static func rowHeight(
        _ cells: [String],
        width: CGFloat,
        columns: Int,
        fontSize: CGFloat
    ) -> CGFloat {
        let count = max(1, columns)
        let columnWidth = max(10, (width - CGFloat(count - 1) * 0.7) / CGFloat(count))
        var height: CGFloat = 30
        for cell in cells {
            let attributed = MarkdownInlineRenderer.attributed(cell, fontSize: fontSize)
            let bounds = attributed.boundingRect(
                with: CGSize(width: max(10, columnWidth - 18), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            height = max(height, ceil(bounds.height) + 12)
        }
        return height
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]
    let width: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            header
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                rowView(row, isHeader: false, isAlternate: index % 2 == 1)
            }
        }
        .frame(width: width)
        .background(Color.white.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    private var header: some View {
        let rowHeight = MarkdownTableMetrics.rowHeight(
            headers,
            width: width,
            columns: headers.count,
            fontSize: 10.5
        )
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(headers.enumerated()), id: \.offset) { index, text in
                Text(AttributedString(MarkdownInlineRenderer.attributed(text, fontSize: 10.5)))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: cellAlignment(index))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                if index < headers.count - 1 {
                    Rectangle()
                        .fill(Theme.hairline.opacity(0.7))
                        .frame(width: 0.7, height: rowHeight)
                }
            }
        }
        .frame(height: rowHeight)
        .background(Theme.tableHeader)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 0.8)
        }
    }

    private func rowView(_ row: [String], isHeader: Bool, isAlternate: Bool) -> some View {
        let rowHeight = MarkdownTableMetrics.rowHeight(
            row,
            width: width,
            columns: headers.count,
            fontSize: 11.5
        )
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(row.enumerated()), id: \.offset) { index, text in
                Text(AttributedString(MarkdownInlineRenderer.attributed(text, fontSize: 11.5)))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: cellAlignment(index))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                if index < row.count - 1 {
                    Rectangle()
                        .fill(Theme.hairline.opacity(0.5))
                        .frame(width: 0.7, height: rowHeight)
                }
            }
        }
        .frame(height: rowHeight)
        .background(isAlternate ? Color.black.opacity(0.015) : Color.clear)
    }

    private func cellAlignment(_ index: Int) -> Alignment {
        guard alignments.indices.contains(index) else { return .leading }
        switch alignments[index] {
        case .center: return .center
        case .right: return .trailing
        case .left, .none: return .leading
        }
    }
}
