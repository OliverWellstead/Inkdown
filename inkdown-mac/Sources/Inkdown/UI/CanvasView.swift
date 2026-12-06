import AppKit
import InkdownCore
import SwiftUI

enum CanvasCoordinateSpace {
    static let page = "inkdown.page"
}

struct CanvasView: View {
    @ObservedObject var workspace: Workspace
    let onEditChart: (UUID) -> Void
    let onEditGraph: (UUID) -> Void
    let onEditImage: (UUID) -> Void

    @State private var editingItemID: UUID?
    @State private var editingTextBoxID: UUID?
    @State private var keyMonitor: Any?
    @State private var scrollRequest: UUID?
    @AppStorage("inkdown.page-zoom") private var pageZoom: Double = 1
    @StateObject private var pageScroll = PageScrollKeeper()
    @State private var lastPagePoint = CGPoint(x: PageMetrics.margin + 90, y: PageMetrics.contentTop + 40)
    /// VoiceOver reads the note through the per-item accessibility elements, so
    /// the page is only windowed when no screen reader needs the whole tree.
    @State private var renderWholePage = false

    /// The dyslexia reading aids narrow the measure. `nil` keeps the full
    /// window column, which remains the default.
    private var readingLineWidthCap: CGFloat? {
        ReadingAid.current.maxLineWidth.map { CGFloat($0) }
    }

    private func proseWidth(for available: CGSize) -> CGFloat {
        CanvasPageGeometry.pageWidth(
            for: available.width,
            readingLineWidthCap: readingLineWidthCap
        )
    }

    /// Left edge of the prose measure. A narrowed reading column is centred so
    /// the extra space is shared between both margins.
    private func proseMargin(for available: CGSize) -> CGFloat {
        CanvasPageGeometry.margin(
            for: available.width,
            pageWidth: proseWidth(for: available)
        )
    }

    /// The document-space canvas at the current zoom. The measure is fixed in
    /// page points, so changing the zoom scales text and ink together instead
    /// of re-wrapping the prose under the drawings.
    private func documentSize(for available: CGSize, scale: CGFloat) -> CGSize {
        CanvasPageGeometry.documentSize(
            available: available,
            scale: scale,
            contentWidth: CGFloat(workspace.activeDocument?.maxContentX ?? 0),
            contentHeight: CGFloat(workspace.activeDocument?.maxContentY ?? 0),
            pageWidth: proseWidth(for: available),
            margin: proseMargin(for: available)
        )
    }

    /// Re-fits the prose column when the window changes. Zoom deliberately
    /// does not pass through here: a true page zoom only scales the canvas.
    private func applyCanvasLayout(for available: CGSize) {
        workspace.setCanvasLayout(
            width: proseWidth(for: available),
            margin: proseMargin(for: available)
        )
    }

