import AppKit
import SwiftUI

struct ImageMarkupTarget: Identifiable {
    let id: UUID
    let fileName: String
    let altText: String
}

/// A Markup-style image editor: pen, highlighter, shapes, text, eraser, crop,
/// and rotation, with its own undo history. Saving writes a new image into the
/// note's images folder and points the floating image object at it.
@MainActor
struct ImageMarkupView: View {
    let workspace: Workspace
    let target: ImageMarkupTarget
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ImageMarkupModel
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
                ImageMarkupCanvas(model: model)
                    .frame(minWidth: 760, minHeight: 420)
            } else {
                unavailable
            }
            Divider()
            footer
        }
        .frame(minWidth: 880, idealWidth: 980, minHeight: 620, idealHeight: 760)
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
        HStack(spacing: 12) {
            HStack(spacing: 2) {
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

            HStack(spacing: 5) {
                ForEach(MarkupPalette.colors, id: \.self) { hex in
                    colorSwatch(hex)
                }
            }

            Divider().frame(height: 20)

            HStack(spacing: 7) {
                Image(systemName: "scribble")
                    .inkFont(10)
                    .foregroundStyle(.secondary)
                Slider(value: $model.lineWidth, in: 1...14, step: 1)
                    .frame(width: 84)
                    .help("Stroke width")
            }

            Divider().frame(height: 20)

            HStack(spacing: 2) {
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
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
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
        .help(tool.helpText)
        .accessibilityLabel("\(tool.label) tool")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func colorSwatch(_ hex: String) -> some View {
        let selected = model.colorHex == hex
        return Button {
            model.colorHex = hex
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 17, height: 17)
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
        HStack(spacing: 12) {
            Text(model.tool.helpText)
                .inkFont(10.5)
                .foregroundStyle(.secondary)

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

    override func resetCursorRects() {
        super.resetCursorRects()
        guard model?.state != nil else { return }
        addCursorRect(bounds, cursor: model?.tool == .text ? .iBeam : .crosshair)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func imageRect(for state: MarkupState) -> CGRect {
        let available = bounds.insetBy(dx: 28, dy: 28)
        guard available.width > 1, available.height > 1,
              state.image.width > 0, state.image.height > 0 else { return .zero }
        let scale = min(
            available.width / CGFloat(state.image.width),
            available.height / CGFloat(state.image.height)
        )
        let size = CGSize(
            width: CGFloat(state.image.width) * scale,
            height: CGFloat(state.image.height) * scale
        )
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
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

        ImageMarkupRenderer.draw(state, in: rect)

        let scaleX = rect.width / CGFloat(state.image.width)
        let scaleY = rect.height / CGFloat(state.image.height)
        if let draft {
            ImageMarkupRenderer.draw(draft, in: rect, scaleX: scaleX, scaleY: scaleY)
        }

        drawCropOverlay(in: rect)

        NSColor.separatorColor.setStroke()
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 1
        border.stroke()
    }

    private func drawCropOverlay(in rect: CGRect) {
        guard let start = cropStart, let current = cropCurrent else { return }
        let crop = CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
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
        let rect = imageRect(for: state)
        guard rect.contains(location) else {
            if model.tool == .text { commitActiveText() }
            return
        }
        let point = imagePoint(location, state: state, in: rect)

        switch model.tool {
        case .pen, .highlighter:
            let isHighlighter = model.tool == .highlighter
            draft = .stroke(MarkupStroke(
                points: [point],
                colorHex: model.colorHex,
                width: CGFloat(model.lineWidth) * (isHighlighter ? 3.2 : 1),
                opacity: isHighlighter ? 0.38 : 1
            ))

        case .line, .arrow, .rectangle, .ellipse:
            guard let kind = model.tool.shapeKind else { return }
            draft = .shape(MarkupShape(
                kind: kind,
                start: point,
                end: point,
                colorHex: model.colorHex,
                width: CGFloat(model.lineWidth)
            ))

        case .eraser:
            model.beginEraseStroke()
            model.erase(at: point, radius: CGFloat(model.lineWidth) * 2.2)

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
        let rect = imageRect(for: state)
        let point = imagePoint(location, state: state, in: rect)

        switch model.tool {
        case .pen, .highlighter:
            guard case .stroke(var stroke) = draft else { return }
            if let last = stroke.points.last,
               hypot(last.x - point.x, last.y - point.y) < 0.35 {
                return
            }
            stroke.points.append(point)
            draft = .stroke(stroke)

        case .line, .arrow, .rectangle, .ellipse:
            guard case .shape(var shape) = draft else { return }
            shape.end = point
            draft = .shape(shape)

        case .eraser:
            model.erase(at: point, radius: CGFloat(model.lineWidth) * 2.2)

        case .crop:
            cropCurrent = location

        case .text:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let model, let state = model.state else { return }
        let rect = imageRect(for: state)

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
            let target = CGRect(
                x: min(start.x, current.x),
                y: min(start.y, current.y),
                width: abs(current.x - start.x),
                height: abs(current.y - start.y)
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

    // MARK: Text annotations

    private func beginText(at origin: CGPoint, state: MarkupState, in rect: CGRect) {
        guard let model else { return }
        let screenFontSize: CGFloat = 20
        let scaleY = rect.height / CGFloat(max(1, state.image.height))
        let imageFontSize = max(8, screenFontSize / max(0.05, scaleY))
        let location = viewPoint(origin, state: state, in: rect)

        let field = NSTextField(frame: NSRect(
            x: min(max(4, location.x - 2), max(4, bounds.maxX - 244)),
            y: min(max(4, location.y - 2), max(4, bounds.maxY - 32)),
            width: 240,
            height: 28
        ))
        field.font = .systemFont(ofSize: screenFontSize, weight: .semibold)
        field.textColor = NSColor(hex: model.colorHex)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "Text"
        field.delegate = self
        field.target = self
        field.action = #selector(commitTextAction)
        addSubview(field)

        activeTextField = field
        pendingText = (origin, imageFontSize, model.colorHex)
        window?.makeFirstResponder(field)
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
        if !value.isEmpty {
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

    func controlTextDidEndEditing(_ notification: Notification) {
        commitActiveText()
    }
}
