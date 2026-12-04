import AppKit
import InkdownCore
import SwiftUI
import UniformTypeIdentifiers

/// Assets that are inlined into exported HTML so the result renders offline
/// and never loads third-party scripts.
private enum ExportAssets {
    static let mermaidScript: String? = {
        guard let url = AppResources.inkdown.url(forResource: "mermaid.min", withExtension: "js"),
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return contents
    }()
}

@MainActor
enum DocumentActions {
    static func exportMarkdown(_ document: CanvasDocument?, notesFolder: URL?) {
        guard let document else { return }
        let panel = NSSavePanel()
        panel.title = "Export Markdown"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = NotesRepository.sanitizedFilename(document.title) + ".md"
        if let notesFolder {
            panel.directoryURL = notesFolder
        }
        if let markdownType = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [markdownType]
        } else {
            panel.allowedContentTypes = [.plainText]
        }

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try document.markdownExport().write(to: url, atomically: true, encoding: .utf8)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t export the note"
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
    }

    static func exportHTML(_ document: CanvasDocument?, notesFolder: URL?) {
        guard let document else { return }
        let visuals = ExportVisuals.render(document)
        let panel = savePanel(
            title: "Export HTML",
            name: NotesRepository.sanitizedFilename(document.title) + ".html",
            type: .html,
            notesFolder: notesFolder
        )
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let html = DocumentExport.html(
                    document,
                    pageSize: document.pageSize ?? .a4,
                    imageBaseURL: notesFolder,
                    mermaidScript: ExportAssets.mermaidScript,
                    visuals: visuals
                )
                let portable = copyExportImages(in: html, notesFolder: notesFolder, beside: url)
                try portable.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                showError("Couldn’t export the HTML", error: error)
            }
        }
    }

    static func exportPDF(_ document: CanvasDocument?, notesFolder: URL?) {
        guard let document else { return }
        let panel = savePanel(
            title: "Export PDF",
            name: NotesRepository.sanitizedFilename(document.title) + ".pdf",
            type: .pdf,
            notesFolder: notesFolder
        )
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try PDFExport.data(for: document, notesFolder: notesFolder)
                    .write(to: url, options: .atomic)
            } catch {
                showError("Couldn’t export the PDF", error: error)
            }
        }
    }

    static func importFiles(into workspace: Workspace) {
        let panel = NSOpenPanel()
        panel.title = "Import Notes"
        panel.prompt = "Import"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.plainText]
        for ext in ["inkdown", "md", "markdown", "txt"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        panel.allowedContentTypes = Array(Set(types))
        panel.begin { response in
            guard response == .OK else { return }
            for url in panel.urls {
                _ = workspace.importFile(at: url)
            }
        }
    }

    static func revealFolder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The HTML references images as `images/name`. Copy just those files into
    /// a sibling `<name>_files/images` folder and rewrite the references, so an
    /// exported note still shows its pictures away from the notes library.
    private static func copyExportImages(
        in html: String,
        notesFolder: URL?,
        beside destination: URL
    ) -> String {
        guard let notesFolder else { return html }
        let imageFolder = notesFolder.appendingPathComponent("images", isDirectory: true)
        guard FileManager.default.fileExists(atPath: imageFolder.path) else { return html }
        let pattern = try? NSRegularExpression(pattern: #"src="images/([^"]+)"#)
        let source = html as NSString
        let matches = pattern?.matches(in: html, range: NSRange(location: 0, length: source.length)) ?? []
        guard !matches.isEmpty else { return html }

        let folderName = destination.deletingPathExtension().lastPathComponent + "_files"
        let escapedFolder = folderName
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let outputFolder = destination.deletingLastPathComponent()
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent("images", isDirectory: true)
        var copied = Set<String>()
        var rewritten = html
        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else { continue }
            let encodedName = source.substring(with: match.range(at: 1))
            let name = (encodedName.removingPercentEncoding ?? encodedName) as NSString
            let base = name.lastPathComponent
            guard !base.isEmpty else { continue }
            let imageSource = imageFolder.appendingPathComponent(base)
            guard FileManager.default.fileExists(atPath: imageSource.path) else { continue }
            do {
                try FileManager.default.createDirectory(
                    at: outputFolder,
                    withIntermediateDirectories: true
                )
                let imageDestination = outputFolder.appendingPathComponent(base)
                if !copied.contains(base) {
                    if FileManager.default.fileExists(atPath: imageDestination.path) {
                        try FileManager.default.removeItem(at: imageDestination)
                    }
                    try FileManager.default.copyItem(at: imageSource, to: imageDestination)
                    copied.insert(base)
                }
                let replacement = "src=\"\(escapedFolder)/images/\(base)\""
                rewritten = (rewritten as NSString).replacingCharacters(
                    in: match.range,
                    with: replacement
                )
            } catch {
                continue
            }
        }
        return rewritten
    }

    private static func savePanel(
        title: String,
        name: String,
        type: UTType,
        notesFolder: URL?
    ) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.title = title
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        if let notesFolder { panel.directoryURL = notesFolder }
        return panel
    }

    private static func showError(_ title: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

/// Rasterises canvas-only objects for HTML/PDF exports. Charts and graphs use
/// the same SwiftUI views as the app; ink is drawn into a cropped bitmap so
/// annotations survive printing instead of disappearing.
@MainActor
private enum ExportVisuals {
    static func render(_ document: CanvasDocument) -> [UUID: Data] {
        var output: [UUID: Data] = [:]
        for item in document.items {
            if let chart = item.chart {
                let size = CGSize(
                    width: max(360, CGFloat(item.width)),
                    height: max(220, CGFloat(item.height))
                )
                output[item.id] = png(
                    ChartPlotView(chart: chart)
                        .frame(width: size.width, height: size.height)
                        .background(Color.white)
                )
            } else if let graph = item.graph {
                let size = CGSize(
                    width: max(360, CGFloat(item.width)),
                    height: max(220, CGFloat(item.height))
                )
                output[item.id] = png(
                    GraphPlotView(graph: graph, interactive: false, showsControls: false)
                        .frame(width: size.width, height: size.height)
                        .background(Color.white)
                )
            } else if let drawing = item.drawing {
                output[item.id] = png(InkExportView(drawing: drawing))
            }
        }
        return output
    }

    private static func png<V: View>(_ view: V) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}

private struct InkExportView: View {
    let drawing: DrawingData

    var body: some View {
        let bounds = drawing.bounds
        Canvas { context, _ in
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            let color = Color(nsColor: NSColor(hex: drawing.colorHex))
                .opacity(drawing.tool == .highlighter ? 0.35 : 1)
            var path = Path()
            switch drawing.tool {
            case .pen, .highlighter:
                guard let first = drawing.points.first else { break }
                path.move(to: first.cgPoint)
                for point in drawing.points.dropFirst() {
                    path.addLine(to: point.cgPoint)
                }
            case .line, .arrow:
                path.move(to: drawing.start.cgPoint)
                path.addLine(to: drawing.end.cgPoint)
                if drawing.tool == .arrow {
                    let angle = atan2(drawing.end.y - drawing.start.y, drawing.end.x - drawing.start.x)
                    let length = max(8, drawing.lineWidth * 4)
                    for offset in [0.5, -0.5] {
                        let head = CGPoint(
                            x: drawing.end.x - cos(angle + offset) * length,
                            y: drawing.end.y - sin(angle + offset) * length
                        )
                        path.move(to: drawing.end.cgPoint)
                        path.addLine(to: head)
                    }
                }
            case .rectangle:
                path.addRect(CGRect(
                    x: min(drawing.start.x, drawing.end.x),
                    y: min(drawing.start.y, drawing.end.y),
                    width: abs(drawing.end.x - drawing.start.x),
                    height: abs(drawing.end.y - drawing.start.y)
                ))
            case .ellipse:
                path.addEllipse(in: CGRect(
                    x: min(drawing.start.x, drawing.end.x),
                    y: min(drawing.start.y, drawing.end.y),
                    width: abs(drawing.end.x - drawing.start.x),
                    height: abs(drawing.end.y - drawing.start.y)
                ))
            case .diamond:
                let center = CGPoint(
                    x: (drawing.start.x + drawing.end.x) / 2,
                    y: (drawing.start.y + drawing.end.y) / 2
                )
                let halfWidth = abs(drawing.end.x - drawing.start.x) / 2
                let halfHeight = abs(drawing.end.y - drawing.start.y) / 2
                path.move(to: CGPoint(x: center.x, y: center.y - halfHeight))
                path.addLine(to: CGPoint(x: center.x + halfWidth, y: center.y))
                path.addLine(to: CGPoint(x: center.x, y: center.y + halfHeight))
                path.addLine(to: CGPoint(x: center.x - halfWidth, y: center.y))
                path.closeSubpath()
            }
            if drawing.filled {
                context.fill(path, with: .color(color))
            }
            context.stroke(
                path,
                with: .color(color),
                lineWidth: max(1, CGFloat(drawing.lineWidth))
            )
        }
        .frame(
            width: max(12, CGFloat(bounds.width)),
            height: max(12, CGFloat(bounds.height))
        )
        .background(Color.white)
    }
}

@MainActor
enum PDFExport {
    static func data(for document: CanvasDocument, notesFolder: URL? = nil) throws -> Data {
        let html = DocumentExport.html(
            document,
            pageSize: document.pageSize ?? .a4,
            imageBaseURL: notesFolder,
            visuals: ExportVisuals.render(document)
        )
        let attributed: NSAttributedString
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue,
        ]
        if let notesFolder { options[.baseURL] = notesFolder }
        if let htmlData = html.data(using: .utf8),
           let rendered = try? NSAttributedString(
               data: htmlData,
               options: options,
               documentAttributes: nil
           ) {
            attributed = rendered
        } else {
            attributed = NSAttributedString(string: document.markdownExport())
        }
        // PDF pages are in PostScript points, while canvas page sizes are
        // stored in 96 dpi points.
        let paper: NSSize
        switch document.resolvedPageSize {
        case .a4: paper = NSSize(width: 595, height: 842)
        case .letter: paper = NSSize(width: 612, height: 792)
        case .a3: paper = NSSize(width: 842, height: 1191)
        case .infinite: paper = NSSize(width: 612, height: 792)
        }
        let margin: CGFloat = 48
        let contentWidth = paper.width - margin * 2
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 1))
        textView.isEditable = false
        textView.drawsBackground = true
        textView.backgroundColor = .white
        textView.textContainerInset = .zero
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(
            width: contentWidth,
            height: .greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(attributed)
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        textView.sizeToFit()
        if textView.frame.height < 1 { textView.frame.size.height = 1 }

        // A text view’s PDF representation is a single endlessly tall canvas.
        // Print through the paginating engine so long notes get real pages.
        let printInfo = NSPrintInfo()
        printInfo.paperSize = paper
        printInfo.topMargin = margin
        printInfo.bottomMargin = margin
        printInfo.leftMargin = margin
        printInfo.rightMargin = margin
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-export-\(UUID().uuidString).pdf")
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destination
        let operation = NSPrintOperation(view: textView, printInfo: printInfo)
        operation.showsPrintPanel = false
        // Long notes can take seconds to paginate. The progress panel keeps
        // the export from looking frozen while AppKit lays out the pages.
        operation.showsProgressPanel = true
        defer { try? FileManager.default.removeItem(at: destination) }
        guard operation.run() else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try Data(contentsOf: destination)
    }
}