    private var contentItems: [CanvasItem] {
        (workspace.activeDocument?.items ?? []).filter {
            $0.paragraph != nil || $0.chart != nil || $0.graph != nil
                || $0.image != nil || $0.textBox != nil
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = max(0.1, CGFloat(pageZoom))
            let size = documentSize(for: geometry.size, scale: scale)
            let margin = proseMargin(for: geometry.size)
            let displaySize = CGSize(
                width: size.width * scale,
                height: size.height * scale
            )
            let renderRect = renderRect(viewport: geometry.size, scale: scale)
            ZStack(alignment: .bottom) {
                ScrollViewReader { proxy in
                    ScrollView([.horizontal, .vertical]) {
                        page(size: size, margin: margin, renderRect: renderRect)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(
                                width: displaySize.width,
                                height: displaySize.height,
                                alignment: .topLeading
                            )
                            .overlay(alignment: .topLeading) {
                                DrawingLayer(
                                    workspace: workspace,
                                    scale: scale,
                                    onWillInteract: { finishEditing() }
                                )
                                .frame(width: displaySize.width, height: displaySize.height)
                            }
                            .frame(
                                minWidth: geometry.size.width,
                                minHeight: geometry.size.height,
                                alignment: .topLeading
                            )
                    }
                    .id(workspace.activeDocument?.id)
                    .background(Theme.page)
                    .onChange(of: scrollRequest) { _, newValue in
                        guard let newValue else { return }
                        DispatchQueue.main.async {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                proxy.scrollTo(scrollAnchor(newValue), anchor: .top)
                            }
                        }
                    }
                }

                ToolDock(workspace: workspace)
                    .padding(.bottom, 16)
            }
            .onAppear {
                applyCanvasLayout(for: geometry.size)
            }
            .onChange(of: geometry.size) { _, newSize in
                applyCanvasLayout(for: newSize)
            }
        }
        .onAppear {
            renderWholePage = NSWorkspace.shared.isVoiceOverEnabled
            installKeyboardMonitor()
            consumePendingEdit()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let voiceOver = NSWorkspace.shared.isVoiceOverEnabled
            if renderWholePage != voiceOver {
                renderWholePage = voiceOver
            }
        }
        .onDisappear {
            removeKeyboardMonitor()
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownZoomPageIn)) { _ in
            zoomPage(by: 1.2)
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownZoomPageOut)) { _ in
            zoomPage(by: 1 / 1.2)
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownZoomPageReset)) { _ in
            pageZoom = 1
        }
        .onChange(of: workspace.tool) { _, _ in
            if editingItemID != nil || editingTextBoxID != nil {
                finishEditing()
            }
        }
        .onChange(of: workspace.pendingEditParagraphID) { _, newValue in
            guard let newValue else { return }
            DispatchQueue.main.async {
                beginEditing(newValue, preserveScroll: false)
                if let item = workspace.activeDocument?.item(id: newValue), item.y > 240 {
                    scrollRequest = newValue
                }
                if workspace.pendingEditParagraphID == newValue {
                    workspace.pendingEditParagraphID = nil
                }
            }
        }
        .onChange(of: workspace.activeDocument?.id) { _, _ in
            pageScroll.reset()
            if let editingItemID,
               workspace.activeDocument?.item(id: editingItemID) == nil {
                self.editingItemID = nil
            }
            if let editingTextBoxID,
               workspace.activeDocument?.item(id: editingTextBoxID) == nil {
                self.editingTextBoxID = nil
            }
        }
    }

    /// Manual zoom scales the canvas only; the sidebar, toolbar, and tool dock
    /// remain at their normal size. The measure stays constant so text, ink,
    /// charts, and floats zoom as one page rather than re-flowing apart.
    private func zoomPage(by factor: CGFloat) {
        pageZoom = min(8, max(0.1, pageZoom * Double(factor)))
    }

    /// Page area worth building views for. `nil` means the whole page, which is
    /// what VoiceOver needs to read a note that extends past the viewport.
    private func renderRect(viewport: CGSize, scale: CGFloat) -> CGRect? {
        guard !renderWholePage else { return nil }
        let pageViewport = CGSize(
            width: viewport.width / scale,
            height: viewport.height / scale
        )
        // Before the page's scroll view has laid out there is nothing better
        // than the top screenful, which is where a note opens.
        let display = pageScroll.visibleRect.isNull
            ? CGRect(origin: .zero, size: viewport)
            : pageScroll.visibleRect
        return CanvasRenderWindow.pageRect(
            displayRect: display,
            scale: scale,
            overscan: max(240, pageViewport.height)
        )
    }

    /// Items that must stay in the tree even when scrolled away: the live
    /// editor, a selection with its handles, and a paragraph an edit is about
    /// to focus.
    private var pinnedItemIDs: Set<UUID> {
        var ids = workspace.selectedItemIDs
        if let editingItemID { ids.insert(editingItemID) }
        if let editingTextBoxID { ids.insert(editingTextBoxID) }
        if let pending = workspace.pendingEditParagraphID { ids.insert(pending) }
        return ids
    }

    private func renderedItems(in rect: CGRect?) -> [CanvasItem] {
        guard let rect else { return contentItems }
        return CanvasRenderWindow.visible(contentItems, in: rect, keeping: pinnedItemIDs)
    }

    private func page(size: CGSize, margin: CGFloat, renderRect: CGRect?) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Theme.page)

            PageScrollProbe { scrollView in
                pageScroll.attach(scrollView)
            }
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)

            Color.clear
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(coordinateSpace: .named(CanvasCoordinateSpace.page))
                        .onEnded { value in
                            handlePageTap(at: value.location, pageSize: size)
                        }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Canvas page")
                .accessibilityHint("Use the context menu to insert text, a table, a chart, or a graph.")
                .contextMenu { canvasMenu(pageSize: size) }

            // Every item keeps its one-point scroll marker even when its view
            // is outside the window, so a jump can reach any paragraph.
            ForEach(contentItems) { item in
                scrollAnchorView(item, pageSize: size)
            }

            ForEach(renderedItems(in: renderRect)) { item in
                itemView(item, pageSize: size)
                    .id(item.id)
                    .zIndex(zIndex(for: item))
            }

            ForEach(workspace.verticalGuides, id: \.self) { guide in
                Rectangle()
                    .fill(Theme.accent.opacity(0.55))
                    .frame(width: 0.8, height: size.height)
                    .position(x: CGFloat(guide), y: size.height / 2)
                    .allowsHitTesting(false)
            }
            .zIndex(1_900_000)

            ForEach(workspace.horizontalGuides, id: \.self) { guide in
                Rectangle()
                    .fill(Theme.accent.opacity(0.55))
                    .frame(width: size.width, height: 0.8)
                    .position(x: size.width / 2, y: CGFloat(guide))
                    .allowsHitTesting(false)
            }
            .zIndex(1_900_001)

            PageTitleView(
                workspace: workspace,
                width: max(120, size.width - margin * 2)
            ) {
                finishEditing()
            }
            .offset(x: margin, y: 16)
            .zIndex(2_000_000)

        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(.named(CanvasCoordinateSpace.page))
    }

    @ViewBuilder
    private func itemView(_ item: CanvasItem, pageSize: CGSize) -> some View {
        Group {
        if let paragraph = item.paragraph {
            ParagraphBox(
                item: item,
                paragraph: paragraph,
                workspace: workspace,
                isEditing: editingItemID == item.id,
                tool: workspace.tool,
                onSelect: { selectItem(item.id) },
                onBeginEdit: { clickPoint in
                    beginEditing(item.id, clickPoint: clickPoint)
                },
                onInsertTable: { insertTable(after: item.id) },
                onInsertCallout: { style in insertCallout(style: style, after: item.id) },
                onInsertChart: { insertChart(after: item.id, pageSize: pageSize) },
                onInsertGraph: { insertGraph(after: item.id, pageSize: pageSize) },
                onInsertTextBox: { pagePoint in
                    guard let id = workspace.addTextBox(at: pagePoint) else { return }
                    beginEditingTextBox(id, checkpoint: false)
                }
            )
        } else if let chart = item.chart {
            ChartBox(
                item: item,
                chart: chart,
                workspace: workspace,
                isSelected: workspace.selectedItemID == item.id,
                tool: workspace.tool,
                onSelect: { selectItem(item.id) },
                onEdit: {
                    selectItem(item.id)
                    onEditChart(item.id)
                }
            )
        } else if let graph = item.graph {
            GraphBox(
                item: item,
                graph: graph,
                workspace: workspace,
                isSelected: workspace.selectedItemID == item.id,
                tool: workspace.tool,
                onSelect: { selectItem(item.id) },
                onEdit: {
                    selectItem(item.id)
                    onEditGraph(item.id)
                }
            )
        } else if let image = item.image {
            ImageBox(
                item: item,
                image: image,
                workspace: workspace,
                isSelected: workspace.selectedItemID == item.id,
                tool: workspace.tool,
                onSelect: { selectItem(item.id) },
                onEdit: {
                    selectItem(item.id)
                    onEditImage(item.id)
                }
            )
        } else if let textBox = item.textBox {
            TextBoxView(
                item: item,
                textBox: textBox,
                workspace: workspace,
                isEditing: editingTextBoxID == item.id,
                tool: workspace.tool,
                onSelect: { selectItem(item.id) },
                onBeginEdit: { beginEditingTextBox(item.id) },
                onEndEdit: { finishEditing() }
            )
        }
        }
        .modifier(CanvasItemAccessibility(
            label: accessibilityDescription(for: item),
            itemID: item.id,
            workspace: workspace,
            onEdit: editAction(for: item),
            flattensChildren: item.paragraph != nil
        ))
    }

    /// VoiceOver's default double-click lands on the custom canvas, which only
    /// selects an object. Give each editable object an explicit Edit action.
    private func editAction(for item: CanvasItem) -> (() -> Void)? {
        if item.paragraph != nil {
            return { beginEditing(item.id) }
        }
        if item.chart != nil {
            return {
                selectItem(item.id)
                onEditChart(item.id)
            }
        }
        if item.graph != nil {
            return {
                selectItem(item.id)
                onEditGraph(item.id)
            }
        }
        if item.textBox != nil {
            return { beginEditingTextBox(item.id) }
        }
        if item.image != nil {
            return {
                selectItem(item.id)
                onEditImage(item.id)
            }
        }
        return nil
    }

    private func accessibilityDescription(for item: CanvasItem) -> String {
        if let chart = item.chart {
            return chart.title.isEmpty ? "Chart" : "Chart: \(chart.title)"
        }
        if let graph = item.graph {
            return graph.title.isEmpty ? "Graph" : "Graph: \(graph.title)"
        }
        if let image = item.image {
            return image.altText.isEmpty ? "Image" : "Image: \(image.altText)"
        }
        if let textBox = item.textBox {
            let excerpt = textBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return excerpt.isEmpty ? "Text box" : "Text box: \(excerpt.prefix(80))"
        }
        if let paragraph = item.paragraph {
            // Read the whole paragraph, not an excerpt: the preview's NSTextView
            // is not keyboard-focusable, so this label is how VoiceOver reads
            // the note's prose. Markdown markers are stripped for speech.
            let text = MarkdownSyntax.plainInline(paragraph.markdown)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return "Empty paragraph" }
            return "Paragraph. \(text)"
        }
        if item.drawing != nil { return "Ink drawing" }
        return "Canvas object"
    }

    /// Floating objects sit above paragraphs even when their frame starts
    /// higher up the page, so clicks land on the object rather than the
    /// paragraph whose full-width hit area spans beneath it. The live editor
    /// sits above other text but below floats: its exclusions keep words out
    /// of their frames, so they remain visible and clickable while typing.
    private func zIndex(for item: CanvasItem) -> Double {
        if editingItemID == item.id { return 90_000 }
        if item.paragraph != nil { return Double(item.y) }
        return 100_000 + Double(item.y)
    }

    // MARK: Editing

    /// `preserveScroll` keeps the page still for a click into an existing
    /// paragraph. Programmatic edits that reveal a new paragraph pass `false`
    /// so the page can deliberately scroll to it.
    private func beginEditing(
        _ id: UUID,
        preserveScroll: Bool = true,
        clickPoint: CGPoint? = nil
    ) {
        guard let item = workspace.activeDocument?.item(id: id),
              item.paragraph != nil,
              !item.isLocked else { return }
        if let clickPoint {
            lastPagePoint = CGPoint(
                x: item.x + clickPoint.x,
                y: item.y + clickPoint.y
            )
        }
        if preserveScroll {
            pageScroll.holdPosition()
        }
        if editingItemID != id {
            finishEditing()
        }
        workspace.migrateImageReferences(id: id)
        workspace.selectOnly(id)
        workspace.beginTextEditing(id: id)
        editingItemID = id
        if workspace.pendingEditParagraphID == id {
            workspace.pendingEditParagraphID = nil
        }
    }

    private func scrollAnchor(_ id: UUID) -> String {
        "scroll-\(id.uuidString)"
    }

    private func scrollAnchorView(_ item: CanvasItem, pageSize: CGSize) -> some View {
        // A one-point marker is enough for ScrollViewReader. The previous
        // full-page Color.clear view gave every note an extra page-sized view.
        Color.clear
            .frame(width: 1, height: 1)
            .position(
                x: min(max(0, item.x), max(1, pageSize.width - 1)),
                y: min(max(0, item.y), max(1, pageSize.height - 1))
            )
            .id(scrollAnchor(item.id))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func beginEditingTextBox(_ id: UUID, checkpoint: Bool = true) {
        guard let item = workspace.activeDocument?.item(id: id), item.textBox != nil else { return }
        if editingTextBoxID == id { return }
        finishEditing()
        if checkpoint { workspace.checkpoint() }
        workspace.selectOnly(id)
        editingTextBoxID = id
    }

    private func finishEditing() {
        if editingTextBoxID != nil {
            editingTextBoxID = nil
        }
        guard editingItemID != nil else { return }
        editingItemID = nil
        workspace.finishTextEditing()
    }

    private func selectItem(_ id: UUID) {
        if let editingItemID, editingItemID != id {
            finishEditing()
        } else if editingTextBoxID != nil, editingTextBoxID != id {
            finishEditing()
        }
        let extending = NSEvent.modifierFlags.contains(.shift)
        workspace.selectItem(id: id, extending: extending)
    }

    private func consumePendingEdit() {
        guard let id = workspace.pendingEditParagraphID else { return }
        DispatchQueue.main.async {
            beginEditing(id, preserveScroll: false)
            if let item = workspace.activeDocument?.item(id: id), item.y > 240 {
                scrollRequest = id
            }
            if workspace.pendingEditParagraphID == id {
                workspace.pendingEditParagraphID = nil
            }
        }
    }

    // MARK: Page interaction

    /// Where a pasted image lands: beside a selected object, or near the line
    /// last clicked in the text. A paragraph's frame is the whole note flow, so
    /// its top-left would put the image back at the start of the page.
    private func imagePastePoint() -> CGPoint {
        let anchor: CGPoint
        if let reference = workspace.selectedItem,
           reference.paragraph == nil {
            anchor = CGPoint(x: reference.x, y: reference.y)
        } else {
            anchor = lastPagePoint
        }
        return CGPoint(
            x: max(16, min(anchor.x + 24, workspace.layoutWidth - 336)),
            y: max(PageMetrics.contentTop, anchor.y + 24)
        )
    }

    private func handlePageTap(at location: CGPoint, pageSize: CGSize) {
        lastPagePoint = location
        let wasEditingTextBox = editingTextBoxID != nil
        finishEditing()

        switch workspace.tool {
        case .text:
            // The first click away from an open text box just ends editing;
            // it should not immediately create another box under the cursor.
            guard !wasEditingTextBox else { return }
            guard let id = workspace.addTextBox(at: location) else { return }
            beginEditingTextBox(id, checkpoint: false)
            scrollRequest = id

        case .chart:
            let chartSize = CGSize(
                width: min(540, max(320, pageSize.width - 80)),
                height: 330
            )
            let origin = CGPoint(
                x: max(20, min(location.x, pageSize.width - chartSize.width - 20)),
                y: max(PageMetrics.contentTop, min(location.y, pageSize.height - chartSize.height - 20))
            )
            if let id = workspace.addChart(at: origin, size: chartSize) {
                onEditChart(id)
            }

        case .graph:
            let graphSize = CGSize(
                width: min(540, max(330, pageSize.width - 80)),
                height: 380
            )
            let origin = CGPoint(
                x: max(20, min(location.x, pageSize.width - graphSize.width - 20)),
                y: max(PageMetrics.contentTop, min(location.y, pageSize.height - graphSize.height - 20))
            )
            if let id = workspace.addGraph(at: origin, size: graphSize) {
                onEditGraph(id)
            }

        case .select, .eraser, .lasso:
            workspace.clearSelection()

        default:
            break
        }
    }

    // MARK: Context menu

    @ViewBuilder
    private func canvasMenu(pageSize: CGSize) -> some View {
        Button("Insert Text") {
            insertText(at: canvasInsertionPoint())
        }
        Menu("Insert Callout") {
            ForEach(Workspace.CalloutStyle.allCases) { style in
                Button(style.title) {
                    insertCallout(style: style, at: canvasInsertionPoint())
                }
            }
        }
        Button("Insert Table") {
            insertTable(at: canvasInsertionPoint())
        }
        Button("Insert Chart") {
            insertChart(at: canvasInsertionPoint(), pageSize: pageSize)
        }
        Button("Insert Graph") {
            insertGraph(at: canvasInsertionPoint(), pageSize: pageSize)
        }
        Divider()
        Button("Paste") {
            workspace.pasteItem(at: canvasInsertionPoint())
        }
        .disabled(!workspace.canPasteItem)
        if let id = workspace.selectedItemID {
            Button("Copy") { workspace.copyItem(id: id) }
            Button("Cut") { workspace.cutItem(id: id) }
                .disabled(workspace.selectedItem?.isLocked == true)
            Button("Duplicate") { workspace.duplicateItem(id: id) }
            Button("Delete", role: .destructive) { workspace.deleteItem(id: id) }
                .disabled(workspace.selectedItem?.isLocked == true)
            Divider()
            if workspace.selectedItemIDs.count > 1 {
                Button("Group Selection") { workspace.groupSelection() }
                Button("Delete Selection", role: .destructive) { workspace.deleteSelectedItems() }
                    .disabled(workspace.selectedItems.allSatisfy(\.isLocked))
                Menu("Align") {
                    Button("Left") { workspace.alignSelection(.left) }
                    Button("Center") { workspace.alignSelection(.horizontalCenter) }
                    Button("Right") { workspace.alignSelection(.right) }
                    Button("Top") { workspace.alignSelection(.top) }
                    Button("Middle") { workspace.alignSelection(.verticalMiddle) }
                    Button("Bottom") { workspace.alignSelection(.bottom) }
                }
                Button("Distribute Horizontally") { workspace.distributeSelection(horizontal: true) }
                Button("Distribute Vertically") { workspace.distributeSelection(horizontal: false) }
            }
            if workspace.selectedItem?.groupID != nil {
                Button("Ungroup Selection") { workspace.ungroupSelection() }
            }
            Button(workspace.selectedItem?.isLocked == true ? "Unlock" : "Lock") {
                workspace.setLocked(id: id, workspace.selectedItem?.isLocked != true)
            }
        }
    }

    private func canvasInsertionPoint() -> CGPoint {
        if let selected = workspace.selectedItem {
            return CGPoint(
                x: workspace.layoutMargin,
                y: selected.y + selected.height + 24
            )
        }
        let contentBottom = workspace.activeDocument?.maxContentY ?? PageMetrics.contentTop
        return CGPoint(
            x: workspace.layoutMargin,
            y: max(PageMetrics.contentTop, contentBottom + 42)
        )
    }

    private func insertText(at point: CGPoint) {
        finishEditing()
        guard let id = workspace.addTextBox(at: point) else { return }
        beginEditingTextBox(id, checkpoint: false)
        scrollRequest = id
    }

    private func insertTable(
        at point: CGPoint? = nil,
        after anchorID: UUID? = nil
    ) {
        finishEditing()
        let target = point ?? (anchorID == nil ? canvasInsertionPoint() : nil)
        guard let id = workspace.addTable(at: target, after: anchorID) else { return }
        beginEditing(id, preserveScroll: false)
    }

    private func insertCallout(
        style: Workspace.CalloutStyle = .note,
        at point: CGPoint? = nil,
        after anchorID: UUID? = nil
    ) {
        finishEditing()
        let target = point ?? (anchorID == nil ? canvasInsertionPoint() : nil)
        guard let id = workspace.addCallout(style: style, at: target, after: anchorID) else { return }
        beginEditing(id, preserveScroll: false)
    }

    private func insertChart(
        at point: CGPoint? = nil,
        after anchorID: UUID? = nil,
        pageSize: CGSize
    ) {
        finishEditing()
        let chartSize = CGSize(
            width: min(540, max(320, pageSize.width - 80)),
            height: 330
        )
        let y: CGFloat
        if let anchorID,
           let anchor = workspace.activeDocument?.item(id: anchorID) {
            y = anchor.y + anchor.height + 24
        } else {
            y = (point ?? canvasInsertionPoint()).y
        }
        let origin = CGPoint(
            x: max(20, min(workspace.layoutMargin, pageSize.width - chartSize.width - 20)),
            y: max(PageMetrics.contentTop, min(y, pageSize.height - chartSize.height - 20))
        )
        guard let id = workspace.addChart(at: origin, size: chartSize) else { return }
        workspace.selectOnly(id)
        onEditChart(id)
    }

    private func insertGraph(
        at point: CGPoint? = nil,
        after anchorID: UUID? = nil,
        pageSize: CGSize
    ) {
        finishEditing()
        let graphSize = CGSize(
            width: min(540, max(330, pageSize.width - 80)),
            height: 380
        )
        let y: CGFloat
        if let anchorID,
           let anchor = workspace.activeDocument?.item(id: anchorID) {
            y = anchor.y + anchor.height + 24
        } else {
            y = (point ?? canvasInsertionPoint()).y
        }
        let origin = CGPoint(
            x: max(20, min(workspace.layoutMargin, pageSize.width - graphSize.width - 20)),
            y: max(PageMetrics.contentTop, min(y, pageSize.height - graphSize.height - 20))
        )
        guard let id = workspace.addGraph(at: origin, size: graphSize) else { return }
        workspace.selectOnly(id)
        onEditGraph(id)
    }

    // MARK: Keyboard

    private func installKeyboardMonitor() {
        guard keyMonitor == nil else { return }
        let workspace = self.workspace
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, workspace.isEditingText {
                // Let a field editor (search, title, table cell) handle its own
                // Escape instead of ending the prose session behind it.
                if let fieldEditor = NSApp.keyWindow?.firstResponder as? NSTextView,
                   fieldEditor.isFieldEditor {
                    return event
                }
                finishEditing()
                return nil
            }
            guard NSApp.keyWindow?.attachedSheet == nil,
                  NSApp.keyWindow?.sheetParent == nil else { return event }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Select a prose fragment and type `$` to wrap it in inline math.
            // With no selection the keystroke falls through to the editor, so
            // typing display delimiters is unaffected.
            if workspace.isEditingProse,
               !flags.contains(.command),
               !flags.contains(.control),
               !flags.contains(.option),
               event.characters == "$",
               MathTyping.wrapSelectionInInlineMath() {
                return nil
            }

            if flags.contains(.command),
               !flags.contains(.shift),
               event.charactersIgnoringModifiers?.lowercased() == "v",
               workspace.canPasteImage(from: .general) {
                let point = imagePastePoint()
                finishEditing()
                if workspace.pasteImage(from: .general, at: point) != nil {
                    return nil
                }
            }

            guard !workspace.isEditingText else { return event }
            guard NSApp.keyWindow?.firstResponder is NSTextView == false else { return event }

            // Tab and Shift-Tab traverse floating objects; paragraphs keep
            // their normal editing traversal.
            if event.keyCode == 48 {
                guard flags.intersection([.command, .control, .option]).isEmpty else { return event }
                workspace.cycleCanvasSelection(forward: !flags.contains(.shift))
                return nil
            }

            let arrowSteps: [UInt16: (Double, Double)] = [
                123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1),
            ]
            if let (dx, dy) = arrowSteps[event.keyCode], workspace.selectedItemID != nil {
                if flags.contains(.option) {
                    guard flags.intersection([.command, .control]).isEmpty else { return event }
                    let step = flags.contains(.shift) ? 10.0 : 4.0
                    workspace.resizeSelection(dx: dx * step, dy: dy * step)
                    return nil
                }
                guard flags.intersection([.command, .control, .option]).isEmpty else { return event }
                let step = flags.contains(.shift) ? 10.0 : 1.0
                workspace.nudgeSelection(dx: dx * step, dy: dy * step)
                return nil
            }

            guard flags.intersection([.command, .control, .option]).isEmpty else { return event }

            if event.keyCode == 51 || event.keyCode == 117 {
                if workspace.selectedItemID != nil {
                    workspace.deleteSelectedItem()
                    return nil
                }
                return event
            }

            if event.keyCode == 53 {
                if workspace.selectedItemID != nil || workspace.tool != .select {
                    workspace.clearSelection()
                    workspace.tool = .select
                    return nil
                }
                return event
            }

            guard let characters = event.charactersIgnoringModifiers?.lowercased() else { return event }
            if let tool = CanvasTool.allCases.first(where: { $0.shortcutKey == characters }) {
                workspace.tool = tool
                return nil
            }
            return event
        }
    }

    private func removeKeyboardMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

