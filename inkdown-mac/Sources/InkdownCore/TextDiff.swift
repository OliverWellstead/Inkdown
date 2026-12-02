import Foundation

public enum DiffLineKind: Sendable {
    case equal
    case added
    case removed
}

public struct DiffLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: DiffLineKind
    public let text: String

    public init(id: Int, kind: DiffLineKind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

/// Line-based LCS diff used by Version History. The cap keeps a pathological
/// multi-megabyte note from allocating a quadratic table; beyond it the first
/// 1,500 lines are compared and the rest is shown unchanged.
public enum TextDiff {
    public static let maximumLines = 1_500

    public static func lines(old: String, new: String) -> [DiffLine] {
        var oldLines = old.components(separatedBy: "\n")
        var newLines = new.components(separatedBy: "\n")
        let oldTruncated = oldLines.count > maximumLines
        let newTruncated = newLines.count > maximumLines
        if oldTruncated { oldLines = Array(oldLines.prefix(maximumLines)) }
        if newTruncated { newLines = Array(newLines.prefix(maximumLines)) }

        let rows = oldLines.count
        let columns = newLines.count
        var table = Array(
            repeating: Array(repeating: Int32(0), count: columns + 1),
            count: rows + 1
        )
        if rows > 0, columns > 0 {
            for i in stride(from: rows - 1, through: 0, by: -1) {
                for j in stride(from: columns - 1, through: 0, by: -1) {
                    if oldLines[i] == newLines[j] {
                        table[i][j] = table[i + 1][j + 1] + 1
                    } else {
                        table[i][j] = max(table[i + 1][j], table[i][j + 1])
                    }
                }
            }
        }

        var output: [DiffLine] = []
        var i = 0
        var j = 0
        var id = 0
        while i < rows, j < columns {
            if oldLines[i] == newLines[j] {
                output.append(DiffLine(id: id, kind: .equal, text: oldLines[i]))
                id += 1
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                output.append(DiffLine(id: id, kind: .removed, text: oldLines[i]))
                id += 1
                i += 1
            } else {
                output.append(DiffLine(id: id, kind: .added, text: newLines[j]))
                id += 1
                j += 1
            }
        }
        while i < rows {
            output.append(DiffLine(id: id, kind: .removed, text: oldLines[i]))
            id += 1
            i += 1
        }
        while j < columns {
            output.append(DiffLine(id: id, kind: .added, text: newLines[j]))
            id += 1
            j += 1
        }
        if oldTruncated || newTruncated {
            output.append(DiffLine(
                id: id,
                kind: .equal,
                text: "… comparison limited to the first \(maximumLines) lines"
            ))
        }
        return output
    }

    public static func summary(_ lines: [DiffLine]) -> (added: Int, removed: Int) {
        (
            added: lines.filter { $0.kind == .added }.count,
            removed: lines.filter { $0.kind == .removed }.count
        )
    }
}
