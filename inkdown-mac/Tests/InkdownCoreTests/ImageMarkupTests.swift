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
