import AppKit
import CoreImage
import SwiftUI

/// The tools available in the image Markup sheet. The vocabulary follows the
/// macOS Markup toolbar: ink, highlighter, shapes, text, eraser, and crop.
enum MarkupTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case pen
    case highlighter
    case eraser
    case line
    case arrow
    case rectangle
    case ellipse
    case text
    case crop

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: "Select"
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .eraser: "Eraser"
        case .line: "Line"
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .text: "Text"
        case .crop: "Crop"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .text: "textformat"
        case .crop: "crop"
        }
    }

    var helpText: String {
        switch self {
        case .select: "Select markup to move, resize, nudge, duplicate, or delete"
        case .pen: "Draw freehand ink on the image"
        case .highlighter: "Swipe translucent highlighter over the image"
        case .eraser: "Erase markup on the active layer"
        case .line: "Draw a straight line"
        case .arrow: "Draw an arrow"
        case .rectangle: "Draw a rectangle"
        case .ellipse: "Draw an ellipse"
        case .text: "Click the image to add text"
        case .crop: "Drag a rectangle to crop the image"
        }
    }

    var isFreehand: Bool { self == .pen || self == .highlighter }

    /// Single-key shortcut available while the canvas has focus.
    var shortcut: String {
        switch self {
        case .select: "V"
        case .pen: "P"
        case .highlighter: "H"
        case .eraser: "E"
        case .line: "L"
        case .arrow: "A"
        case .rectangle: "R"
        case .ellipse: "O"
        case .text: "T"
        case .crop: "C"
        }
    }

    var shapeKind: MarkupShapeKind? {
        switch self {
        case .line: .line
        case .arrow: .arrow
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        default: nil
        }
    }
}

/// The macOS Markup ink palette. The first swatch is ink, the second paper,
/// then the familiar annotation colours.
enum MarkupPalette {
    static let colors = [
        "#111111", "#FFFFFF", "#FF3B30", "#FF9500",
        "#FFCC00", "#34C759", "#007AFF", "#AF52DE",
    ]

    /// Readable VoiceOver names instead of raw hex values.
    static func name(for hex: String) -> String {
        switch hex.uppercased() {
        case "#111111": "Black"
        case "#FFFFFF": "White"
        case "#FF3B30": "Red"
        case "#FF9500": "Orange"
        case "#FFCC00": "Yellow"
        case "#34C759": "Green"
        case "#007AFF": "Blue"
        case "#AF52DE": "Purple"
        default: hex
        }
    }
}

enum MarkupShapeKind: String, Sendable {
    case line
    case arrow
    case rectangle
    case ellipse
}

struct MarkupStroke: Equatable {
    var points: [CGPoint]
    var colorHex: String
    var width: CGFloat
    /// Highlighter strokes are translucent; pen strokes use 1.
    var opacity: CGFloat
}

struct MarkupShape: Equatable {
    var kind: MarkupShapeKind
    var start: CGPoint
    var end: CGPoint
    var colorHex: String
    var width: CGFloat
    /// Rectangles and ellipses can be filled as well as stroked.
    var isFilled: Bool = false
}

struct MarkupText: Equatable {
    var text: String
    /// Top-left corner of the text, in image pixels.
    var origin: CGPoint
    var fontSize: CGFloat
    var colorHex: String
}

enum MarkupAnnotation: Equatable {
    case stroke(MarkupStroke)
    case shape(MarkupShape)
    case text(MarkupText)
}

// MARK: - Layers

enum MarkupBlendMode: String, CaseIterable, Identifiable, Sendable {
    case normal
    case multiply
    case screen
    case overlay
    case softLight
    case hardLight
    case difference
    case luminosity

    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .multiply: "Multiply"
        case .screen: "Screen"
        case .overlay: "Overlay"
        case .softLight: "Soft Light"
        case .hardLight: "Hard Light"
        case .difference: "Difference"
        case .luminosity: "Luminosity"
        }
    }

    var cgBlendMode: CGBlendMode {
        switch self {
        case .normal: .normal
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .softLight: .softLight
        case .hardLight: .hardLight
        case .difference: .difference
        case .luminosity: .luminosity
        }
    }
}

/// One independently blendable stack of markup. Layers are stored bottom to
/// top, so the last layer in the array draws on top of the others.
struct MarkupLayer: Identifiable, Equatable {
    var id: UUID
    var name: String
    var annotations: [MarkupAnnotation]
    var opacity: Double
    var blendMode: MarkupBlendMode
    var isVisible: Bool
    var isLocked: Bool

    init(
        id: UUID = UUID(),
        name: String,
        annotations: [MarkupAnnotation] = [],
        opacity: Double = 1,
        blendMode: MarkupBlendMode = .normal,
        isVisible: Bool = true,
        isLocked: Bool = false
    ) {
        self.id = id
        self.name = name
        self.annotations = annotations
        self.opacity = opacity
        self.blendMode = blendMode
        self.isVisible = isVisible
        self.isLocked = isLocked
    }
}

// MARK: - Adjustments

/// Non-destructive colour and effects settings for the base picture. Markup
/// layers stay editable above the adjusted image.
struct MarkupAdjustments: Equatable {
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var vibrance: Double = 0
    var warmth: Double = 6500
    var tint: Double = 0
    var sepia: Double = 0
    var sharpness: Double = 0
    var blur: Double = 0
    var vignette: Double = 0

    static let identity = MarkupAdjustments()

    var isIdentity: Bool {
        abs(exposure) < 0.001
            && abs(contrast - 1) < 0.001
            && abs(saturation - 1) < 0.001
            && abs(vibrance) < 0.001
            && abs(warmth - 6500) < 0.5
            && abs(tint) < 0.001
            && abs(sepia) < 0.001
            && abs(sharpness) < 0.001
            && abs(blur) < 0.001
            && abs(vignette) < 0.001
    }