/// Kept in a separate modifier so SwiftUI's type checker does not have to
/// solve the whole paragraph/chart/graph/image/text-box builder at once.
private struct CanvasItemAccessibility: ViewModifier {
    let label: String
    let itemID: UUID
    @ObservedObject var workspace: Workspace
    var onEdit: (() -> Void)? = nil
    /// Prose becomes one readable element; charts and graphs keep their
    /// internal labels and controls available to VoiceOver.
    var flattensChildren = false

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: flattensChildren ? .ignore : .contain)
            .accessibilityLabel(label)
            .accessibilityAction { onEdit?() }
            .accessibilityActions {
                if let onEdit {
                    Button("Edit") { onEdit() }
                }
            }
            .accessibilityAction(named: "Move left") { workspace.nudgeItem(id: itemID, dx: -1, dy: 0) }
            .accessibilityAction(named: "Move right") { workspace.nudgeItem(id: itemID, dx: 1, dy: 0) }
            .accessibilityAction(named: "Move up") { workspace.nudgeItem(id: itemID, dx: 0, dy: -1) }
            .accessibilityAction(named: "Move down") { workspace.nudgeItem(id: itemID, dx: 0, dy: 1) }
            .accessibilityAction(named: "Make wider") { workspace.resizeItem(id: itemID, dx: 10, dy: 0) }
            .accessibilityAction(named: "Make narrower") { workspace.resizeItem(id: itemID, dx: -10, dy: 0) }
            .accessibilityAction(named: "Make taller") { workspace.resizeItem(id: itemID, dx: 0, dy: 10) }
            .accessibilityAction(named: "Make shorter") { workspace.resizeItem(id: itemID, dx: 0, dy: -10) }
            .accessibilityAction(named: "Select next object") { workspace.cycleCanvasSelection() }
            .accessibilityAction(named: "Lock or unlock") { workspace.toggleLock(id: itemID) }
    }
}

