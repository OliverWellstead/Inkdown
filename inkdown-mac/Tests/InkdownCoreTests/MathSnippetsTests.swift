import AppKit
import Foundation
import SwiftMath
import Testing
@testable import InkdownCore

@Suite("Math snippets")
struct MathSnippetCatalogTests {
    @Test func catalogCoversEverySpecialistTopic() {
        #expect(MathSnippetCatalog.all.count >= 40)
        #expect(Set(MathSnippetCatalog.all.map(\.id)).count == MathSnippetCatalog.all.count)
        for category in MathSnippetCategory.allCases {
            #expect(!MathSnippetCatalog.snippets(in: category).isEmpty, "Missing snippets for \(category.title)")
        }
    }

    @Test func everySnippetIsWellFormed() {
        for snippet in MathSnippetCatalog.all {
            #expect(!snippet.title.isEmpty)
            #expect(!snippet.latex.isEmpty)
            #expect(snippet.latex.components(separatedBy: MathSnippet.placeholder).count <= 2)
            #expect(
                snippet.latex.filter { $0 == "{" }.count == snippet.latex.filter { $0 == "}" }.count,
                "Unbalanced braces in \(snippet.id)"
            )
            #expect(snippet.latex.contains("$0") || !snippet.latex.contains("$"), "Stray dollar in \(snippet.id)")
        }
    }

    @Test func searchesTitlesTopicsAndKeywords() {
        #expect(MathSnippetCatalog.search("integral").contains { $0.id == "definite-integral" })
        #expect(MathSnippetCatalog.search("dot product").contains { $0.id == "dot-product" })
        #expect(MathSnippetCatalog.search("DE MOIVRE").contains { $0.id == "de-moivre" })
        #expect(MathSnippetCatalog.search("normal").contains { $0.id == "normal-distribution" })
        #expect(MathSnippetCatalog.search("matrix 3x3").contains { $0.id == "matrix-3x3" })
        #expect(MathSnippetCatalog.search("").count == MathSnippetCatalog.all.count)
        #expect(MathSnippetCatalog.search("not-a-real-snippet").isEmpty)
    }

    @Test func findsSnippetsByID() {
        #expect(MathSnippetCatalog.snippet(id: "fraction")?.title == "Fraction")
        #expect(MathSnippetCatalog.snippet(id: "missing") == nil)
    }
}

@Suite("Math typesetting")
struct MathSnippetTypesettingTests {
    /// Guards the catalog against LaTeX SwiftMath cannot render. The app uses
    /// the same SwiftMath bridge, so a passing snippet will typeset on the page.
    @Test @MainActor func everySnippetTypesets() {
        for snippet in MathSnippetCatalog.all {
            let latex = snippet.latex.replacingOccurrences(of: MathSnippet.placeholder, with: "x")
            let builder = MTMathImage(
                latex: latex,
                fontSize: 16,
                textColor: .black,
                labelMode: .text,
                textAlignment: .left
            )
            let (error, image) = builder.asImage()
            #expect(image != nil, "\(snippet.id): \(error?.localizedDescription ?? "no image")")
        }
    }
}

@Suite("Math context")
struct MathContextDetectorTests {
    @Test func detectsProse() {
        let text = "The area is $\\pi r^2$."
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 4) == .prose)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: (text as NSString).length) == .prose)
    }

    @Test func detectsInlineMath() {
        let text = "The area is $\\pi r^2$."
        let start = (text as NSString).range(of: "$").location
        #expect(MathContextDetector.context(in: text, atUTF16Offset: start + 1) == .inline)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: start + 5) == .inline)
    }

    @Test func ignoresEscapedDollars() {
        let text = "It costs \\$5 and then $x$."
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 7) == .prose)
        let math = (text as NSString).range(of: "$x$").location
        #expect(MathContextDetector.context(in: text, atUTF16Offset: math + 1) == .inline)
    }

    @Test func detectsMultiLineDisplayMath() {
        let text = "$$\n\\int x \\, dx\n$$"
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 3) == .display)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 7) == .display)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: (text as NSString).length) == .prose)
    }

    @Test func detectsOneLineDisplayMath() {
        let text = "$$x^2 + 1$$"
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 3) == .display)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 6) == .display)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: (text as NSString).length) == .prose)
    }

    @Test func detectsDisplayMathWithIndentation() {
        let text = "  $$\n  f(x) = x^2\n  $$"
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 8) == .display)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: (text as NSString).length) == .prose)
    }

    @Test func treatsTheOpenerLineAsProseBeforeTheDollars() {
        let text = "$$x$$"
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 0) == .prose)
        #expect(MathContextDetector.context(in: text, atUTF16Offset: 1) == .prose)
    }
}