    mutating func reset() {
        self = .identity
    }
}

enum MarkupAdjustmentPreset: String, CaseIterable, Identifiable {
    case original
    case vivid
    case mono
    case sepia
    case dramatic
    case cool

    var id: String { rawValue }

    var label: String {
        switch self {
        case .original: "Original"
        case .vivid: "Vivid"
        case .mono: "Mono"
        case .sepia: "Sepia"
        case .dramatic: "Dramatic"
        case .cool: "Cool"
        }
    }

    var adjustments: MarkupAdjustments {
        var value = MarkupAdjustments.identity
        switch self {
        case .original:
            break
        case .vivid:
            value.contrast = 1.08
            value.saturation = 1.28
            value.vibrance = 0.28
            value.sharpness = 0.14
        case .mono:
            value.saturation = 0
            value.contrast = 1.12
            value.sharpness = 0.12
        case .sepia:
            value.saturation = 0.55
            value.sepia = 0.85
            value.contrast = 1.05
        case .dramatic:
            value.contrast = 1.2
            value.saturation = 0.9
            value.vignette = 0.65
            value.sharpness = 0.3
        case .cool:
            value.warmth = 5200
            value.tint = -4
            value.contrast = 1.04
        }
        return value
    }
}

/// Crop ratios offered while the Crop tool is active. `original` follows the
/// current picture's aspect, and `free` leaves both edges unconstrained.
enum MarkupCropAspect: String, CaseIterable, Identifiable, Sendable {
    case free
    case original
    case square
    case fourThree
    case sixteenNine

    var id: String { rawValue }

    var label: String {
        switch self {
        case .free: "Free"
        case .original: "Original"
        case .square: "1:1"
        case .fourThree: "4:3"
        case .sixteenNine: "16:9"
        }
    }

    func ratio(for imageSize: CGSize) -> CGFloat? {
        switch self {
        case .free:
            return nil
        case .original:
            guard imageSize.width > 0, imageSize.height > 0 else { return nil }
            return imageSize.width / imageSize.height
        case .square:
            return 1
        case .fourThree:
            return 4 / 3
        case .sixteenNine:
            return 16 / 9
        }
    }

    /// Builds a crop rectangle from two corners, anchored at `start` and grown
    /// to the requested aspect ratio when one is supplied.
    static func rect(from start: CGPoint, to end: CGPoint, ratio: CGFloat?) -> CGRect {
        var width = abs(end.x - start.x)
        var height = abs(end.y - start.y)
        if let ratio, ratio > 0 {
            if width / max(height, 0.001) > ratio {
                height = width / ratio
            } else {
                width = height * ratio
            }
        }
        return CGRect(
            x: end.x >= start.x ? start.x : start.x - width,
            y: end.y >= start.y ? start.y : start.y - height,
            width: width,
            height: height
        )
    }
}

/// Identifies one editable annotation inside a layer.
struct MarkupSelection: Equatable {
    var layerID: UUID
    var index: Int
}

/// The handles drawn around a selected annotation. Corner handles resize both
/// axes, edge handles resize one, and holding Shift keeps the proportions.
enum MarkupResizeHandle: CaseIterable, Sendable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left

    var isLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
    var isRight: Bool { self == .topRight || self == .right || self == .bottomRight }
    var isTop: Bool { self == .topLeft || self == .top || self == .topRight }
    var isBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }
    var isCorner: Bool { (isLeft || isRight) && (isTop || isBottom) }

    func center(in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: isLeft ? bounds.minX : isRight ? bounds.maxX : bounds.midX,
            y: isTop ? bounds.minY : isBottom ? bounds.maxY : bounds.midY
        )
    }

    /// The point that stays fixed while the handle is dragged.
    func anchor(in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: isLeft ? bounds.maxX : isRight ? bounds.minX : bounds.midX,
            y: isTop ? bounds.maxY : isBottom ? bounds.minY : bounds.midY
        )
    }

    /// Bounds produced by dragging this handle to `point`. Handles never cross
    /// their anchor; the rectangle stops at `minimumSize` instead.
    func resizedBounds(
        from bounds: CGRect,
        to point: CGPoint,
        uniform: Bool,
        minimumSize: CGFloat = 4
    ) -> CGRect {
        let anchor = anchor(in: bounds)
        var width = bounds.width
        var height = bounds.height

        if isLeft {
            width = max(minimumSize, anchor.x - point.x)
        } else if isRight {
            width = max(minimumSize, point.x - anchor.x)
        }
        if isTop {
            height = max(minimumSize, anchor.y - point.y)
        } else if isBottom {
            height = max(minimumSize, point.y - anchor.y)
        }

        if uniform, bounds.width > 0, bounds.height > 0 {
            let ratio = bounds.width / bounds.height
            if isCorner {
                if width / max(height, 0.001) > ratio {
                    height = width / ratio
                } else {
                    width = height * ratio
                }
            } else if isLeft || isRight {
                height = width / ratio
            } else if isTop || isBottom {
                width = height * ratio
            }
            width = max(minimumSize, width)
            height = max(minimumSize, height)
        }

        let growsWidth = isLeft || isRight || (uniform && (isTop || isBottom))
        let growsHeight = isTop || isBottom || (uniform && (isLeft || isRight))

        let originX: CGFloat
        if growsWidth {
            if isLeft {
                originX = anchor.x - width
            } else if isRight {
                originX = anchor.x
            } else {
                originX = anchor.x - width / 2
            }
        } else {
            originX = bounds.minX
            width = bounds.width
        }

        let originY: CGFloat
        if growsHeight {
            if isTop {
                originY = anchor.y - height
            } else if isBottom {
                originY = anchor.y
            } else {
                originY = anchor.y - height / 2
            }
        } else {
            originY = bounds.minY
            height = bounds.height
        }

        return CGRect(x: originX, y: originY, width: width, height: height)
    }
}