// MARK: - Page title

/// The note's name at the top of the sheet. Editing it renames the note file.
private struct PageTitleView: View {
    @ObservedObject var workspace: Workspace
    let width: CGFloat
    let onBeginEdit: () -> Void

    @State private var isEditing = false
    @State private var draft = ""
    @State private var hovering = false
    @FocusState private var focused: Bool

    private var title: String {
        let value = workspace.activeDocument?.title
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "Untitled" : value
    }

    var body: some View {
        Group {
            if isEditing {
                TextField("Untitled", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .focused($focused)
                    .onSubmit { commit() }
                    .onExitCommand { cancel() }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { commit() }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Theme.accent.opacity(0.07))
                    )
            } else {
                Text(title)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(hovering ? Theme.accent.opacity(0.06) : Color.clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { begin() }
                    .onHover { hovering = $0 }
                    .help("Click to rename this note")
                    .accessibilityLabel("Note title: \(title)")
                    .accessibilityHint("Activate to rename this note")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { begin() }
            }
        }
        .frame(width: width, height: 40, alignment: .leading)
    }

    private func begin() {
        onBeginEdit()
        draft = workspace.activeDocument?.title ?? ""
        isEditing = true
        DispatchQueue.main.async {
            focused = true
        }
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        focused = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        workspace.renameActiveNote(trimmed)
        draft = ""
    }

