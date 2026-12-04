import Foundation
import Testing
@testable import InkdownCore

@Suite("Image references")
struct ImageReferencesTests {
    @Test func collectsEveryMarkdownImageSpelling() {
        let markdown = """
        ![[photo.png]]
        ![[sized.png|300x200]]
        ![[aliased.png|An alias]]
        ![alt](images/linked.png)
        ![alt][ref]
        [ref]: images/reference.png

        <img src="images/quoted.png">
        <img src=images/unquoted.png>
        <img src="images/amp&amp;.png">
        """
        let references = ImageReferences.collecting(fromMarkdown: markdown)
        for name in [
            "photo.png", "sized.png", "aliased.png", "linked.png",
            "reference.png", "quoted.png", "unquoted.png", "amp&.png",
        ] {
            #expect(references.contains(name), "Missing reference to \(name)")
        }
    }

    @Test func decodesPercentEncodedNames() {
        let references = ImageReferences.collecting(
            fromMarkdown: "![alt](images/photo%20one.png)"
        )
        #expect(references.contains("photo one.png"))
        #expect(references.contains("images/photo one.png"))
    }

    @Test func ignoresPlainMarkdownLinks() {
        let references = ImageReferences.collecting(
            fromMarkdown: "[A note](images/not-an-embed.png)"
        )
        #expect(references.isEmpty)
    }

    @Test func collectsImageItemsAndTextBoxes() {
        var document = CanvasDocument(title: "Pictures")
        document.items = [
            CanvasItem(
                x: 0, y: 0, width: 200, height: 200,
                kind: .image(ImageData(fileName: "canvas.png", altText: "Canvas"))
            ),
            CanvasItem(
                x: 0, y: 0, width: 300, height: 120,
                kind: .textBox(TextBoxData(text: "![[annotation.png]]"))
            ),
            CanvasItem(
                x: 0, y: 0, width: 300, height: 120,
                kind: .paragraph(ParagraphData(markdown: "![alt](images/prose.png)"))
            ),
        ]
        let references = ImageReferences.collecting(from: document)
        #expect(references.contains("canvas.png"))
        #expect(references.contains("annotation.png"))
        #expect(references.contains("prose.png"))
    }
}