/// The editable picture: the current base image, its layer stack, and the
/// non-destructive adjustment settings. Rotate, crop, and flip flatten the
/// whole document into the base image and reset the editable stack.
struct MarkupState {
    var image: CGImage
    var layers: [MarkupLayer]
    var adjustments: MarkupAdjustments

    init(
        image: CGImage,
        annotations: [MarkupAnnotation] = [],
        adjustments: MarkupAdjustments = .identity
    ) {
        self.init(
            image: image,
            layers: [MarkupLayer(name: "Layer 1", annotations: annotations)],
            adjustments: adjustments
        )
    }

    init(
        image: CGImage,
        layers: [MarkupLayer],
        adjustments: MarkupAdjustments = .identity
    ) {
        self.image = image
        self.layers = layers.isEmpty ? [MarkupLayer(name: "Layer 1")] : layers
        self.adjustments = adjustments
    }

    /// All markup across the stack, used by tests and a few read-only checks.
    var annotations: [MarkupAnnotation] {
        layers.flatMap(\.annotations)
    }
}

@MainActor
final class ImageMarkupModel: ObservableObject {
    @Published private(set) var state: MarkupState?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Bumped for every visible change so the AppKit canvas can redraw.
    @Published private(set) var revision = 0
    @Published private(set) var selectedLayerID: UUID?
    @Published private(set) var selection: MarkupSelection?
    @Published var tool: MarkupTool = .pen {
        didSet {
            if tool != .select {
                selection = nil
            }
        }
    }
    @Published var colorHex = MarkupPalette.colors[2]
    @Published var lineWidth: Double = 4
    @Published var brushOpacity: Double = 1
    @Published var shapeFilled = false
    @Published var cropAspect: MarkupCropAspect = .free
    /// Canvas magnification relative to the fitted size. `1` means Fit.
    @Published private(set) var zoom: CGFloat = 1

    static let zoomStops: [CGFloat] = [1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32, 40]
    static let maximumZoom: CGFloat = 40

    private var undoStack: [MarkupState] = []
    private var redoStack: [MarkupState] = []
    private var eraserSnapshotTaken = false
    private var continuousSnapshotTaken = false
    private let historyLimit = 20
    private let layerLimit = 24
    private var previewCache: (image: CGImage, adjustments: MarkupAdjustments, result: CGImage)?

    init(image: CGImage?) {
        guard let image else { return }
        let layer = MarkupLayer(name: "Layer 1")
        state = MarkupState(image: image, layers: [layer])
        selectedLayerID = layer.id
    }

