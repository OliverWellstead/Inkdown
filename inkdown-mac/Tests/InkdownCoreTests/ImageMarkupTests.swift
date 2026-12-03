import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

/// Covers the Markup model and renderer without opening the sheet. The canvas
/// view is a thin pointer layer over these operations.
@Suite("Image markup", .serialized)
struct ImageMarkupTests {
    private func makeImage(width: Int = 200, height: Int = 120) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        return context.makeImage()!
    }

    private func pngData(width: Int = 200, height: Int = 120) -> Data {
        let state = MarkupState(image: makeImage(width: width, height: height))
        return ImageMarkupRenderer.pngData(for: state)!
    }

    /// Left half red, right half blue. Rotating clockwise must move the red
    /// half from the left edge to the top edge.
    private func makeTwoToneImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    private func makeSolidImage(
        color: NSColor,
        width: Int = 200,
        height: Int = 120
    ) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func pixel(in image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let data = image.dataProvider!.data! as Data
        let bytesPerPixel = max(1, image.bitsPerPixel / 8)
        let offset = y * image.bytesPerRow + x * bytesPerPixel
        return (data[offset], data[offset + 1], data[offset + 2])
    }

    @Test @MainActor func clockwiseRotationMovesTheLeftEdgeToTheTop() throws {
        let source = makeTwoToneImage(width: 20, height: 10)
        let rotated = try #require(ImageMarkupRenderer.rotated(source, clockwise: true))
        #expect(rotated.width == 10)
        #expect(rotated.height == 20)

        let top = pixel(in: rotated, x: 5, y: 2)
        #expect(top.0 > 200, "The top half should be red after a clockwise turn")
        #expect(top.2 < 80)
        let bottom = pixel(in: rotated, x: 5, y: 17)
        #expect(bottom.2 > 200, "The bottom half should be blue after a clockwise turn")
        #expect(bottom.0 < 80)
    }

    @Test @MainActor func cropKeepsTheTopLeftPixelAtTheTopLeft() throws {
        let context = CGContext(
            data: nil,
            width: 80,
            height: 60,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 0, y: 40, width: 20, height: 20))
        let source = context.makeImage()!
        let sourceTopLeft = pixel(in: source, x: 2, y: 2)

        let cropped = try #require(source.cropping(to: CGRect(x: 0, y: 0, width: 20, height: 20)))
        let croppedTopLeft = pixel(in: cropped, x: 2, y: 2)
        #expect(croppedTopLeft == sourceTopLeft)
        #expect(croppedTopLeft.0 > 200)
        #expect(croppedTopLeft.2 < 80)
    }

    @Test @MainActor func rendersAnnotationsIntoAPNGSizedLikeTheImage() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.colorHex = "#FF3B30"
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 20, y: 20), CGPoint(x: 90, y: 70)],
            colorHex: "#FF3B30",
            width: 6,
            opacity: 1
        )))
        model.commit(.shape(MarkupShape(
            kind: .arrow,
            start: CGPoint(x: 40, y: 90),
            end: CGPoint(x: 160, y: 40),
            colorHex: "#007AFF",
            width: 4
        )))
        model.commit(.text(MarkupText(
            text: "Look here",
            origin: CGPoint(x: 30, y: 10),
            fontSize: 18,
            colorHex: "#111111"
        )))

        let data = try #require(model.pngData())
        let representation = try #require(NSBitmapImageRep(data: data))
        #expect(representation.pixelsWide == 200)
        #expect(representation.pixelsHigh == 120)
        let flattened = try #require(representation.cgImage)
        let background = pixel(in: flattened, x: 180, y: 110)
        #expect(
            background.0 > 200 && background.1 > 200 && background.2 > 200,
            "The exported PNG must contain the flattened image"
        )
        #expect(model.canUndo)
    }

    @Test @MainActor func rotateBakesMarkupAndUndoRestoresIt() throws {
        let model = ImageMarkupModel(image: makeImage(width: 200, height: 120))
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 30, y: 30)],
            colorHex: "#111111",
            width: 3,
            opacity: 1
        )))

        model.rotate(clockwise: true)
        let rotated = try #require(model.state)
        #expect(rotated.image.width == 120)
        #expect(rotated.image.height == 200)
        #expect(rotated.annotations.isEmpty)

        model.undo()
        let restored = try #require(model.state)
        #expect(restored.image.width == 200)
        #expect(restored.image.height == 120)
        #expect(restored.annotations.count == 1)
    }

    @Test @MainActor func cropUsesImagePixelsAndIsUndoable() throws {
        let model = ImageMarkupModel(image: makeImage(width: 200, height: 120))

        model.crop(to: CGRect(x: 20, y: 10, width: 100, height: 80))
        let cropped = try #require(model.state)
        #expect(cropped.image.width == 100)
        #expect(cropped.image.height == 80)

        model.undo()
        let restored = try #require(model.state)
        #expect(restored.image.width == 200)
        #expect(restored.image.height == 120)
    }

    @Test @MainActor func eraserRemovesTouchedMarkupOnly() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 40, y: 50), CGPoint(x: 120, y: 50)],
            colorHex: "#FF3B30",
            width: 4,
            opacity: 1
        )))
        model.commit(.text(MarkupText(
            text: "Keep",
            origin: CGPoint(x: 150, y: 90),
            fontSize: 16,
            colorHex: "#111111"
        )))

        model.beginEraseStroke()
        model.erase(at: CGPoint(x: 80, y: 50), radius: 8)
        #expect(model.state?.annotations.count == 1)

        model.undo()
        #expect(model.state?.annotations.count == 2)
    }

    @Test @MainActor func layersCanBeAddedDuplicatedReorderedAndDeleted() throws {
        let model = ImageMarkupModel(image: makeImage())
        let first = try #require(model.selectedLayerID)
        #expect(model.layers.count == 1)

        model.addLayer()
        let second = try #require(model.selectedLayerID)
        #expect(second != first)
        #expect(model.layers.count == 2)

        model.renameLayer(id: second, to: "Highlights")
        #expect(model.selectedLayer?.name == "Highlights")
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 20, y: 20)],
            colorHex: "#FF3B30",
            width: 3,
            opacity: 1
        )))
        #expect(model.selectedLayer?.annotations.count == 1)

        model.duplicateSelectedLayer()
        let copy = try #require(model.selectedLayerID)
        #expect(model.layers.count == 3)
        #expect(model.selectedLayer?.annotations.count == 1)

        model.moveSelectedLayer(up: false)
        #expect(model.layers[1].id == copy)

        model.deleteSelectedLayer()
        #expect(model.layers.count == 2)
        #expect(model.selectedLayerID == second)

        model.undo()
        #expect(model.layers.count == 3)
    }

    @Test @MainActor func blendModeAndOpacityCompositeTheLayerStack() throws {
        let model = ImageMarkupModel(image: makeSolidImage(color: .systemRed))
        model.addLayer()
        model.commit(.shape(MarkupShape(
            kind: .rectangle,
            start: CGPoint(x: 60, y: 40),
            end: CGPoint(x: 160, y: 90),
            colorHex: "#0000FF",
            width: 2,
            isFilled: true
        )))

        model.setBlendMode(.normal)
        var state = try #require(model.state)
        var image = try #require(ImageMarkupRenderer.composedImage(state))
        var sample = pixel(in: image, x: 100, y: 60)
        #expect(sample.2 > 200)
        #expect(sample.0 < 80)
        let normalBlue = sample.2

        model.setBlendMode(.multiply)
        state = try #require(model.state)
        image = try #require(ImageMarkupRenderer.composedImage(state))
        sample = pixel(in: image, x: 100, y: 60)
        #expect(sample.0 < 40)
        #expect(sample.1 < 40)
        #expect(sample.2 < normalBlue)

        model.setBlendMode(.normal)
        model.setLayerOpacity(0.5)
        state = try #require(model.state)
        image = try #require(ImageMarkupRenderer.composedImage(state))
        sample = pixel(in: image, x: 100, y: 60)
        #expect(sample.0 > 80 && sample.0 < 190)
        #expect(sample.2 > 80 && sample.2 < 190)
    }

    @Test @MainActor func lockedLayerRejectsNewMarkup() throws {
        let model = ImageMarkupModel(image: makeImage())
        let layer = try #require(model.selectedLayerID)
        model.toggleLayerLock(id: layer)
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 20, y: 20)],
            colorHex: "#111111",
            width: 3,
            opacity: 1
        )))
        #expect(model.selectedLayer?.annotations.isEmpty == true)
    }

    @Test @MainActor func eraserOnlyRemovesMarkupFromTheSelectedLayer() throws {
        let model = ImageMarkupModel(image: makeImage())
        let first = try #require(model.selectedLayerID)
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 40, y: 50), CGPoint(x: 120, y: 50)],
            colorHex: "#FF3B30",
            width: 4,
            opacity: 1
        )))

        model.addLayer()
        let second = try #require(model.selectedLayerID)
        model.commit(.stroke(MarkupStroke(
            points: [CGPoint(x: 40, y: 50), CGPoint(x: 120, y: 50)],
            colorHex: "#007AFF",
            width: 4,
            opacity: 1
        )))

        model.beginEraseStroke()
        model.erase(at: CGPoint(x: 80, y: 50), radius: 8)
        #expect(model.layers.first(where: { $0.id == second })?.annotations.isEmpty == true)
        #expect(model.layers.first(where: { $0.id == first })?.annotations.count == 1)

        model.undo()
        #expect(model.layers.first(where: { $0.id == second })?.annotations.count == 1)
    }

    @Test @MainActor func adjustmentsCanBeAppliedAndUndone() throws {
        let model = ImageMarkupModel(image: makeSolidImage(color: .systemRed))
        #expect(!model.hasAdjustments)

        model.setAdjustments { $0.saturation = 0 }
        #expect(model.hasAdjustments)
        let state = try #require(model.state)
        var image = try #require(ImageMarkupRenderer.composedImage(state))
        var sample = pixel(in: image, x: 100, y: 60)
        #expect(abs(Int(sample.0) - Int(sample.1)) < 12)
        #expect(abs(Int(sample.1) - Int(sample.2)) < 12)

        model.applyAdjustments()
        #expect(!model.hasAdjustments)
        image = try #require(model.state?.image)
        sample = pixel(in: image, x: 100, y: 60)
        #expect(abs(Int(sample.0) - Int(sample.1)) < 12)
        #expect(abs(Int(sample.1) - Int(sample.2)) < 12)

        model.undo()
        #expect(model.hasAdjustments)
    }

    @Test @MainActor func flipHorizontalSwapsTheEdgesAndIsUndoable() throws {
        let model = ImageMarkupModel(image: makeTwoToneImage(width: 20, height: 10))

        model.flip(horizontal: true)
        let flipped = try #require(model.state?.image)
        let left = pixel(in: flipped, x: 2, y: 5)
        let right = pixel(in: flipped, x: 17, y: 5)
        #expect(left.2 > 200)
        #expect(left.0 < 80)
        #expect(right.0 > 200)
        #expect(right.2 < 80)

        model.undo()
        let restored = try #require(model.state?.image)
        #expect(pixel(in: restored, x: 2, y: 5).0 > 200)
    }

    @Test @MainActor func selectionMovesMarkupAndUndoRestoresPosition() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Move me",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))

        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)
        #expect(model.selection != nil)
        #expect(model.selectedText?.origin == CGPoint(x: 40, y: 40))

        model.beginContinuousEdit()
        model.moveSelection(by: CGPoint(x: 20, y: 10))
        model.moveSelection(by: CGPoint(x: 5, y: 5))
        model.endContinuousEdit()
        #expect(model.selectedText?.origin == CGPoint(x: 65, y: 55))

        model.undo()
        #expect(model.selection == nil)
        let annotation = try #require(model.state?.annotations.first)
        guard case .text(let text) = annotation else {
            Issue.record("Expected the restored annotation to be text")
            return
        }
        #expect(text.origin == CGPoint(x: 40, y: 40))
    }

    @Test @MainActor func selectionRespectsLayerVisibilityAndLocks() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Bottom",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))
        let bottomLayer = try #require(model.selectedLayerID)

        model.addLayer()
        model.commit(.text(MarkupText(
            text: "Top",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))
        let topLayer = try #require(model.selectedLayerID)

        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)
        #expect(model.selectedLayerID == topLayer)

        model.toggleLayerVisibility(id: topLayer)
        #expect(model.selection == nil)
        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)
        #expect(model.selectedLayerID == bottomLayer)

        model.toggleLayerLock(id: bottomLayer)
        let before = model.selectedText?.origin
        model.beginContinuousEdit()
        model.moveSelection(by: CGPoint(x: 40, y: 40))
        model.endContinuousEdit()
        #expect(model.selectedText?.origin == before)
    }

    @Test @MainActor func duplicateAndDeleteSelectionAreUndoable() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.shape(MarkupShape(
            kind: .rectangle,
            start: CGPoint(x: 60, y: 40),
            end: CGPoint(x: 160, y: 90),
            colorHex: "#007AFF",
            width: 4
        )))
        model.selectAnnotation(at: CGPoint(x: 100, y: 60), tolerance: 4)
        #expect(model.selection?.index == 0)

        model.duplicateSelection()
        #expect(model.state?.annotations.count == 2)
        #expect(model.selection?.index == 1)

        model.deleteSelection()
        #expect(model.state?.annotations.count == 1)

        model.undo()
        #expect(model.state?.annotations.count == 2)
    }

    @Test @MainActor func selectedTextCanBeEditedAndCleared() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Before",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))
        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)

        model.replaceSelectedText(with: "After")
        #expect(model.selectedText?.text == "After")
        #expect(model.state?.annotations.count == 1)

        model.replaceSelectedText(with: "   ")
        #expect(model.state?.annotations.isEmpty == true)

        model.undo()
        #expect(model.state?.annotations.count == 1)
    }

    @Test func resizeHandlesStayAnchoredAndCanKeepRatios() {
        let bounds = CGRect(x: 10, y: 20, width: 100, height: 50)

        let free = MarkupResizeHandle.bottomRight.resizedBounds(
            from: bounds,
            to: CGPoint(x: 210, y: 120),
            uniform: false
        )
        #expect(free == CGRect(x: 10, y: 20, width: 200, height: 100))

        let constrained = MarkupResizeHandle.bottomRight.resizedBounds(
            from: bounds,
            to: CGPoint(x: 210, y: 40),
            uniform: true
        )
        #expect(constrained.minX == 10)
        #expect(constrained.minY == 20)
        #expect(abs(constrained.width / constrained.height - 2) < 0.001)

        let edge = MarkupResizeHandle.right.resizedBounds(
            from: bounds,
            to: CGPoint(x: 210, y: 0),
            uniform: true
        )
        #expect(abs(edge.width / edge.height - 2) < 0.001)
        #expect(abs(edge.midY - bounds.midY) < 0.001)
        #expect(edge.minX == 10)

        let crossed = MarkupResizeHandle.left.resizedBounds(
            from: bounds,
            to: CGPoint(x: 400, y: 30),
            uniform: false
        )
        #expect(crossed.width == 4)
        #expect(crossed.minX == 106)
    }

    @Test @MainActor func resizingSelectionScalesGeometryAndIsUndoable() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.shape(MarkupShape(
            kind: .rectangle,
            start: CGPoint(x: 40, y: 30),
            end: CGPoint(x: 120, y: 90),
            colorHex: "#007AFF",
            width: 4
        )))
        model.selectAnnotation(at: CGPoint(x: 80, y: 60), tolerance: 4)
        let original = try #require(model.selectedAnnotation)
        let start = original.bounds
        let target = MarkupResizeHandle.bottomRight.resizedBounds(
            from: start,
            to: CGPoint(x: 200, y: 150),
            uniform: false
        )

        model.beginContinuousEdit()
        model.replaceSelection(with: original.scaled(from: start, to: target))
        model.endContinuousEdit()

        let resized = try #require(model.selectedAnnotation)
        #expect(abs(resized.bounds.minX - target.minX) < 0.1)
        #expect(abs(resized.bounds.minY - target.minY) < 0.1)
        #expect(abs(resized.bounds.width - target.width) < 0.1)
        #expect(abs(resized.bounds.height - target.height) < 0.1)
        #expect(model.canUndo)

        model.undo()
        let restored = try #require(model.state?.annotations.first)
        guard case .shape(let shape) = restored else {
            Issue.record("Expected the restored annotation to be a rectangle")
            return
        }
        #expect(shape.start == CGPoint(x: 40, y: 30))
        #expect(shape.end == CGPoint(x: 120, y: 90))
    }

    @Test @MainActor func resizingTextScalesFontAndOrigin() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Scale",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 20,
            colorHex: "#111111"
        )))
        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)
        let original = try #require(model.selectedAnnotation)
        let start = original.bounds
        let target = CGRect(
            x: start.minX,
            y: start.minY,
            width: start.width * 2,
            height: start.height * 2
        )

        model.replaceSelection(with: original.scaled(from: start, to: target))

        let text = try #require(model.selectedText)
        #expect(abs(text.fontSize - 40) < 0.001)
        #expect(text.origin == CGPoint(x: 40, y: 40))
        let resizedWidth = model.selectedAnnotation?.bounds.width ?? 0
        #expect(abs(resizedWidth - target.width) < 0.001)
    }

    @Test @MainActor func paletteRecoloursTheSelectedObjectAndIsUndoable() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Colour me",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))
        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)
        #expect(model.colorHex == "#111111")

        model.useColor("#FF3B30")
        #expect(model.colorHex == "#FF3B30")
        #expect(model.selectedText?.colorHex == "#FF3B30")

        model.undo()
        #expect(model.selection == nil)
        let restored = try #require(model.state?.annotations.first)
        guard case .text(let text) = restored else {
            Issue.record("Expected the restored annotation to be text")
            return
        }
        #expect(text.colorHex == "#111111")
    }

    @Test @MainActor func lockedLayerRejectsResizeAndRecolour() throws {
        let model = ImageMarkupModel(image: makeImage())
        model.commit(.text(MarkupText(
            text: "Locked",
            origin: CGPoint(x: 40, y: 40),
            fontSize: 16,
            colorHex: "#111111"
        )))
        let layer = try #require(model.selectedLayerID)
        model.toggleLayerLock(id: layer)
        model.selectAnnotation(at: CGPoint(x: 50, y: 50), tolerance: 6)

        let original = try #require(model.selectedAnnotation)
        let start = original.bounds
        model.replaceSelection(with: original.scaled(
            from: start,
            to: start.insetBy(dx: -20, dy: -20)
        ))
        model.useColor("#FF3B30")

        let unchanged = try #require(model.selectedAnnotation)
        #expect(unchanged.bounds == start)
        #expect(unchanged.colorHex == "#111111")
    }

    @Test @MainActor func cropAspectRectsGrowFromTheAnchor() throws {
        let square = MarkupCropAspect.rect(
            from: CGPoint(x: 10, y: 10),
            to: CGPoint(x: 110, y: 50),
            ratio: 1
        )
        #expect(square == CGRect(x: 10, y: 10, width: 100, height: 100))

        let wide = MarkupCropAspect.rect(
            from: CGPoint(x: 100, y: 100),
            to: CGPoint(x: 0, y: 60),
            ratio: 16.0 / 9.0
        )
        #expect(wide.maxX == 100)
        #expect(wide.maxY == 100)
        #expect(abs(wide.width - 100) < 0.001)
        #expect(abs(wide.height - 56.25) < 0.001)

        #expect(MarkupCropAspect.original.ratio(for: CGSize(width: 200, height: 100)) == 2)
        #expect(MarkupCropAspect.free.ratio(for: CGSize(width: 200, height: 100)) == nil)
    }

    @Test @MainActor func smoothedMultiPointStrokesStillRenderInk() throws {
        let model = ImageMarkupModel(image: makeSolidImage(color: .white))
        model.commit(.stroke(MarkupStroke(
            points: [
                CGPoint(x: 20, y: 80),
                CGPoint(x: 60, y: 40),
                CGPoint(x: 100, y: 80),
                CGPoint(x: 140, y: 40),
                CGPoint(x: 180, y: 80),
            ],
            colorHex: "#FF0000",
            width: 8,
            opacity: 1
        )))

        let state = try #require(model.state)
        let image = try #require(ImageMarkupRenderer.composedImage(state))
        var redPixels = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let sample = pixel(in: image, x: x, y: y)
                if sample.0 > 150, sample.1 < 100, sample.2 < 100 {
                    redPixels += 1
                }
            }
        }
        #expect(redPixels > 100, "The smoothed stroke must still draw visible ink")
    }

    @Test @MainActor func zoomStepsClampBetweenFitAndTheMaximum() throws {
        let model = ImageMarkupModel(image: makeImage())
        #expect(model.zoom == 1)

        model.zoomOut()
        #expect(model.zoom == 1, "Fit is the minimum zoom")

        model.zoomIn()
        #expect(model.zoom == 1.5)
        model.zoomIn()
        #expect(model.zoom == 2)

        model.setZoom(0.25)
        #expect(model.zoom == 1)

        model.setZoom(500)
        #expect(model.zoom == ImageMarkupModel.maximumZoom)

        model.zoomToFit()
        #expect(model.zoom == 1)
    }

    @Test @MainActor func replacingAnImageKeepsItsAltTextAndAdoptsTheNewAspectRatio() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-markup-\\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let workspace = Workspace(repository: NotesRepository(folderURL: folder))
        let original = try workspace.repository.storeImage(
            pngData(width: 200, height: 120),
            fileExtension: "png"
        )
        let id = try #require(workspace.addImage(
            fileName: original,
            at: CGPoint(x: 80, y: 100)
        ))
        let before = try #require(workspace.activeDocument?.item(id: id))
        let updated = try workspace.repository.storeImage(
            pngData(width: 300, height: 100),
            fileExtension: "png"
        )

        workspace.updateImage(id: id, fileName: updated)

        let after = try #require(workspace.activeDocument?.item(id: id))
        #expect(after.image?.fileName == updated)
        #expect(after.image?.altText == before.image?.altText)
        #expect(abs(after.height - after.width / 3) < 0.01)
        #expect(workspace.canUndo)
    }
}
