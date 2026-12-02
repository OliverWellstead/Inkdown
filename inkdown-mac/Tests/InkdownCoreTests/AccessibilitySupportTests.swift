import Testing
@testable import Inkdown

@MainActor
@Suite("Accessibility support")
struct AccessibilitySupportTests {
    @Test func textSizesGrowMonotonically() {
        let scales = InkTextSize.allCases.map(\.scale)
        #expect(scales.first == 1)
        #expect(scales == scales.sorted())
        #expect(Set(scales).count == scales.count)
        #expect(InkTextSize.allCases.allSatisfy { !$0.label.isEmpty })
    }

    @Test func textSizeSteppingStopsAtTheEnds() {
        #expect(InkTextSize.standard.nextSmaller == nil)
        #expect(InkTextSize.standard.nextLarger == .large)
        #expect(InkTextSize.large.nextLarger == .extraLarge)
        #expect(InkTextSize.extraLarge.nextLarger == .largest)
        #expect(InkTextSize.largest.nextLarger == nil)
        #expect(InkTextSize.largest.nextSmaller == .extraLarge)
    }

    @Test func everyInkPaletteColorHasAReadableName() {
        for hex in Theme.inkPalette {
            let name = AccessibilitySupport.inkColorName(for: hex)
            #expect(name != hex, "Missing a spoken name for \(hex)")
            #expect(!name.isEmpty)
        }
    }

    @Test func unknownInkColorFallsBackToItsValue() {
        #expect(AccessibilitySupport.inkColorName(for: "#123456") == "#123456")
    }
}