    var imagePixelSize: CGSize {
        guard let image = state?.image else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    var inkColor: NSColor {
        NSColor(hex: colorHex)
    }

    var layers: [MarkupLayer] {
        state?.layers ?? []
    }

    var selectedLayer: MarkupLayer? {
        guard let id = selectedLayerID else { return nil }
        return state?.layers.first { $0.id == id }
    }

    var selectedLayerName: String {
        selectedLayer?.name ?? "No layer"
    }

    var selectedLayerIndex: Int? {
        guard let id = selectedLayerID else { return nil }
        return state?.layers.firstIndex { $0.id == id }
    }

    var selectedAnnotation: MarkupAnnotation? {
        guard let selection,
              let layer = state?.layers.first(where: { $0.id == selection.layerID }),
              layer.annotations.indices.contains(selection.index) else {
            return nil
        }
        return layer.annotations[selection.index]
    }

    var selectedText: MarkupText? {
        guard case .text(let text) = selectedAnnotation else { return nil }
        return text
    }

    var canEditSelectedLayer: Bool {
        guard let layer = selectedLayer else { return false }
        return layer.isVisible && !layer.isLocked
    }

    var canAddLayer: Bool {
        layers.count < layerLimit
    }

    func canMoveSelectedLayer(up: Bool) -> Bool {
        guard let index = selectedLayerIndex else { return false }
        return up ? index < layers.count - 1 : index > 0
    }

    var adjustments: MarkupAdjustments {
        state?.adjustments ?? .identity
    }

    var hasAdjustments: Bool {
        !adjustments.isIdentity
    }

    /// The base picture with the current adjustments applied, cached until
    /// either the source image or the adjustment values change.
    var previewBaseImage: CGImage? {
        guard let state else { return nil }
        guard !state.adjustments.isIdentity else { return state.image }
        if let previewCache,
           previewCache.image === state.image,
           previewCache.adjustments == state.adjustments {
            return previewCache.result
        }
        guard let result = ImageMarkupRenderer.adjustedImage(
            state.image,
            adjustments: state.adjustments
        ) else {
            return state.image
        }
        previewCache = (state.image, state.adjustments, result)
        return result
    }

    func checkpoint() {
        guard let state else { return }
        undoStack.append(state)
        if undoStack.count > historyLimit {
            undoStack.removeFirst(undoStack.count - historyLimit)
        }
        redoStack.removeAll()
        updateAvailability()
    }

    /// Marks the start of a slider or text-edit gesture. The first change
    /// records one undo step and later changes fold into it.
    func beginContinuousEdit() {
        continuousSnapshotTaken = false
    }

    func endContinuousEdit() {
        continuousSnapshotTaken = false
        normalizeBlankLayerName()
    }

    func undo() {
        guard let current = state, let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        state = previous
        continuousSnapshotTaken = false
        selection = nil
        normalizeSelection()
        bump()
    }

    func redo() {
        guard let current = state, let next = redoStack.popLast() else { return }
        undoStack.append(current)
        state = next
        continuousSnapshotTaken = false
        selection = nil
        normalizeSelection()
        bump()
    }

    // MARK: Zoom

    func setZoom(_ value: CGFloat) {
        let clamped = min(Self.maximumZoom, max(1, value))
        guard abs(clamped - zoom) > 0.0001 else { return }
        zoom = clamped
    }

    func zoomIn() {
        setZoom(Self.zoomStops.first { $0 > zoom + 0.001 } ?? Self.maximumZoom)
    }

    func zoomOut() {
        setZoom(Self.zoomStops.last { $0 < zoom - 0.001 } ?? 1)
    }

    func zoomToFit() {
        setZoom(1)
    }

    // MARK: Markup

    func commit(_ annotation: MarkupAnnotation) {
        guard canEditSelectedLayer,
              let id = selectedLayerID,
              var current = state,
              let index = current.layers.firstIndex(where: { $0.id == id }) else {
            return
        }
        checkpoint()
        current.layers[index].annotations.append(annotation)
        state = current
        bump()
    }

    func beginEraseStroke() {
        eraserSnapshotTaken = false
    }

    func erase(at point: CGPoint, radius: CGFloat) {
        guard canEditSelectedLayer,
              let id = selectedLayerID,
              var current = state,
              let index = current.layers.firstIndex(where: { $0.id == id }) else {
            return
        }
        let remaining = current.layers[index].annotations.filter {
            !$0.intersects(point: point, radius: radius)
        }
        guard remaining.count != current.layers[index].annotations.count else { return }
        if !eraserSnapshotTaken {
            checkpoint()
            eraserSnapshotTaken = true
        }
        current.layers[index].annotations = remaining
        selection = nil
        state = current
        bump()
    }

    // MARK: Selection

    /// Picks the topmost visible annotation under a point in image pixels.
    /// Selecting also switches the active layer to the annotation's layer.
    func selectAnnotation(at point: CGPoint, tolerance: CGFloat) {
        guard let state else {
            selection = nil
            return
        }
        for layer in state.layers.reversed() where layer.isVisible {
            for index in layer.annotations.indices.reversed()
            where layer.annotations[index].hitTest(point, tolerance: tolerance) {
                selectedLayerID = layer.id
                selection = MarkupSelection(layerID: layer.id, index: index)
                colorHex = layer.annotations[index].colorHex
                return
            }
        }
        selection = nil
    }

    func clearSelection() {
        selection = nil
    }

    /// Moves the selected object by a delta in image pixels. Callers wrap a drag
    /// gesture in `beginContinuousEdit()` / `endContinuousEdit()` so it is one
    /// undo step.
    func moveSelection(by delta: CGPoint) {
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index) else {
            return
        }
        guard abs(delta.x) > 0.0001 || abs(delta.y) > 0.0001 else { return }
        ensureContinuousSnapshot()
        let annotation = current.layers[layerIndex].annotations[selection.index]
        current.layers[layerIndex].annotations[selection.index] = annotation.translated(by: delta)
        state = current
        bump()
    }

