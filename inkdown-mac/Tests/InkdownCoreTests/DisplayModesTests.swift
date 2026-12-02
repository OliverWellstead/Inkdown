import Foundation
import Testing
@testable import InkdownCore

@Suite("Display modes", .serialized)
struct DisplayModesTests {
    init() {
        UserDefaults.standard.removeObject(forKey: ReadingAid.storageKey)
        UserDefaults.standard.removeObject(forKey: ColorVisionMode.storageKey)
    }

    // MARK: Reading aids

    @Test func standardReadingAidIsNeutral() {
        let standard = ReadingAid.standard
        #expect(standard.sizeScale == 1)
        #expect(standard.lineHeightScale == 1)
        #expect(standard.paragraphSpacingScale == 1)
        #expect(standard.tracking == 0)
        #expect(standard.maxLineWidth == nil)
        #expect(!standard.usesRoundedFont)
        #expect(standard.pageHex == "#FFFFFF")
        #expect(standard.pageDarkHex == "#000000")
        #expect(!standard.isEnabled)
    }

    @Test func readingAidsGrowMonotonically() {
        let aids = ReadingAid.allCases
        #expect(aids.map(\.sizeScale) == aids.map(\.sizeScale).sorted())
        #expect(aids.map(\.lineHeightScale) == aids.map(\.lineHeightScale).sorted())
        #expect(aids.map(\.tracking) == aids.map(\.tracking).sorted())
        #expect(Set(aids.map(\.label)).count == aids.count)

        for aid in aids where aid != .standard {
            #expect(aid.isEnabled)
            #expect(aid.usesRoundedFont)
            #expect(aid.maxLineWidth != nil)
            #expect(aid.sizeScale > 1)
            #expect(aid.lineHeightScale > 1)
            #expect(aid.tracking > 0)
            #expect(aid.pageHex != "#FFFFFF")
        }
    }

    @Test func readingAidReadsItsStoredValueAndFallsBack() {
        UserDefaults.standard.set(ReadingAid.spacious.rawValue, forKey: ReadingAid.storageKey)
        #expect(ReadingAid.current == .spacious)
        UserDefaults.standard.set("not-a-mode", forKey: ReadingAid.storageKey)
        #expect(ReadingAid.current == .standard)
    }

    @Test func dyslexiaAidsNarrowTheMeasure() {
        guard let comfortable = ReadingAid.comfortable.maxLineWidth,
              let spacious = ReadingAid.spacious.maxLineWidth else {
            Issue.record("Dyslexia aids should narrow the measure")
            return
        }
        #expect(comfortable > spacious)
    }

    // MARK: Colour vision

    @Test func everyPaletteIsUniqueAndComplete() {
        for mode in ColorVisionMode.allCases {
            for palette in [mode.palette, mode.darkPalette] {
                #expect(palette.count == 8, "\(mode.label) palette should have eight series")
                #expect(
                    Set(palette.map { $0.uppercased() }).count == palette.count,
                    "\(mode.label) palette contains a duplicate colour"
                )
                for hex in palette {
                    #expect(RGB(hex: hex) != nil, "Invalid palette colour \(hex) in \(mode.label)")
                }
            }
        }
    }

    @Test func standardModeLeavesEveryColourAlone() {
        for hex in ["#2F6B4F", "#E69F00", "#123456", "#FFFFFF", "#111111"] {
            #expect(ColorVisionMode.standard.mapped(hex) == hex)
        }
        #expect(!ColorVisionMode.standard.isEnabled)
    }

    @Test func neutralColoursAreNotRecoloured() {
        for mode in ColorVisionMode.allCases {
            for hex in ["#111111", "#FFFFFF", "#6E6E6E", "#5F6368"] {
                #expect(
                    mode.mapped(hex) == hex,
                    "\(mode.label) should leave neutral \(hex) alone"
                )
            }
        }
    }

    @Test func chromaticColoursSnapIntoTheModePalette() {
        let subject = "#2F6B4F"
        for mode in ColorVisionMode.allCases where mode != .standard {
            let mapped = mode.mapped(subject)
            #expect(
                mode.palette.contains(mapped),
                "\(mode.label) mapped \(subject) to \(mapped), outside its palette"
            )
            #expect(mapped != subject)
        }
    }

    @Test func darkModeUsesTheDarkPalette() {
        for mode in ColorVisionMode.allCases where mode != .standard {
            let mapped = mode.mapped("#2F6B4F", dark: true)
            #expect(
                mode.darkPalette.contains(mapped),
                "\(mode.label) dark mapping produced \(mapped)"
            )
        }
    }

    @Test func chartPaletteKeepsDistinctSeriesInEveryMode() {
        for mode in ColorVisionMode.allCases where mode != .standard {
            let mapped = ChartData.palette.map { mode.mapped($0) }
            #expect(
                Set(mapped).count == mapped.count,
                "\(mode.label) collapsed two chart series onto one colour: \(mapped)"
            )
            for (index, hex) in mapped.enumerated() {
                #expect(hex.uppercased() == mode.palette[index].uppercased())
            }
        }
    }

    @Test func everyKnownChartColourStaysInsideThePalette() {
        for mode in ColorVisionMode.allCases where mode != .standard {
            for hex in ChartData.palette + ColorVisionMode.standard.palette {
                #expect(
                    mode.palette.contains(mode.mapped(hex)),
                    "\(mode.label) mapped \(hex) outside its palette"
                )
            }
        }
    }

    @Test func achromatopsiaProducesGreys() {
        for hex in ColorVisionMode.achromatopsia.palette {
            guard let color = RGB(hex: hex) else {
                Issue.record("Invalid grey \(hex)")
                continue
            }
            #expect(
                max(color.r, max(color.g, color.b)) - min(color.r, min(color.g, color.b)) <= 0.02,
                "\(hex) is not a neutral grey"
            )
        }
        let mapped = ColorVisionMode.achromatopsia.mapped("#2F6B4F")
        guard let grey = RGB(hex: mapped) else {
            Issue.record("Mapped colour is not a hex value")
            return
        }
        #expect(abs(grey.r - grey.g) < 0.01)
        #expect(abs(grey.g - grey.b) < 0.01)
    }

    @Test func colorVisionModeReadsItsStoredValue() {
        UserDefaults.standard.set(ColorVisionMode.deuteranopia.rawValue, forKey: ColorVisionMode.storageKey)
        #expect(ColorVisionMode.current == .deuteranopia)
        UserDefaults.standard.set("bogus", forKey: ColorVisionMode.storageKey)
        #expect(ColorVisionMode.current == .standard)
    }

    @Test func accentColoursDifferFromTheStandardGreen() {
        for mode in ColorVisionMode.allCases where mode != .standard {
            #expect(mode.accentHex != ColorVisionMode.standard.accentHex)
            #expect(mode.pageAccentHex != ColorVisionMode.standard.pageAccentHex)
            #expect(!mode.summary.isEmpty)
            #expect(!mode.label.isEmpty)
        }
    }
}