    private func cancel() {
        guard isEditing else { return }
        isEditing = false
        focused = false
        draft = ""
    }
}

// MARK: - Page scroll stability

/// The markdown editor reveals its caret in the enclosing page scroller when
/// it gains focus. That is useful for deliberate jumps, but it nudges the page
/// by a few points when a reader simply clicks visible text. Holding the scroll
/// origin briefly across the focus/layout hand-off keeps the page still.
@MainActor
final class PageScrollKeeper: ObservableObject {
    /// Visible page area in display points, with the page's origin at (0, 0).
    /// `null` until the page's scroll view has laid out.
    @Published private(set) var visibleRect: CGRect = .null
    private weak var scrollView: NSScrollView?
    private var boundsObserver: NSObjectProtocol?
    private var task: Task<Void, Never>?

    func attach(_ view: NSScrollView?) {
        guard let view, scrollView !== view else { return }
        scrollView = view
        view.contentView.postsBoundsChangedNotifications = true
        if let boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
        }
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: view.contentView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshVisibleRect()
            }
        }
        refreshVisibleRect()
    }

    /// Forgets the previous note's scroll position when the page is replaced.
    func reset() {
        visibleRect = .null
    }

    /// Smooth scrolling posts a bounds change per frame. Republishing only
    /// after a noticeable move keeps the canvas from rebuilding its window on
    /// every pixel; a screenful of overscan covers the quantisation.
    func refreshVisibleRect() {
        guard let scrollView else { return }
        let rect = scrollView.documentVisibleRect
        guard rect.width > 1, rect.height > 1 else { return }
        if visibleRect.isNull
            || abs(visibleRect.minY - rect.minY) >= 16
            || abs(visibleRect.width - rect.width) >= 0.5
            || abs(visibleRect.height - rect.height) >= 0.5 {
            visibleRect = rect
        }
    }

    func holdPosition() {
        guard let scrollView else { return }
        task?.cancel()
        let origin = scrollView.contentView.bounds.origin

        task = Task { @MainActor [weak self] in
            // Focus and text layout settle over a few runloop turns.
            for delay in [20_000_000, 60_000_000, 100_000_000, 140_000_000] as [UInt64] {
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled else { return }
                let current = scrollView.contentView.bounds.origin
                if abs(current.x - origin.x) > 0.5 || abs(current.y - origin.y) > 0.5 {
                    scrollView.contentView.scroll(to: origin)
                    scrollView.reflectScrolledClipView(scrollView.contentView)
                }
            }
            self?.task = nil
        }
    }
}