    /// Replaces the selected annotation, used by the canvas while a transform
    /// handle is dragged. Drags wrap this in `beginContinuousEdit()` /
    /// `endContinuousEdit()` so the whole resize is one undo step.
    func replaceSelection(with annotation: MarkupAnnotation) {
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index) else {
            return
        }
        ensureContinuousSnapshot()
        current.layers[layerIndex].annotations[selection.index] = annotation
        state = current
        bump()
    }

    /// Picks a markup colour. When an object is selected the palette doubles as
    /// an object-colour control, matching the macOS Markup behaviour.
    func useColor(_ hex: String) {
        colorHex = hex
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index),
              current.layers[layerIndex].annotations[selection.index].colorHex != hex else {
            return
        }
        ensureContinuousSnapshot()
        current.layers[layerIndex].annotations[selection.index] =
            current.layers[layerIndex].annotations[selection.index].recolored(hex)
        state = current
        bump()
    }

    func deleteSelection() {
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index) else {
            return
        }
        checkpoint()
        current.layers[layerIndex].annotations.remove(at: selection.index)
        state = current
        self.selection = nil
        bump()
    }

    func duplicateSelection(offset: CGPoint = CGPoint(x: 16, y: 16)) {
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index) else {
            return
        }
        checkpoint()
        let copy = current.layers[layerIndex].annotations[selection.index].translated(by: offset)
        let insertIndex = selection.index + 1
        current.layers[layerIndex].annotations.insert(copy, at: insertIndex)
        state = current
        self.selection = MarkupSelection(layerID: selection.layerID, index: insertIndex)
        bump()
    }

    /// Replaces the selected text object. Committing an empty string deletes it.
    func replaceSelectedText(with value: String) {
        guard canEditSelectedLayer,
              let selection,
              var current = state,
              let layerIndex = current.layers.firstIndex(where: { $0.id == selection.layerID }),
              current.layers[layerIndex].annotations.indices.contains(selection.index),
              case .text(var text) = current.layers[layerIndex].annotations[selection.index] else {
            return
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        checkpoint()
        if trimmed.isEmpty {
            current.layers[layerIndex].annotations.remove(at: selection.index)
            self.selection = nil
        } else {
            text.text = String(trimmed.prefix(500))
            current.layers[layerIndex].annotations[selection.index] = .text(text)
        }
        state = current
        bump()
    }

    // MARK: Layers

    func selectLayer(id: UUID) {
        guard layers.contains(where: { $0.id == id }) else { return }
        selectedLayerID = id
        selection = nil
    }

    func addLayer() {
        guard canAddLayer, var current = state else { return }
        checkpoint()
        let layer = MarkupLayer(name: nextLayerName(existing: current.layers))
        let index = selectedLayerIndex.map { $0 + 1 } ?? current.layers.count
        current.layers.insert(layer, at: min(index, current.layers.count))
        state = current
        selectedLayerID = layer.id
        selection = nil
        bump()
    }

    func duplicateSelectedLayer() {
        guard canAddLayer,
              let index = selectedLayerIndex,
              var current = state else {
            return
        }
        checkpoint()
        var copy = current.layers[index]
        copy.id = UUID()
        copy.name = uniqueName("\(copy.name) copy", existing: current.layers)
        copy.isLocked = false
        current.layers.insert(copy, at: index + 1)
        state = current
        selectedLayerID = copy.id
        selection = nil
        bump()
    }

    func deleteSelectedLayer() {
        guard layers.count > 1,
              let index = selectedLayerIndex,
              var current = state else {
            return
        }
        checkpoint()
        current.layers.remove(at: index)
        let nextIndex = min(index, current.layers.count - 1)
        state = current
        selectedLayerID = current.layers[nextIndex].id
        selection = nil
        bump()
    }

    /// Moves the selected layer towards the top (`up == true`) or bottom.
    func moveSelectedLayer(up: Bool) {
        guard let index = selectedLayerIndex,
              var current = state else {
            return
        }
        let target = up ? index + 1 : index - 1
        guard current.layers.indices.contains(target) else { return }
        checkpoint()
        current.layers.swapAt(index, target)
        state = current
        bump()
    }

    func toggleLayerVisibility(id: UUID) {
        guard var current = state,
              let index = current.layers.firstIndex(where: { $0.id == id }) else {
            return
        }
        checkpoint()
        current.layers[index].isVisible.toggle()
        if !current.layers[index].isVisible, selection?.layerID == id {
            selection = nil
        }
        state = current
        bump()
    }

    func toggleLayerLock(id: UUID) {
        guard var current = state,
              let index = current.layers.firstIndex(where: { $0.id == id }) else {
            return
        }
        checkpoint()
        current.layers[index].isLocked.toggle()
        state = current
        bump()
    }

    func renameLayer(id: UUID, to name: String) {
        guard var current = state,
              let index = current.layers.firstIndex(where: { $0.id == id }) else {
            return
        }
        let trimmed = String(name.prefix(48))
        guard current.layers[index].name != trimmed else { return }
        ensureContinuousSnapshot()
        current.layers[index].name = trimmed
        state = current
        bump()
    }

    func setLayerOpacity(_ value: Double) {
        guard var current = state,
              let index = selectedLayerIndex else {
            return
        }
        ensureContinuousSnapshot()
        current.layers[index].opacity = min(1, max(0, value))
        state = current
        bump()
    }

    func setBlendMode(_ mode: MarkupBlendMode) {
        guard var current = state,
              let index = selectedLayerIndex,
              current.layers[index].blendMode != mode else {
            return
        }
        checkpoint()
        current.layers[index].blendMode = mode
        state = current
        bump()
    }

    // MARK: Adjustments

    func setAdjustments(_ change: (inout MarkupAdjustments) -> Void) {
        guard var current = state else { return }
        ensureContinuousSnapshot()
        change(&current.adjustments)
        state = current
        bump()
    }

    func applyAdjustmentPreset(_ preset: MarkupAdjustmentPreset) {
        guard var current = state, current.adjustments != preset.adjustments else { return }
        checkpoint()
        continuousSnapshotTaken = false
        current.adjustments = preset.adjustments
        state = current
        bump()
    }

    func resetAdjustments() {
        guard var current = state, !current.adjustments.isIdentity else { return }
        checkpoint()
        continuousSnapshotTaken = false
        current.adjustments = .identity
        state = current
        bump()
    }

    /// Bakes the current colour grade into the base picture. Markup layers
    /// remain separate and editable above it.
    func applyAdjustments() {
        guard let current = state,
              !current.adjustments.isIdentity,
              let adjusted = ImageMarkupRenderer.adjustedImage(
                current.image,
                adjustments: current.adjustments
              ) else {
            return
        }
        checkpoint()
        continuousSnapshotTaken = false
        var updated = current
        updated.image = adjusted
        updated.adjustments = .identity
        state = updated
        bump()
    }

    // MARK: Geometry

    /// Flattens the image and rotates it a quarter turn. Undo restores the
    /// unflattened layer stack.
    func rotate(clockwise: Bool) {
        guard let current = state,
              let flattened = ImageMarkupRenderer.composedImage(current),
              let rotated = ImageMarkupRenderer.rotated(flattened, clockwise: clockwise) else {
            return
        }
        checkpoint()
        continuousSnapshotTaken = false
        state = MarkupState(image: rotated)
        selectedLayerID = state?.layers.first?.id
        selection = nil
        bump()
    }

    /// Crops the flattened picture. The rectangle is in image pixels with a
    /// top-left origin.
    func crop(to rect: CGRect) {
        guard let current = state, current.image.width > 0, current.image.height > 0 else { return }
        let bounds = CGRect(x: 0, y: 0, width: current.image.width, height: current.image.height)
        let target = rect.intersection(bounds).integral
        guard target.width >= 16, target.height >= 16 else { return }
        guard let flattened = ImageMarkupRenderer.composedImage(current),
              let cropped = flattened.cropping(to: target) else { return }
        checkpoint()
        continuousSnapshotTaken = false
        state = MarkupState(image: cropped)
        selectedLayerID = state?.layers.first?.id
        selection = nil
        bump()
    }

    /// Flips the flattened picture. Undo restores the layer stack.
    func flip(horizontal: Bool) {
        guard let current = state,
              let flattened = ImageMarkupRenderer.composedImage(current),
              let flipped = ImageMarkupRenderer.flipped(flattened, horizontal: horizontal) else {
            return
        }
        checkpoint()
        continuousSnapshotTaken = false
        state = MarkupState(image: flipped)
        selectedLayerID = state?.layers.first?.id
        selection = nil
        bump()
    }

    func pngData() -> Data? {
        guard let state else { return nil }
        return ImageMarkupRenderer.pngData(for: state)
    }

    // MARK: Private

    private func ensureContinuousSnapshot() {
        guard !continuousSnapshotTaken else { return }
        checkpoint()
        continuousSnapshotTaken = true
    }

    private func normalizeSelection() {
        guard let state else {
            selectedLayerID = nil
            return
        }
        if let id = selectedLayerID, state.layers.contains(where: { $0.id == id }) {
            return
        }
        selectedLayerID = state.layers.last?.id
    }

    private func normalizeBlankLayerName() {
        guard var current = state,
              let index = selectedLayerIndex,
              current.layers[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        current.layers[index].name = "Layer \(index + 1)"
        state = current
        bump()
    }

    private func nextLayerName(existing: [MarkupLayer]) -> String {
        let names = Set(existing.map(\.name))
        var number = existing.count + 1
        while names.contains("Layer \(number)") {
            number += 1
        }
        return "Layer \(number)"
    }

    private func uniqueName(_ base: String, existing: [MarkupLayer]) -> String {
        let names = Set(existing.map(\.name))
        guard names.contains(base) else { return base }
        var number = 2
        while names.contains("\(base) \(number)") {
            number += 1
        }
        return "\(base) \(number)"
    }

    private func bump() {
        revision &+= 1
        updateAvailability()
    }

    private func updateAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}

// MARK: - Renderer

enum ImageMarkupRenderer {
    nonisolated(unsafe) private static let ciContext = CIContext()

    /// Loads the image at its full useful resolution. ImageIO applies the
    /// EXIF orientation, so a photo annotated in Markup is not sideways.
    static func loadImage(at url: URL, maxPixelSize: Int = 4096) -> CGImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return image
            }
            if let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return image
            }
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        var rect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    static func pngData(for state: MarkupState) -> Data? {
        guard let representation = composedRepresentation(state) else { return nil }
        return representation.representation(using: .png, properties: [:])
    }

    static func composedImage(_ state: MarkupState) -> CGImage? {
        composedRepresentation(state)?.cgImage
    }

    private static func composedRepresentation(_ state: MarkupState) -> NSBitmapImageRep? {
        let width = state.image.width
        let height = state.image.height
        guard width > 0, height > 0 else { return nil }
        // Draw into a pixel-sized CGContext rather than NSImage.lockFocus,
        // whose backing representation is Retina-scaled and can leave the
        // original bitmap blank.
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        draw(state, in: CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image)
    }

    /// Draws the adjusted picture and its layer stack into a rectangle. The
    /// caller is in a top-left (flipped) coordinate space, which both the
    /// canvas view and `lockFocusFlipped` provide.
    static func draw(
        _ state: MarkupState,
        in rect: CGRect,
        baseImage: CGImage? = nil
    ) {
        guard rect.width > 0, rect.height > 0 else { return }
        let base = baseImage
            ?? adjustedImage(state.image, adjustments: state.adjustments)
            ?? state.image
        let image = NSImage(
            cgImage: base,
            size: NSSize(width: state.image.width, height: state.image.height)
        )
        image.draw(
            in: rect,
            from: NSRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        let scaleX = rect.width / CGFloat(state.image.width)
        let scaleY = rect.height / CGFloat(state.image.height)
        for layer in state.layers where layer.isVisible && layer.opacity > 0.001 {
            draw(layer, in: rect, scaleX: scaleX, scaleY: scaleY)
        }
    }

    static func draw(
        _ layer: MarkupLayer,
        in rect: CGRect,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) {
        guard layer.isVisible, layer.opacity > 0.001 else { return }
        guard let context = NSGraphicsContext.current?.cgContext else {
            for annotation in layer.annotations {
                draw(annotation, in: rect, scaleX: scaleX, scaleY: scaleY)
            }
            return
        }
        context.saveGState()
        context.clip(to: rect)
        context.setAlpha(CGFloat(layer.opacity))
        context.setBlendMode(layer.blendMode.cgBlendMode)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for annotation in layer.annotations {
            draw(annotation, in: rect, scaleX: scaleX, scaleY: scaleY)
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    static func draw(
        _ annotation: MarkupAnnotation,
        in rect: CGRect,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) {
        func point(_ source: CGPoint) -> CGPoint {
            CGPoint(
                x: rect.minX + source.x * scaleX,
                y: rect.minY + source.y * scaleY
            )
        }
        let scale = max(0.01, (scaleX + scaleY) / 2)

        switch annotation {
        case .stroke(let stroke):
            guard let first = stroke.points.first else { return }
            let path = NSBezierPath()
            path.lineWidth = max(0.75, stroke.width * scale)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: point(first))
            if stroke.points.count == 1 {
                path.line(to: point(first))
            } else if stroke.points.count == 2 {
                path.line(to: point(stroke.points[1]))
            } else {
                // Join samples with quadratic curves through their midpoints, so
                // freehand ink is smooth rather than a chain of straight segments.
                func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                    CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                }
                var current = point(first)
                for index in 1..<(stroke.points.count - 1) {
                    let control = point(stroke.points[index])
                    let end = midpoint(
                        point(stroke.points[index]),
                        point(stroke.points[index + 1])
                    )
                    let startControl = CGPoint(
                        x: current.x + (control.x - current.x) * 2 / 3,
                        y: current.y + (control.y - current.y) * 2 / 3
                    )
                    let endControl = CGPoint(
                        x: end.x + (control.x - end.x) * 2 / 3,
                        y: end.y + (control.y - end.y) * 2 / 3
                    )
                    path.curve(
                        to: end,
                        controlPoint1: startControl,
                        controlPoint2: endControl
                    )
                    current = end
                }
                path.line(to: point(stroke.points[stroke.points.count - 1]))
            }
            NSColor(hex: stroke.colorHex)
                .withAlphaComponent(max(0.02, min(1, stroke.opacity)))
                .setStroke()
            path.stroke()

        case .shape(let shape):
            NSColor(hex: shape.colorHex).setStroke()
            let width = max(0.75, shape.width * scale)
            switch shape.kind {
            case .line, .arrow:
                let path = NSBezierPath()
                path.lineWidth = width
                path.lineCapStyle = .round
                path.move(to: point(shape.start))
                path.line(to: point(shape.end))
                path.stroke()
                guard shape.kind == .arrow else { return }
                let angle = atan2(shape.end.y - shape.start.y, shape.end.x - shape.start.x)
                let head = max(8, shape.width * 3.5)
                let left = CGPoint(
                    x: shape.end.x - head * cos(angle - .pi / 6),
                    y: shape.end.y - head * sin(angle - .pi / 6)
                )
                let right = CGPoint(
                    x: shape.end.x - head * cos(angle + .pi / 6),
                    y: shape.end.y - head * sin(angle + .pi / 6)
                )
                let headPath = NSBezierPath()
                headPath.lineWidth = width
                headPath.lineCapStyle = .round
                headPath.move(to: point(left))
                headPath.line(to: point(shape.end))
                headPath.line(to: point(right))
                headPath.stroke()

            case .rectangle, .ellipse:
                let box = CGRect(
                    x: min(shape.start.x, shape.end.x),
                    y: min(shape.start.y, shape.end.y),
                    width: abs(shape.end.x - shape.start.x),
                    height: abs(shape.end.y - shape.start.y)
                )
                guard box.width > 0.5, box.height > 0.5 else { return }
                let viewBox = CGRect(
                    x: rect.minX + box.minX * scaleX,
                    y: rect.minY + box.minY * scaleY,
                    width: box.width * scaleX,
                    height: box.height * scaleY
                )
                let path = shape.kind == .rectangle
                    ? NSBezierPath(rect: viewBox)
                    : NSBezierPath(ovalIn: viewBox)
                if shape.isFilled {
                    NSColor(hex: shape.colorHex).setFill()
                    path.fill()
                }
                path.lineWidth = width
                NSColor(hex: shape.colorHex).setStroke()
                path.stroke()
            }

        case .text(let text):
            let font = NSFont.systemFont(
                ofSize: max(2, text.fontSize * scaleY),
                weight: .semibold
            )
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(hex: text.colorHex),
            ]
            NSString(string: text.text).draw(
                at: point(text.origin),
                withAttributes: attributes
            )
        }
    }

    // MARK: Adjustments

    static func adjustedImage(
        _ image: CGImage,
        adjustments: MarkupAdjustments
    ) -> CGImage? {
        guard !adjustments.isIdentity else { return image }
        var output = CIImage(cgImage: image)
        let extent = output.extent

        if abs(adjustments.exposure) > 0.001 {
            output = output.applyingFilter(
                "CIExposureAdjust",
                parameters: [kCIInputEVKey: adjustments.exposure]
            )
        }
        if abs(adjustments.warmth - 6500) > 0.5 || abs(adjustments.tint) > 0.001 {
            output = output.applyingFilter(
                "CITemperatureAndTint",
                parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(
                        x: adjustments.warmth,
                        y: adjustments.tint
                    ),
                ]
            )
        }
        if abs(adjustments.contrast - 1) > 0.001
            || abs(adjustments.saturation - 1) > 0.001 {
            output = output.applyingFilter(
                "CIColorControls",
                parameters: [
                    kCIInputBrightnessKey: 0,
                    kCIInputContrastKey: adjustments.contrast,
                    kCIInputSaturationKey: adjustments.saturation,
                ]
            )
        }
        if abs(adjustments.vibrance) > 0.001 {
            output = output.applyingFilter(
                "CIVibrance",
                parameters: [kCIInputAmountKey: adjustments.vibrance]
            )
        }
        if adjustments.sepia > 0.001 {
            output = output.applyingFilter(
                "CISepiaTone",
                parameters: [kCIInputIntensityKey: adjustments.sepia]
            )
        }
        if adjustments.sharpness > 0.001 {
            output = output.applyingFilter(
                "CIUnsharpMask",
                parameters: [
                    kCIInputRadiusKey: 2.5,
                    kCIInputIntensityKey: adjustments.sharpness,
                ]
            )
        }
        if adjustments.blur > 0.001 {
            output = output
                .clampedToExtent()
                .applyingFilter(
                    "CIGaussianBlur",
                    parameters: [kCIInputRadiusKey: adjustments.blur]
                )
                .cropped(to: extent)
        }
        if adjustments.vignette > 0.001 {
            output = output.applyingFilter(
                "CIVignette",
                parameters: [
                    kCIInputIntensityKey: adjustments.vignette,
                    kCIInputRadiusKey: 1.5,
                ]
            )
        }
        return ciContext.createCGImage(output, from: extent)
    }

    /// Rotates a picture a quarter turn. The output keeps the same pixel
    /// scale and swaps width and height.
    static func rotated(_ image: CGImage, clockwise: Bool) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        guard let context = CGContext(
            data: nil,
            width: height,
            height: width,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: CGFloat(height) / 2, y: CGFloat(width) / 2)
        context.rotate(by: clockwise ? -.pi / 2 : .pi / 2)
        context.draw(
            image,
            in: CGRect(
                x: -CGFloat(width) / 2,
                y: -CGFloat(height) / 2,
                width: CGFloat(width),
                height: CGFloat(height)
            )
        )
        return context.makeImage()
    }

    /// Flips a picture around its vertical or horizontal centre line.
    static func flipped(_ image: CGImage, horizontal: Bool) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        if horizontal {
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        } else {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
        }
        context.draw(
            image,
            in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        )
        return context.makeImage()
    }
}

