import Foundation

/// Cached line starts for a code file.
///
/// The editor updates this index when the text changes, so moving the caret
/// and drawing the line-number ruler do not rescan the file each time.
public struct CodeLineIndex: Equatable, Sendable {
    public private(set) var lineStarts: [Int]
    public private(set) var length: Int

    public init(_ text: String = "") {
        lineStarts = [0]
        length = 0
        rebuild(text)
    }

    public var lineCount: Int { lineStarts.count }

    /// One-based line and column for a UTF-16 caret offset.
    public func position(at offset: Int) -> (line: Int, column: Int) {
        let clamped = max(0, min(offset, length))
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lineStarts[middle] <= clamped {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return (low + 1, clamped - lineStarts[low] + 1)
    }

    public func lineNumber(at offset: Int) -> Int {
        position(at: offset).line
    }

    /// Zero-based line number to the UTF-16 offset where that line starts.
    /// Lines past the end clamp to the last line start.
    public func start(ofLine line: Int) -> Int {
        guard !lineStarts.isEmpty else { return 0 }
        return lineStarts[max(0, min(line - 1, lineStarts.count - 1))]
    }

    public mutating func rebuild(_ text: String) {
        let ns = text as NSString
        var starts: [Int] = [0]
        starts.reserveCapacity(max(1, ns.length / 32))
        var searchStart = 0
        while searchStart < ns.length {
            let found = ns.range(
                of: "\n",
                options: [],
                range: NSRange(location: searchStart, length: ns.length - searchStart)
            )
            guard found.location != NSNotFound else { break }
            searchStart = found.location + 1
            starts.append(searchStart)
        }
        lineStarts = starts
        length = ns.length
    }
}
