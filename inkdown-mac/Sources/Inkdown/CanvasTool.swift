import InkdownCore
import SwiftUI

enum CanvasTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case lasso
    case text
    case pen
    case highlighter
    case eraser
    case line
    case arrow
    case rectangle
    case ellipse
    case diamond
    case chart
    case graph

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: "Select"
        case .lasso: "Lasso"
        case .text: "Text"
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .eraser: "Eraser"
        case .line: "Line"
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .diamond: "Diamond"
        case .chart: "Chart"
        case .graph: "Graph"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .lasso: "lasso"
        case .text: "textformat"
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .diamond: "diamond"
        case .chart: "chart.xyaxis.line"
        case .graph: "function"
        }
    }

    var helpText: String {
        "\(helpDescription) (\(shortcutKey.isEmpty ? "unassigned" : shortcutKey.uppercased()))"
    }

    private var helpDescription: String {
        switch self {
        case .select: "Select and move objects"
        case .lasso: "Drag around ink to select it"
        case .text: "Click the page to place a text box"
        case .pen: "Draw freehand ink"
        case .highlighter: "Swipe a highlighter over anything"
        case .eraser: "Erase ink strokes"
        case .line: "Draw a straight line"
        case .arrow: "Draw an arrow"
        case .rectangle: "Draw a rectangle"
        case .ellipse: "Draw an ellipse"
        case .diamond: "Draw a diamond"
        case .chart: "Click the page to place a chart"
        case .graph: "Click the page to place a function graph"
        }
    }

    var defaultShortcutKey: String {
        switch self {
        case .select: "v"
        case .lasso: "q"
        case .text: "t"
        case .pen: "p"
        case .highlighter: "h"
        case .eraser: "e"
        case .line: "l"
        case .arrow: "a"
        case .rectangle: "r"
        case .ellipse: "o"
        case .diamond: "d"
        case .chart: "c"
        case .graph: "g"
        }
    }

    private static let shortcutPrefix = "inkdown.tool-shortcut."

    /// Keys that must not be captured as tool shortcuts because they are used
    /// for editing or navigation. Whitespace is trimmed before this check, so
    /// only non-printing control keys need to be listed explicitly.
    static let reservedShortcutKeys: Set<String> = ["\u{1B}", "\u{7F}", "\n", "\r", "\t"]

    /// Single-key tool shortcut, customisable from Settings. An explicitly
    /// cleared key stays disabled; only a missing preference uses the default.
    var shortcutKey: String {
        guard let stored = UserDefaults.standard.string(
            forKey: Self.shortcutPrefix + rawValue
        ) else { return defaultShortcutKey }
        return stored.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .first
            .map(String.init) ?? ""
    }

    @discardableResult
    func setShortcutKey(_ key: String) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().first.map(String.init) ?? ""
        guard !Self.reservedShortcutKeys.contains(clean) else { return false }
        UserDefaults.standard.set(clean, forKey: Self.shortcutPrefix + rawValue)
        return true
    }

    func resetShortcutKey() {
        UserDefaults.standard.removeObject(forKey: Self.shortcutPrefix + rawValue)
    }

    var drawingTool: DrawingTool? {
        switch self {
        case .pen: .pen
        case .highlighter: .highlighter
        case .line: .line
        case .arrow: .arrow
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .diamond: .diamond
        default: nil
        }
    }

    var isDrawingTool: Bool { drawingTool != nil }

    var usesInkColor: Bool {
        isDrawingTool
    }
}