// MARK: - Hit testing and geometry

extension MarkupAnnotation {
    /// Bounding box in image pixels, including the ink width.
    var bounds: CGRect {
        switch self {
        case .stroke(let stroke):
            guard let first = stroke.points.first else { return .zero }
            var box = CGRect(origin: first, size: .zero)
            for point in stroke.points.dropFirst() {
                box = box.union(CGRect(origin: point, size: .zero))
            }
            return box.insetBy(dx: -stroke.width / 2, dy: -stroke.width / 2)

        case .shape(let shape):
            return CGRect(
                x: min(shape.start.x, shape.end.x),
                y: min(shape.start.y, shape.end.y),
                width: abs(shape.end.x - shape.start.x),
                height: abs(shape.end.y - shape.start.y)
            ).insetBy(dx: -shape.width / 2, dy: -shape.width / 2)

        case .text(let text):
            let width = max(12, CGFloat(text.text.count) * text.fontSize * 0.58)
            return CGRect(
                x: text.origin.x,
                y: text.origin.y,
                width: width,
                height: text.fontSize * 1.3
            )
        }
    }

    func hitTest(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        intersects(point: point, radius: tolerance)
    }

    func translated(by delta: CGPoint) -> MarkupAnnotation {
        switch self {
        case .stroke(var stroke):
            stroke.points = stroke.points.map {
                CGPoint(x: $0.x + delta.x, y: $0.y + delta.y)
            }
            return .stroke(stroke)
        case .shape(var shape):
            shape.start = CGPoint(x: shape.start.x + delta.x, y: shape.start.y + delta.y)
            shape.end = CGPoint(x: shape.end.x + delta.x, y: shape.end.y + delta.y)
            return .shape(shape)
        case .text(var text):
            text.origin = CGPoint(x: text.origin.x + delta.x, y: text.origin.y + delta.y)
            return .text(text)
        }
    }