// MARK: - Render window

/// A long note creates a text view — in fact one per Markdown block — for every
/// paragraph. Building all of them takes seconds on a note with hundreds of
/// paragraphs, and every publish then re-diffs the whole set. The page's
/// absolute layout already comes from the document model, so the canvas can
/// leave out the item views that are outside the visible window without
/// changing the page size or the position of anything on it.
enum CanvasRenderWindow {
    /// Page rectangle to build views for, converted from the visible rectangle
    /// in display points. `overscan` is in page points and should cover at
    /// least one screenful so a scroll reveals content before the window moves.
    static func pageRect(displayRect: CGRect, scale: CGFloat, overscan: CGFloat) -> CGRect {
        guard scale > 0 else { return displayRect }
        let pageRect = CGRect(
            x: displayRect.minX / scale,
            y: displayRect.minY / scale,
            width: displayRect.width / scale,
            height: displayRect.height / scale
        )
        return pageRect.insetBy(dx: 0, dy: -max(0, overscan))
    }

    /// The items that intersect `rect`, plus anything pinned. An item with no
    /// measured extent cannot be tested for visibility, so it is kept rather
    /// than risking hidden live content.
    static func visible(
        _ items: [CanvasItem],
        in rect: CGRect,
        keeping pinned: Set<UUID>
    ) -> [CanvasItem] {
        items.filter { item in
            if pinned.contains(item.id) { return true }
            guard item.height > 0 else { return true }
            return rect.intersects(CGRect(
                x: item.x,
                y: item.y,
                width: max(item.width, 1),
                height: item.height
            ))
        }
    }
}

/// A zero-sized view whose only job is to find the NSScrollView hosting the
/// page. SwiftUI's ScrollView is backed by one, and the editor's caret reveal
/// targets it directly.
private struct PageScrollProbe: NSViewRepresentable {
    let onResolve: (NSScrollView?) -> Void

    func makeNSView(context: Context) -> ScrollProbeView {
        let view = ScrollProbeView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: ScrollProbeView, context: Context) {
        nsView.onResolve = onResolve
        nsView.resolve()
    }
}

private final class ScrollProbeView: NSView {
    var onResolve: ((NSScrollView?) -> Void)?
    private weak var reported: NSScrollView?

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        resolve()
    }

    override func layout() {
        super.layout()
        resolve()
    }

    func resolve() {
        guard let scrollView = enclosingScrollView else { return }
        guard reported !== scrollView else { return }
        reported = scrollView
        onResolve?(scrollView)
    }
}