@Suite("Math insertion")
struct MathInsertionPlannerTests {
    @Test func insertsInlineMathAroundSelection() {
        let plan = MathInsertionPlanner.inlineMath(selection: "x + 1", context: .prose)
        #expect(plan?.text == "$x + 1$")
        #expect(plan?.selection == NSRange(location: 6, length: 0))
    }

    @Test func insertsAnInlinePairWithTheCaretInside() {
        let plan = MathInsertionPlanner.inlineMath(selection: nil, context: .prose)
        #expect(plan?.text == "$ $")
        #expect(plan?.selection == NSRange(location: 1, length: 1))
    }

    @Test func flattensLineBreaksInInlineMath() {
        let plan = MathInsertionPlanner.inlineMath(selection: "a\nb", context: .prose)
        #expect(plan?.text == "$a b$")
        #expect(plan?.selection == NSRange(location: 4, length: 0))
    }

    @Test func doesNotNestInlineMath() {
        #expect(MathInsertionPlanner.inlineMath(selection: nil, context: .inline) == nil)
        #expect(MathInsertionPlanner.inlineMath(selection: nil, context: .display) == nil)
    }

    @Test func insertsDisplayMathOnItsOwnLines() {
        let plan = MathInsertionPlanner.displayMath(
            selection: "x = 1",
            leadingNewline: false,
            trailingNewline: false
        )
        #expect(plan.text == "$$\nx = 1\n$$")
        #expect(plan.selection == NSRange(location: 8, length: 0))
    }

    @Test func addsNewlinesOnlyWhenNeeded() {
        let plan = MathInsertionPlanner.displayMath(
            selection: nil,
            leadingNewline: true,
            trailingNewline: true
        )
        #expect(plan.text == "\n$$\n\n$$\n")
        #expect(plan.selection == NSRange(location: 4, length: 0))
    }

    @Test func snippetPlacesCaretInsideTheFirstArgument() {
        let fraction = MathSnippetCatalog.snippet(id: "fraction")!
        let plan = MathInsertionPlanner.snippet(fraction, selection: nil, context: .inline)
        #expect(plan.text == "\\frac{}{}")
        #expect(plan.selection == NSRange(location: 6, length: 0))
    }

    @Test func snippetSubstitutesTheSelection() {
        let fraction = MathSnippetCatalog.snippet(id: "fraction")!
        let plan = MathInsertionPlanner.snippet(fraction, selection: "x", context: .inline)
        #expect(plan.text == "\\frac{x}{}")
        #expect(plan.selection == NSRange(location: 7, length: 0))
    }

    @Test func wrapsSnippetsInProseOnly() {
        let fraction = MathSnippetCatalog.snippet(id: "fraction")!
        let prose = MathInsertionPlanner.snippet(fraction, selection: nil, context: .prose)
        #expect(prose.text == "$\\frac{}{}$")
        #expect(prose.selection == NSRange(location: 7, length: 0))

        let inline = MathInsertionPlanner.snippet(fraction, selection: nil, context: .inline)
        #expect(inline.text == "\\frac{}{}")
    }

    @Test func snippetsWithoutAPlaceholderPutTheCaretAtTheEnd() {
        let theorem = MathSnippetCatalog.snippet(id: "de-moivre")!
        let plan = MathInsertionPlanner.snippet(theorem, selection: nil, context: .display)
        #expect(plan.text == theorem.latex)
        #expect(plan.selection.location == (theorem.latex as NSString).length)
    }
}