    var colorHex: String {
        switch self {
        case .stroke(let stroke): stroke.colorHex
        case .shape(let shape): shape.colorHex
        case .text(let text): text.colorHex
        }
    }

    var isText: Bool {
        if case .text = self { return true }
        return false
    }

    func recolored(_ hex: String) -> MarkupAnnotation {
        switch self {
        case .stroke(var stroke):
            stroke.colorHex = hex
            return .stroke(stroke)
        case .shape(var shape):
            shape.colorHex = hex
            return .shape(shape)
        case .text(var text):
            text.colorHex = hex
            return .text(text)
        }
    }

    /// Maps an annotation from one bounding box to another. Stroke widths and
    /// text sizes scale with the box, so a resized object keeps its weight.
    func scaled(from source: CGRect, to target: CGRect) -> MarkupAnnotation {
        let scaleX = target.width / max(source.width, 0.001)
        let scaleY = target.height / max(source.height, 0.001)
        let strokeScale = max(0.05, (scaleX + scaleY) / 2)

        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: target.minX + (point.x - source.minX) * scaleX,
                y: target.minY + (point.y - source.minY) * scaleY
            )
        }

        switch self {
        case .stroke(var stroke):
            stroke.points = stroke.points.map(map)
            stroke.width = max(0.5, stroke.width * strokeScale)
            return .stroke(stroke)
        case .shape(var shape):
            shape.start = map(shape.start)
            shape.end = map(shape.end)
            shape.width = max(0.5, shape.width * strokeScale)
            return .shape(shape)
        case .text(var text):
            text.origin = map(text.origin)
            text.fontSize = max(6, text.fontSize * scaleY)
            return .text(text)
        }
    }

    func intersects(point: CGPoint, radius: CGFloat) -> Bool {
        switch self {
        case .stroke(let stroke):
            guard let first = stroke.points.first else { return false }
            if stroke.points.count == 1 {
                return first.distance(to: point) <= radius + stroke.width / 2
            }
            var previous = first
            for next in stroke.points.dropFirst() {
                if Self.distance(from: point, toSegment: previous, next) <= radius + stroke.width / 2 {
                    return true
                }
                previous = next
            }
            return false

        case .shape(let shape):
            switch shape.kind {
            case .line, .arrow:
                return Self.distance(from: point, toSegment: shape.start, shape.end)
                    <= radius + shape.width / 2
            case .rectangle, .ellipse:
                let box = CGRect(
                    x: min(shape.start.x, shape.end.x),
                    y: min(shape.start.y, shape.end.y),
                    width: abs(shape.end.x - shape.start.x),
                    height: abs(shape.end.y - shape.start.y)
                ).insetBy(dx: -radius - shape.width / 2, dy: -radius - shape.width / 2)
                return box.contains(point)
            }

        case .text(let text):
            let width = max(12, CGFloat(text.text.count) * text.fontSize * 0.58)
            let box = CGRect(
                x: text.origin.x - radius,
                y: text.origin.y - radius,
                width: width + radius * 2,
                height: text.fontSize * 1.3 + radius * 2
            )
            return box.contains(point)
        }
    }

    static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return point.distance(to: start) }
        let projection = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
        let t = min(1, max(0, projection))
        let closest = CGPoint(x: start.x + dx * t, y: start.y + dy * t)
        return point.distance(to: closest)
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}
