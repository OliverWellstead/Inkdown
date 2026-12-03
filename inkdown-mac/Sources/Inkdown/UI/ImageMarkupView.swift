import AppKit
import SwiftUI

struct ImageMarkupTarget: Identifiable {
    let id: UUID
    let fileName: String
    let altText: String
}

/// A layer-based image editor: pen, highlighter, shapes, text, eraser, crop,
/// rotation and flips, with blend modes, colour grading, zoom and pan, and its
/// own undo history. Saving writes a new image into the note's images folder
/// and points the floating image object at it.
@MainActor
struct ImageMarkupView: View {
    let workspace: Workspace
    let target: ImageMarkupTarget
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ImageMarkupModel
    @State private var inspectorTab: MarkupInspectorTab = .layers
    @State private var errorMessage: String?

    init(workspace: Workspace, target: ImageMarkupTarget, onSave: @escaping (String) -> Void) {
        self.workspace = workspace
        self.target = target
        self.onSave = onSave
        let image = workspace.repository.imageURL(named: target.fileName)
            .flatMap { ImageMarkupRenderer.loadImage(at: $0) }
        _model = StateObject(wrappedValue: ImageMarkupModel(image: image))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.state != nil {
                toolBar
                Divider()
                HStack(spacing: 0) {
                    ImageMarkupCanvas(model: model)
                        .frame(minWidth: 760, minHeight: 440)
                    Divider()
                    ImageMarkupInspector(model: model, tab: $inspectorTab)
                        .frame(width: 258)
                }
            } else {
                unavailable
            }
            Divider()
            footer
        }
        .frame(minWidth: 1120, idealWidth: 1240, minHeight: 700, idealHeight: 820)
        .background(Theme.chromeBackground)
        .alert(
            "Couldn’t Edit Image",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(0.13))
                Image(systemName: "pencil.tip.crop.circle")
                    .inkFont(15, weight: .medium)
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Markup")
                    .inkFont(15, weight: .semibold)
                Text(target.fileName)
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .inkFont(11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Close without saving")
            .accessibilityLabel("Close markup editor")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.bar)
    }

    private var toolBar: some View {
        HStack(spacing: 9) {
            HStack(spacing: 1) {
                ForEach(MarkupTool.allCases) { tool in
                    toolButton(tool)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )

            Divider().frame(height: 20)

            if model.tool == .crop {
                HStack(spacing: 6) {
                    Text("Aspect")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                    Picker("Crop aspect", selection: $model.cropAspect) {
                        ForEach(MarkupCropAspect.allCases) { aspect in
                            Text(aspect.label).tag(aspect)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 96)
                    .help("Crop aspect ratio")
                }
            } else {
                HStack(spacing: 4) {
                    ForEach(MarkupPalette.colors, id: \.self) { hex in
                        colorSwatch(hex)
                    }

                    ColorPicker(
                        "Custom markup colour",
                        selection: Binding(
                            get: { Color(hex: model.colorHex) },
                            set: { newValue in
                                if let hex = newValue.hexString {
                                    model.useColor(hex)
                                }
                            }
                        ),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                    .frame(width: 25)
                    .help("Custom markup colour")
                }
            }

            Divider().frame(height: 20)

            HStack(spacing: 1) {
                iconButton("arrow.uturn.backward", help: "Undo (⌘Z)") {
                    model.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)

                iconButton("arrow.uturn.forward", help: "Redo (⇧⌘Z)") {
                    model.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)

                iconButton("rotate.left", help: "Rotate left") {
                    model.rotate(clockwise: false)
                }
                iconButton("rotate.right", help: "Rotate right") {
                    model.rotate(clockwise: true)
                }
                iconButton("arrow.left.and.right", help: "Flip horizontally") {
                    model.flip(horizontal: true)
                }
                iconButton("arrow.up.and.down", help: "Flip vertically") {
                    model.flip(horizontal: false)
                }
            }

            Divider().frame(height: 20)

            HStack(spacing: 1) {
                iconButton("minus.magnifyingglass", help: "Zoom out (⌘−)") {
                    model.zoomOut()
                }
                .disabled(model.zoom <= 1)

                Button {
                    model.zoomToFit()
                } label: {
                    Text(model.zoom <= 1.001 ? "Fit" : zoomLabel)
                        .inkFont(9.5, weight: .medium)
                        .foregroundStyle(Color.secondary)
                        .frame(width: 38, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Fit image to the window (⌘0)")
                .accessibilityLabel("Zoom to fit")

                iconButton("plus.magnifyingglass", help: "Zoom in (⌘+)") {
                    model.zoomIn()
                }
                .disabled(model.zoom >= ImageMarkupModel.maximumZoom)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private var zoomLabel: String {
        let value = model.zoom
        return value < 10 && value != value.rounded()
            ? String(format: "%.1f×", value)
            : "\(Int(value.rounded()))×"
    }

    private func toolButton(_ tool: MarkupTool) -> some View {
        let selected = model.tool == tool
        return Button {
            model.tool = tool
        } label: {
            Image(systemName: tool.symbol)
                .inkFont(12.5, weight: .medium)
                .foregroundStyle(selected ? Theme.accent : Color.secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Theme.accent.opacity(0.14) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("\(tool.helpText) (\(tool.shortcut))")
        .accessibilityLabel("\(tool.label) tool")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func colorSwatch(_ hex: String) -> some View {
        let selected = model.colorHex == hex
        return Button {
            model.useColor(hex)
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 16, height: 16)
                .overlay(
                    Circle().strokeBorder(
                        hex == "#FFFFFF" ? Color.black.opacity(0.22) : Color.clear,
                        lineWidth: 0.8
                    )
                )
                .padding(3)
                .background(
                    Circle().strokeBorder(
                        selected ? Theme.accent : Color.clear,
                        lineWidth: 1.8
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Use \(MarkupPalette.name(for: hex).lowercased()) for markup")
        .accessibilityLabel("Markup colour: \(MarkupPalette.name(for: hex))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .inkFont(11.5, weight: .medium)
                .foregroundStyle(Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var unavailable: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.badge.exclamationmark")
                .inkFont(28, weight: .light)
                .foregroundStyle(.secondary)
            Text("This image could not be opened.")
                .inkFont(13, weight: .semibold)
            Text("The file may be missing, or its format may not be editable.")
                .inkFont(11)
                .foregroundStyle(.secondary)
            Text(target.fileName)
                .inkFont(10, design: .monospaced)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(model.tool.helpText)
                .inkFont(10.5)
                .foregroundStyle(.secondary)

            if model.state != nil {
                Text("·")
                    .inkFont(10)
                    .foregroundStyle(.tertiary)
                Text(model.selectedLayerName)
                    .inkFont(10)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            if model.state != nil {
                Text("\(Int(model.imagePixelSize.width)) × \(Int(model.imagePixelSize.height)) px")
                    .inkFont(10)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }

            Button("Cancel") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button("Done") {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(model.state == nil)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func save() {
        // A text annotation that is still being typed lives in an NSTextField;
        // ending the edit commits it before the image is flattened.
        NSApp.keyWindow?.makeFirstResponder(nil)
        model.endContinuousEdit()
        guard let data = model.pngData() else {
            errorMessage = "The marked-up image could not be rendered."
            return
        }
        do {
            let name = try workspace.repository.storeImage(data)
            onSave(name)
            dismiss()
        } catch {
            errorMessage = "The marked-up image could not be saved: \(error.localizedDescription)"
        }
    }
}

// MARK: - Canvas

private struct ImageMarkupCanvas: NSViewRepresentable {
    @ObservedObject var model: ImageMarkupModel

    func makeNSView(context: Context) -> ImageMarkupCanvasView {
        let view = ImageMarkupCanvasView()
        view.model = model
        return view
    }

    func updateNSView(_ view: ImageMarkupCanvasView, context: Context) {
        view.model = model
        view.applyModelZoom()
        view.invalidateCursor()
        view.needsDisplay = true
    }
}

private final class ImageMarkupCanvasView: NSView, NSTextFieldDelegate {
    var model: ImageMarkupModel?
    private var draft: MarkupAnnotation?
    private var cropStart: CGPoint?
    private var cropCurrent: CGPoint?
    private var activeTextField: NSTextField?
    private var pendingText: (origin: CGPoint, fontSize: CGFloat, colorHex: String)?
    private var appliedZoom: CGFloat = 1
    private var pan = CGSize.zero
    private var panStart: CGPoint?
    private var panOrigin = CGSize.zero
    private var isSpaceDown = false
    private var lastStrokeViewPoint: CGPoint?
    private var displayScale: CGFloat = 1
    private var dragLastPoint: CGPoint?
    private var editingText = false
    private var resizeHandle: MarkupResizeHandle?
    private var resizeStartBounds: CGRect?
    private var resizeStartAnnotation: MarkupAnnotation?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func invalidateCursor() {
        window?.invalidateCursorRects(for: self)
    }

    /// Applies zoom changes that came from the tool bar or a keyboard shortcut.
    /// Pinch and ⌘-scroll update `appliedZoom` themselves so they can keep the
    /// point under the pointer fixed.
    func applyModelZoom() {
        guard let model, abs(model.zoom - appliedZoom) > 0.0001 else { return }
        appliedZoom = model.zoom
        if model.zoom <= 1.0001 {
            pan = .zero
        } else if let state = model.state {
            pan = clampedPan(pan, imageSize: scaledImageSize(for: state))
        }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        if let state = model?.state {
            pan = clampedPan(pan, imageSize: scaledImageSize(for: state))
        }
        needsDisplay = true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard model?.state != nil else { return }
        let cursor: NSCursor
        if panStart != nil {
            cursor = .closedHand
        } else if isSpaceDown {
            cursor = .openHand
        } else if model?.tool == .text {
            cursor = .iBeam
        } else if model?.tool == .select {
            cursor = .arrow
        } else {
            cursor = .crosshair
        }
        addCursorRect(bounds, cursor: cursor)

        if let model, model.tool == .select, model.canEditSelectedLayer,
           model.selection != nil, let annotation = model.selectedAnnotation,
           let state = model.state {
            let rect = imageRect(for: state)
            let outline = annotation.bounds.insetBy(
                dx: -3 / max(0.01, displayScale),
                dy: -3 / max(0.01, displayScale)
            )
            for handle in selectionHandles(for: annotation) {
                let center = viewPoint(handle.center(in: outline), state: state, in: rect)
                let cursor: NSCursor
                if handle == .left || handle == .right {
                    cursor = .resizeLeftRight
                } else if handle == .top || handle == .bottom {
                    cursor = .resizeUpDown
                } else {
                    cursor = .crosshair
                }
                addCursorRect(
                    CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12),
                    cursor: cursor
                )
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func imageRect(for state: MarkupState) -> CGRect {
        let available = bounds.insetBy(dx: 28, dy: 28)
        guard available.width > 1, available.height > 1,
              state.image.width > 0, state.image.height > 0 else { return .zero }
        let fitted = min(
            available.width / CGFloat(state.image.width),
            available.height / CGFloat(state.image.height)
        )
        let scale = fitted * min(max(model?.zoom ?? 1, 1), ImageMarkupModel.maximumZoom)
        displayScale = scale
        let size = CGSize(
            width: CGFloat(state.image.width) * scale,
            height: CGFloat(state.image.height) * scale
        )
        let offset = clampedPan(pan, imageSize: size)
        return CGRect(
            x: bounds.midX - size.width / 2 + offset.width,
            y: bounds.midY - size.height / 2 + offset.height,
            width: size.width,
            height: size.height
        )
    }

    private func scaledImageSize(for state: MarkupState) -> CGSize {
        let available = bounds.insetBy(dx: 28, dy: 28)
        guard available.width > 1, available.height > 1,
              state.image.width > 0, state.image.height > 0 else { return .zero }
        let fitted = min(
            available.width / CGFloat(state.image.width),
            available.height / CGFloat(state.image.height)
        )
        let scale = fitted * min(max(model?.zoom ?? 1, 1), ImageMarkupModel.maximumZoom)
        return CGSize(
            width: CGFloat(state.image.width) * scale,
            height: CGFloat(state.image.height) * scale
        )
    }

    /// Keeps the picture centred when it fits and stops panning once an edge is
    /// flush with the canvas.
    private func clampedPan(_ pan: CGSize, imageSize: CGSize) -> CGSize {
        let slackX = max(0, (imageSize.width - bounds.width) / 2)
        let slackY = max(0, (imageSize.height - bounds.height) / 2)
        return CGSize(
            width: min(max(-slackX, pan.width), slackX),
            height: min(max(-slackY, pan.height), slackY)
        )
    }

    private func imagePoint(_ viewPoint: CGPoint, state: MarkupState, in rect: CGRect) -> CGPoint {
        let width = CGFloat(state.image.width)
        let height = CGFloat(state.image.height)
        let x = (viewPoint.x - rect.minX) / max(1, rect.width) * width
        let y = (viewPoint.y - rect.minY) / max(1, rect.height) * height
        return CGPoint(
            x: min(max(0, x), width),
            y: min(max(0, y), height)
        )
    }

    private func viewPoint(_ imagePoint: CGPoint, state: MarkupState, in rect: CGRect) -> CGPoint {
        CGPoint(
            x: rect.minX + imagePoint.x / CGFloat(max(1, state.image.width)) * rect.width,
            y: rect.minY + imagePoint.y / CGFloat(max(1, state.image.height)) * rect.height
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        guard let model, let state = model.state else { return }
        let rect = imageRect(for: state)
        guard rect.width > 0, rect.height > 0 else { return }

        // Draw the draft as part of its layer so live previews respect the
        // layer's blend mode and opacity.
        var preview = state
        if let draft,
           let id = model.selectedLayerID,
           let index = preview.layers.firstIndex(where: { $0.id == id }) {
            preview.layers[index].annotations.append(draft)
        }
        ImageMarkupRenderer.draw(
            preview,
            in: rect,
            baseImage: model.previewBaseImage
        )

        drawSelection(in: rect, state: state)
        drawCropOverlay(in: rect, state: state)

        NSColor.separatorColor.setStroke()
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 1
        border.stroke()

        drawZoomBadge()
    }

    private func drawZoomBadge() {
        guard model?.zoom ?? 1 > 1.0001 else { return }
        let text = "\(Int((displayScale * 100).rounded()))%"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let badge = CGRect(
            x: bounds.minX + 12,
            y: bounds.maxY - size.height - 18,
            width: size.width + 16,
            height: size.height + 6
        )
        NSColor.controlBackgroundColor.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(
            at: CGPoint(x: badge.minX + 8, y: badge.minY + 3),
            withAttributes: attributes
        )
    }

    private func drawSelection(in rect: CGRect, state: MarkupState) {
        guard let model, model.tool == .select, model.selection != nil,
              let annotation = model.selectedAnnotation else { return }
        let box = annotation.bounds
        guard box.width > 0, box.height > 0 else { return }
        let scaleX = rect.width / CGFloat(max(1, state.image.width))
        let scaleY = rect.height / CGFloat(max(1, state.image.height))
        let outline = box.insetBy(
            dx: -3 / max(0.01, scaleX),
            dy: -3 / max(0.01, scaleY)
        )
        let viewBox = CGRect(
            x: rect.minX + outline.minX * scaleX,
            y: rect.minY + outline.minY * scaleY,
            width: outline.width * scaleX,
            height: outline.height * scaleY
        )
        NSColor.controlAccentColor.setStroke()
        let path = NSBezierPath(rect: viewBox)
        path.lineWidth = 1.5
        path.setLineDash([5, 3], count: 2, phase: 0)
        path.stroke()

        guard model.canEditSelectedLayer else { return }
        for handle in selectionHandles(for: annotation) {
            let center = viewPoint(handle.center(in: outline), state: state, in: rect)
            let handleRect = CGRect(
                x: center.x - 4,
                y: center.y - 4,
                width: 8,
                height: 8
            )
            let shape = NSBezierPath(
                roundedRect: handleRect,
                xRadius: 1.5,
                yRadius: 1.5
            )
            NSColor.white.setFill()
            shape.fill()
            NSColor.controlAccentColor.setStroke()
            shape.lineWidth = 1.2
            shape.stroke()
        }
    }

    /// Text has one intrinsic line size, so it only shows corner handles and
    /// always scales proportionally.
    private func selectionHandles(for annotation: MarkupAnnotation) -> [MarkupResizeHandle] {
        if annotation.isText {
            return [.topLeft, .topRight, .bottomRight, .bottomLeft]
        }
        return MarkupResizeHandle.allCases
    }

    private func hitResizeHandle(
        at location: CGPoint,
        annotation: MarkupAnnotation,
        state: MarkupState,
        in rect: CGRect
    ) -> MarkupResizeHandle? {
        let outline = annotation.bounds.insetBy(
            dx: -3 / max(0.01, displayScale),
            dy: -3 / max(0.01, displayScale)
        )
        for handle in selectionHandles(for: annotation) {
            let center = viewPoint(handle.center(in: outline), state: state, in: rect)
            if abs(location.x - center.x) <= 6, abs(location.y - center.y) <= 6 {
                return handle
            }
        }
        return nil
    }

    private func cropRatio(for state: MarkupState) -> CGFloat? {
        model?.cropAspect.ratio(for: CGSize(
            width: state.image.width,
            height: state.image.height
        ))
    }

    private func drawCropOverlay(in rect: CGRect, state: MarkupState) {
        guard let start = cropStart, let current = cropCurrent else { return }
        let crop = MarkupCropAspect.rect(
            from: start,
            to: current,
            ratio: cropRatio(for: state)
        ).intersection(rect)
        guard crop.width > 1, crop.height > 1 else { return }

        let mask = NSBezierPath(rect: rect)
        mask.append(NSBezierPath(rect: crop))
        mask.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        mask.fill()

        NSColor.white.setStroke()
        let border = NSBezierPath(rect: crop)
        border.lineWidth = 1.5
        border.setLineDash([5, 4], count: 2, phase: 0)
        border.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let wasEditingText = activeTextField != nil
        window?.makeFirstResponder(self)
        guard let model, let state = model.state else { return }
        let location = convert(event.locationInWindow, from: nil)
        if isSpaceDown {
            panStart = location
            panOrigin = pan
            NSCursor.closedHand.set()
            return
        }
        let rect = imageRect(for: state)
        guard rect.contains(location) else {
            if model.tool == .text { commitActiveText() }
            return
        }

        if model.tool != .crop, model.tool != .select, !model.canEditSelectedLayer {
            NSSound.beep()
            return
        }

        let point = imagePoint(location, state: state, in: rect)
        let scale = max(0.05, displayScale)

        switch model.tool {
        case .select:
            if model.canEditSelectedLayer,
               model.selection != nil,
               let annotation = model.selectedAnnotation,
               let handle = hitResizeHandle(
                   at: location,
                   annotation: annotation,
                   state: state,
                   in: rect
               ) {
                resizeHandle = handle
                resizeStartBounds = annotation.bounds
                resizeStartAnnotation = annotation
                model.beginContinuousEdit()
                return
            }
            model.selectAnnotation(at: point, tolerance: 6 / scale)
            if event.clickCount == 2,
               model.selectedText != nil,
               model.canEditSelectedLayer {
                beginEditingSelectedText(state: state, in: rect)
                return
            }
            if model.selection != nil {
                dragLastPoint = point
                model.beginContinuousEdit()
            }

        case .pen, .highlighter:
            let isHighlighter = model.tool == .highlighter
            let opacity = isHighlighter
                ? min(1, max(0.04, CGFloat(model.brushOpacity) * 0.45))
                : max(0.02, min(1, CGFloat(model.brushOpacity)))
            lastStrokeViewPoint = location
            draft = .stroke(MarkupStroke(
                points: [point],
                colorHex: model.colorHex,
                width: CGFloat(model.lineWidth) / scale * (isHighlighter ? 3.2 : 1),
                opacity: opacity
            ))

        case .line, .arrow, .rectangle, .ellipse:
            guard let kind = model.tool.shapeKind else { return }
            draft = .shape(MarkupShape(
                kind: kind,
                start: point,
                end: point,
                colorHex: model.colorHex,
                width: CGFloat(model.lineWidth) / scale,
                isFilled: model.shapeFilled && (kind == .rectangle || kind == .ellipse)
            ))

        case .eraser:
            model.beginEraseStroke()
            model.erase(at: point, radius: CGFloat(model.lineWidth) / scale * 1.8)

        case .crop:
            cropStart = location
            cropCurrent = location

        case .text:
            // A click that ends text editing should not immediately start the
            // next annotation; the reader can click again when they mean it.
            if wasEditingText {
                return
            }
            beginText(at: point, state: state, in: rect)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model, let state = model.state else { return }
        let location = convert(event.locationInWindow, from: nil)
        if let panStart {
            pan = clampedPan(
                CGSize(
                    width: panOrigin.width + location.x - panStart.x,
                    height: panOrigin.height + location.y - panStart.y
                ),
                imageSize: scaledImageSize(for: state)
            )
            needsDisplay = true
            return
        }
        let rect = imageRect(for: state)
        let point = imagePoint(location, state: state, in: rect)
        let scale = max(0.05, displayScale)

        switch model.tool {
        case .select:
            if let handle = resizeHandle,
               let startBounds = resizeStartBounds,
               let startAnnotation = resizeStartAnnotation {
                let uniform = event.modifierFlags.contains(.shift)
                    || startAnnotation.isText
                let target = handle.resizedBounds(
                    from: startBounds,
                    to: point,
                    uniform: uniform
                )
                model.replaceSelection(
                    with: startAnnotation.scaled(from: startBounds, to: target)
                )
                needsDisplay = true
                return
            }
            guard let dragLastPoint, model.selection != nil else { return }
            let delta = CGPoint(
                x: point.x - dragLastPoint.x,
                y: point.y - dragLastPoint.y
            )
            self.dragLastPoint = point
            model.moveSelection(by: delta)

        case .pen, .highlighter:
            guard case .stroke(var stroke) = draft else { return }
            if let last = lastStrokeViewPoint,
               hypot(last.x - location.x, last.y - location.y) < 1.2 {
                return
            }
            lastStrokeViewPoint = location
            stroke.points.append(point)
            draft = .stroke(stroke)

        case .line, .arrow, .rectangle, .ellipse:
            guard case .shape(var shape) = draft else { return }
            shape.end = point
            draft = .shape(shape)

        case .eraser:
            model.erase(at: point, radius: CGFloat(model.lineWidth) / scale * 1.8)

        case .crop:
            cropCurrent = location

        case .text:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if panStart != nil {
            panStart = nil
            lastStrokeViewPoint = nil
            invalidateCursor()
            return
        }
        guard let model, let state = model.state else { return }
        let rect = imageRect(for: state)
        lastStrokeViewPoint = nil
        if model.tool == .select {
            dragLastPoint = nil
            resizeHandle = nil
            resizeStartBounds = nil
            resizeStartAnnotation = nil
            model.endContinuousEdit()
        }

        if let draft {
            switch draft {
            case .stroke(let stroke):
                if !stroke.points.isEmpty {
                    model.commit(.stroke(stroke))
                }
            case .shape(let shape):
                let dx = shape.end.x - shape.start.x
                let dy = shape.end.y - shape.start.y
                if hypot(dx, dy) >= 2 {
                    model.commit(.shape(shape))
                }
            case .text:
                break
            }
            self.draft = nil
        }

        if model.tool == .crop, let start = cropStart, let current = cropCurrent {
            commitActiveText()
            let target = MarkupCropAspect.rect(
                from: start,
                to: current,
                ratio: cropRatio(for: state)
            ).intersection(rect)
            if target.width >= 8, target.height >= 8 {
                let origin = imagePoint(
                    CGPoint(x: target.minX, y: target.minY),
                    state: state,
                    in: rect
                )
                let end = imagePoint(
                    CGPoint(x: target.maxX, y: target.maxY),
                    state: state,
                    in: rect
                )
                model.crop(to: CGRect(
                    x: origin.x,
                    y: origin.y,
                    width: end.x - origin.x,
                    height: end.y - origin.y
                ))
                model.tool = .pen
            }
        }

        cropStart = nil
        cropCurrent = nil
        needsDisplay = true
    }

    // MARK: Zoom and pan

    override func scrollWheel(with event: NSEvent) {
        guard let state = model?.state else {
            super.scrollWheel(with: event)
            return
        }
        if event.modifierFlags.contains(.option) {
            zoom(
                by: exp(event.scrollingDeltaY * 0.02),
                around: convert(event.locationInWindow, from: nil)
            )
            return
        }
        // Scrolling moves the picture once it is larger than the canvas.
        let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        pan = clampedPan(
            CGSize(
                width: pan.width + event.scrollingDeltaX * multiplier,
                height: pan.height + event.scrollingDeltaY * multiplier
            ),
            imageSize: scaledImageSize(for: state)
        )
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        zoom(
            by: 1 + event.magnification,
            around: convert(event.locationInWindow, from: nil)
        )
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2, model?.state != nil else {
            super.otherMouseDown(with: event)
            return
        }
        beginPan(at: convert(event.locationInWindow, from: nil))
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard panStart != nil else {
            super.otherMouseDragged(with: event)
            return
        }
        updatePan(to: convert(event.locationInWindow, from: nil))
    }

    override func otherMouseUp(with event: NSEvent) {
        guard panStart != nil else {
            super.otherMouseUp(with: event)
            return
        }
        panStart = nil
        invalidateCursor()
    }

    private func beginPan(at location: CGPoint) {
        panStart = location
        panOrigin = pan
        NSCursor.closedHand.set()
    }

    private func updatePan(to location: CGPoint) {
        guard let state = model?.state, let panStart else { return }
        pan = clampedPan(
            CGSize(
                width: panOrigin.width + location.x - panStart.x,
                height: panOrigin.height + location.y - panStart.y
            ),
            imageSize: scaledImageSize(for: state)
        )
        needsDisplay = true
    }

    private func zoom(by factor: CGFloat, around point: CGPoint) {
        guard let model, let state = model.state else { return }
        let target = min(ImageMarkupModel.maximumZoom, max(1, model.zoom * factor))
        guard abs(target - model.zoom) > 0.0001 else { return }

        // Keep the image point under the pointer in place while the scale changes.
        let before = imageRect(for: state)
        let oldScale = max(0.0001, before.width / CGFloat(state.image.width))
        let imagePoint = CGPoint(
            x: (point.x - before.minX) / oldScale,
            y: (point.y - before.minY) / oldScale
        )

        appliedZoom = target
        model.setZoom(target)

        let size = scaledImageSize(for: state)
        let newScale = size.width / CGFloat(state.image.width)
        pan = CGSize(
            width: point.x - imagePoint.x * newScale - (bounds.midX - size.width / 2),
            height: point.y - imagePoint.y * newScale - (bounds.midY - size.height / 2)
        )
        pan = clampedPan(pan, imageSize: size)
        invalidateCursor()
        needsDisplay = true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

        if flags == .command {
            switch characters {
            case "+", "=":
                zoom(by: 1.25, around: CGPoint(x: bounds.midX, y: bounds.midY))
            case "-", "_":
                zoom(by: 0.8, around: CGPoint(x: bounds.midX, y: bounds.midY))
            case "0":
                model?.zoomToFit()
                pan = .zero
                appliedZoom = 1
                needsDisplay = true
            case "d":
                if model?.selection != nil {
                    let step = 16 / max(0.05, displayScale)
                    model?.duplicateSelection(offset: CGPoint(x: step, y: step))
                    needsDisplay = true
                }
            default:
                super.keyDown(with: event)
            }
            return
        }

        if (flags.isEmpty || flags == .shift),
           let direction = Self.nudgeDirection(for: event.keyCode) {
            guard model?.selection != nil else {
                super.keyDown(with: event)
                return
            }
            let step = (flags == .shift ? 10 : 1) / max(0.05, displayScale)
            model?.beginContinuousEdit()
            model?.moveSelection(by: CGPoint(
                x: direction.x * step,
                y: direction.y * step
            ))
            model?.endContinuousEdit()
            needsDisplay = true
            return
        }

        if flags.isEmpty,
           event.keyCode == 51 || event.keyCode == 117,
           model?.selection != nil {
            model?.deleteSelection()
            needsDisplay = true
            return
        }

        guard flags.isEmpty else {
            super.keyDown(with: event)
            return
        }

        if characters == " " {
            isSpaceDown = true
            invalidateCursor()
            return
        }

        if let tool = MarkupTool.allCases.first(where: {
            $0.shortcut.lowercased() == characters
        }) {
            model?.tool = tool
            invalidateCursor()
            return
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if (event.charactersIgnoringModifiers ?? "") == " " {
            isSpaceDown = false
            invalidateCursor()
            return
        }
        super.keyUp(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if cropStart != nil || cropCurrent != nil {
            cropStart = nil
            cropCurrent = nil
            needsDisplay = true
            return
        }
        if draft != nil {
            draft = nil
            needsDisplay = true
            return
        }
        if activeTextField != nil {
            cancelActiveText()
            return
        }
        if model?.selection != nil {
            model?.clearSelection()
            needsDisplay = true
            return
        }
        super.cancelOperation(sender)
    }

    private static func nudgeDirection(for keyCode: UInt16) -> CGPoint? {
        switch keyCode {
        case 123: CGPoint(x: -1, y: 0)
        case 124: CGPoint(x: 1, y: 0)
        case 125: CGPoint(x: 0, y: 1)
        case 126: CGPoint(x: 0, y: -1)
        default: nil
        }
    }

    // MARK: Text annotations

    private func beginText(at origin: CGPoint, state: MarkupState, in rect: CGRect) {
        guard let model else { return }
        let screenFontSize: CGFloat = 20
        let scaleY = rect.height / CGFloat(max(1, state.image.height))
        let imageFontSize = max(8, screenFontSize / max(0.05, scaleY))
        let location = viewPoint(origin, state: state, in: rect)

        let field = makeTextField(
            at: location,
            fontSize: screenFontSize,
            colorHex: model.colorHex,
            value: ""
        )
        activeTextField = field
        pendingText = (origin, imageFontSize, model.colorHex)
        editingText = false
        window?.makeFirstResponder(field)
    }

    private func beginEditingSelectedText(state: MarkupState, in rect: CGRect) {
        guard let model, let text = model.selectedText else { return }
        let scaleY = rect.height / CGFloat(max(1, state.image.height))
        let screenFontSize = max(12, text.fontSize * scaleY)
        let location = viewPoint(text.origin, state: state, in: rect)
        let field = makeTextField(
            at: location,
            fontSize: screenFontSize,
            colorHex: text.colorHex,
            value: text.text
        )
        activeTextField = field
        pendingText = (text.origin, text.fontSize, text.colorHex)
        editingText = true
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    private func makeTextField(
        at location: CGPoint,
        fontSize: CGFloat,
        colorHex: String,
        value: String
    ) -> NSTextField {
        let height = max(28, fontSize + 8)
        let field = NSTextField(frame: NSRect(
            x: min(max(4, location.x - 2), max(4, bounds.maxX - 244)),
            y: min(max(4, location.y - 2), max(4, bounds.maxY - height - 4)),
            width: 240,
            height: height
        ))
        field.stringValue = value
        field.font = .systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = NSColor(hex: colorHex)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "Text"
        field.delegate = self
        field.target = self
        field.action = #selector(commitTextAction)
        addSubview(field)
        return field
    }

    @objc private func commitTextAction() {
        commitActiveText()
    }

    private func commitActiveText() {
        guard let field = activeTextField, let pending = pendingText else { return }
        activeTextField = nil
        pendingText = nil
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.delegate = nil
        field.removeFromSuperview()
        if editingText {
            editingText = false
            model?.replaceSelectedText(with: value)
        } else if !value.isEmpty {
            model?.commit(.text(MarkupText(
                text: value,
                origin: pending.origin,
                fontSize: pending.fontSize,
                colorHex: pending.colorHex
            )))
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    private func cancelActiveText() {
        guard let field = activeTextField else { return }
        activeTextField = nil
        pendingText = nil
        editingText = false
        field.delegate = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitActiveText()
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else {
            return false
        }
        cancelActiveText()
        return true
    }
}
