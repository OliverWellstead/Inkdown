import InkdownCore

/// Bounded undo/redo state for one note. Keeping the byte accounting and
/// trimming here makes the limit testable and keeps `Workspace` focused on
/// commands rather than history storage.
@MainActor
struct UndoHistory {
    struct State: Sendable {
        var undo: [CanvasDocument]
        var redo: [CanvasDocument]
        var undoBytes: Int
        var redoBytes: Int
        var totalBytes: Int { undoBytes + redoBytes }
    }

    var undo: [CanvasDocument] = []
    var redo: [CanvasDocument] = []
    var undoBytes = 0
    var redoBytes = 0
    private static let maximumEntries = 200
    private static let maximumBytes = 24_000_000

    var canUndo: Bool { !undo.isEmpty }
    var canRedo: Bool { !redo.isEmpty }

    var state: State {
        State(undo: undo, redo: redo, undoBytes: undoBytes, redoBytes: redoBytes)
    }

    mutating func checkpoint(_ document: CanvasDocument) {
        pushUndo(document)
        clearRedo()
    }

    mutating func pushUndo(_ document: CanvasDocument) {
        undo.append(document)
        undoBytes += Self.estimatedBytes(document)
        Self.trim(&undo, bytes: &undoBytes)
    }

    mutating func pushRedo(_ document: CanvasDocument) {
        redo.append(document)
        redoBytes += Self.estimatedBytes(document)
        Self.trim(&redo, bytes: &redoBytes)
    }

    mutating func takeUndo(current: CanvasDocument) -> CanvasDocument? {
        guard let previous = undo.popLast() else { return nil }
        undoBytes = max(0, undoBytes - Self.estimatedBytes(previous))
        pushRedo(current)
        return previous
    }

    mutating func takeRedo(current: CanvasDocument) -> CanvasDocument? {
        guard let next = redo.popLast() else { return nil }
        redoBytes = max(0, redoBytes - Self.estimatedBytes(next))
        pushUndo(current)
        return next
    }

    mutating func clearRedo() {
        redo.removeAll()
        redoBytes = 0
    }

    mutating func restore(_ state: State) {
        undo = state.undo
        redo = state.redo
        undoBytes = state.undoBytes
        redoBytes = state.redoBytes
    }

    mutating func reset() {
        undo.removeAll()
        redo.removeAll()
        undoBytes = 0
        redoBytes = 0
    }

    private static func trim(_ stack: inout [CanvasDocument], bytes: inout Int) {
        while (stack.count > Self.maximumEntries || bytes > Self.maximumBytes)
            && stack.count > 1 {
            bytes -= Self.estimatedBytes(stack.removeFirst())
        }
    }

    static func estimatedBytes(_ document: CanvasDocument) -> Int {
        var bytes = 512 + document.items.count * 240
        for item in document.items {
            bytes += item.paragraph?.markdown.utf8.count ?? 0
            bytes += item.textBox?.text.utf8.count ?? 0
            bytes += item.image?.fileName.utf8.count ?? 0
            if let drawing = item.drawing {
                bytes += drawing.points.count * MemoryLayout<Vec2>.stride + 128
            }
            if let chart = item.chart {
                bytes += chart.title.utf8.count + chart.labels.reduce(0) { $0 + $1.utf8.count }
                for series in chart.series {
                    bytes += series.name.utf8.count + series.values.count * MemoryLayout<Double>.stride
                    bytes += (series.expressions ?? []).reduce(0) { $0 + $1.utf8.count }
                }
                bytes += (chart.errorBars ?? []).reduce(0) {
                    $0 + ($1.lower.count + $1.upper.count) * MemoryLayout<Double>.stride
                }
            }
            if let graph = item.graph {
                bytes += graph.title.utf8.count
                for function in graph.functions {
                    bytes += function.expression.utf8.count + function.label.utf8.count
                }
                bytes += graph.parameters.count * 128
            }
        }
        return bytes
    }
}
