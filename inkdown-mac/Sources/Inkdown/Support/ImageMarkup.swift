import AppKit
import SwiftUI

/// The tools available in the image Markup sheet. The vocabulary follows the
/// macOS Markup toolbar: ink, highlighter, shapes, text, eraser, and crop.
enum MarkupTool: String, CaseIterable, Identifiable, Sendable {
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
        case .pen: "Draw freehand ink on the image"
        case .highlighter: "Swipe translucent highlighter over the image"
        case .eraser: "Erase markup you added"
        case .line: "Draw a straight line"
        case .arrow: "Draw an arrow"
        case .rectangle: "Draw a rectangle"
        case .ellipse: "Draw an ellipse"
        case .text: "Click the image to add text"
        case .crop: "Drag a rectangle to crop the image"
        }
    }

    var isFreehand: Bool { self == .pen || self == .highlighter }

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

/// The editable picture: the current base image plus vector annotations laid
/// over it. Rotate and crop flatten the annotations into the base and clear
/// them, so a later undo restores both the picture and the editable markup.
struct MarkupState {
    var image: CGImage
    var annotations: [MarkupAnnotation]

    init(image: CGImage, annotations: [MarkupAnnotation] = []) {
        self.image = image
        self.annotations = annotations
    }
}

@MainActor
final class ImageMarkupModel: ObservableObject {
    @Published private(set) var state: MarkupState?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Bumped for every visible change so the AppKit canvas can redraw.
    @Published private(set) var revision = 0
    @Published var tool: MarkupTool = .pen
    @Published var colorHex = MarkupPalette.colors[2]
    @Published var lineWidth: Double = 4

    private var undoStack: [MarkupState] = []
    private var redoStack: [MarkupState] = []
    private var eraserSnapshotTaken = false
    private let historyLimit = 20

    init(image: CGImage?) {
        state = image.map { MarkupState(image: $0) }
    }

    var imagePixelSize: CGSize {
        guard let image = state?.image else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    var inkColor: NSColor {
        NSColor(hex: colorHex)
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

    func undo() {
        guard let current = state, let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        state = previous
        bump()
    }

    func redo() {
        guard let current = state, let next = redoStack.popLast() else { return }
        undoStack.append(current)
        state = next
        bump()
    }

    func commit(_ annotation: MarkupAnnotation) {
        guard state != nil else { return }
        checkpoint()
        state?.annotations.append(annotation)
        bump()
    }

    func beginEraseStroke() {
        eraserSnapshotTaken = false
    }

    func erase(at point: CGPoint, radius: CGFloat) {
        guard var current = state else { return }
        let remaining = current.annotations.filter {
            !$0.intersects(point: point, radius: radius)
        }
        guard remaining.count != current.annotations.count else { return }
        if !eraserSnapshotTaken {
            checkpoint()
            eraserSnapshotTaken = true
        }
        current.annotations = remaining
        state = current
        bump()
    }

    /// Flattens the image and rotates it a quarter turn. Undo restores the
    /// unflattened markup.
    func rotate(clockwise: Bool) {
        guard let current = state,
              let flattened = ImageMarkupRenderer.composedImage(current),
              let rotated = ImageMarkupRenderer.rotated(flattened, clockwise: clockwise) else {
            return
        }
        checkpoint()
        state = MarkupState(image: rotated)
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
        state = MarkupState(image: cropped)
        bump()
    }

    func pngData() -> Data? {
        guard let state else { return nil }
        return ImageMarkupRenderer.pngData(for: state)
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
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        representation.size = NSSize(width: width, height: height)
        let canvas = NSImage(size: representation.size)
        canvas.addRepresentation(representation)
        canvas.lockFocusFlipped(true)
        draw(state, in: CGRect(x: 0, y: 0, width: width, height: height))
        canvas.unlockFocus()
        return representation
    }

    /// Draws the picture and its annotations into a rectangle. The caller is
    /// in a top-left (flipped) coordinate space, which both the canvas view
    /// and `lockFocusFlipped` provide.
    static func draw(_ state: MarkupState, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        let image = NSImage(
            cgImage: state.image,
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
        for annotation in state.annotations {
            draw(annotation, in: rect, scaleX: scaleX, scaleY: scaleY)
        }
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
            } else {
                for next in stroke.points.dropFirst() {
                    path.line(to: point(next))
                }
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
                path.lineWidth = width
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
}

// MARK: - Eraser hit testing

private extension MarkupAnnotation {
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
