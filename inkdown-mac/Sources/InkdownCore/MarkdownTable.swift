import Foundation

/// A GFM table that can be edited cell by cell without touching pipe syntax.
public struct MarkdownTable: Equatable, Sendable {
    public var header: [String]
    public var rows: [[String]]
    public var alignments: [MarkdownTableAlignment]

    public init(
        header: [String],
        rows: [[String]] = [],
        alignments: [MarkdownTableAlignment] = []
    ) {
        let columns = max(1, header.count)
        self.header = header.isEmpty
            ? Array(repeating: "", count: columns)
            : header
        self.rows = rows.map { row in
            if row.count == columns { return row }
            if row.count > columns { return Array(row.prefix(columns)) }
            return row + Array(repeating: "", count: columns - row.count)
        }
        if alignments.count == columns {
            self.alignments = alignments
        } else {
            self.alignments = Array(repeating: .none, count: columns)
        }
    }

    public static var starter: MarkdownTable {
        MarkdownTable(
            header: ["Column", "Column"],
            rows: [["", ""], ["", ""]]
        )
    }

    public var columnCount: Int {
        max(1, header.count)
    }

    /// Parses markdown only when it consists of one standalone GFM table.
    /// Paragraphs that mix prose and a table deliberately fall back to the
    /// regular markdown editor.
    public static func parse(_ markdown: String) -> MarkdownTable? {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }

        let header = parseRow(lines[0])
        guard !header.isEmpty else { return nil }
        let separators = parseRow(lines[1])
        guard !separators.isEmpty,
              separators.allSatisfy(isSeparatorCell) else { return nil }
        // Some editors emit a delimiter row with a different cell count than
        // the header. The block renderer already tolerates that; normalize it
        // here too so the same table can be opened in the cell editor.
        let alignments = (0..<header.count).map { index -> MarkdownTableAlignment in
            guard separators.indices.contains(index) else { return .none }
            let trimmed = separators[index].trimmingCharacters(in: .whitespaces)
            let left = trimmed.hasPrefix(":")
            let right = trimmed.hasSuffix(":")
            if left && right { return .center }
            if right { return .right }
            if left { return .left }
            return .none
        }

        // Every remaining non-empty line must be a table row. If prose follows
        // the table, keep the whole paragraph in the normal editor.
        guard lines.dropFirst(2).allSatisfy({ $0.contains("|") }) else { return nil }

        let body = lines.dropFirst(2).map { line -> [String] in
            var cells = parseRow(line)
            if cells.count > header.count {
                cells = Array(cells.prefix(header.count))
            } else if cells.count < header.count {
                cells.append(contentsOf: Array(repeating: "", count: header.count - cells.count))
            }
            return cells
        }
        return MarkdownTable(header: header, rows: body, alignments: alignments)
    }

    public var markdown: String {
        let columns = columnCount
        let headerLine = "| " + header.map(escape).joined(separator: " | ") + " |"
        let separatorLine = "| " + (0..<columns).map { index in
            switch alignment(at: index) {
            case .center: ":---:"
            case .right: "---:"
            case .left: ":---"
            case .none: "---"
            }
        }.joined(separator: " | ") + " |"
        let body = rows.map { row in
            var cells = row
            if cells.count < columns {
                cells.append(contentsOf: Array(repeating: "", count: columns - cells.count))
            } else if cells.count > columns {
                cells = Array(cells.prefix(columns))
            }
            return "| " + cells.map(escape).joined(separator: " | ") + " |"
        }
        return ([headerLine, separatorLine] + body).joined(separator: "\n")
    }

    /// Tab-separated text, ready for spreadsheets and other table editors.
    public var tsv: String {
        ([header] + rows)
            .map { row in
                row.map { cell in
                    cell
                        .replacingOccurrences(of: "\t", with: " ")
                        .replacingOccurrences(of: "\n", with: " ")
                }
                .joined(separator: "\t")
            }
            .joined(separator: "\n")
    }

    public mutating func addRow(after index: Int? = nil) {
        let row = Array(repeating: "", count: columnCount)
        if let index, rows.indices.contains(index) {
            rows.insert(row, at: index + 1)
        } else {
            rows.append(row)
        }
    }

    public mutating func insertRow(at index: Int) {
        let row = Array(repeating: "", count: columnCount)
        rows.insert(row, at: min(max(0, index), rows.count))
    }

    public mutating func addColumn(after index: Int? = nil) {
        let insertion = min(columnCount, max(0, (index ?? columnCount - 1) + 1))
        header.insert(index == nil ? "" : "Column", at: insertion)
        alignments.insert(.none, at: min(insertion, alignments.count))
        for rowIndex in rows.indices {
            rows[rowIndex].insert("", at: min(insertion, rows[rowIndex].count))
        }
    }

    public func alignment(at index: Int) -> MarkdownTableAlignment {
        alignments.indices.contains(index) ? alignments[index] : .none
    }

    public mutating func removeRow(at index: Int) {
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    /// Pastes a block of cells starting at `row` (`-1` is the header) and
    /// `column`, growing the table in either direction as needed. Returns
    /// false when there is nothing to paste.
    @discardableResult
    public mutating func paste(_ grid: [[String]], atRow row: Int, column: Int) -> Bool {
        let width = grid.map(\.count).max() ?? 0
        guard !grid.isEmpty, width > 0 else { return false }

        let startColumn = max(0, column)
        let startRow = max(-1, min(row, rows.count - 1))
        let requiredColumns = startColumn + width
        while columnCount < requiredColumns {
            addColumn()
        }

        let requiredRows = max(0, startRow + 1) + grid.count
        while rows.count + 1 < requiredRows {
            addRow()
        }

        for (rowOffset, cells) in grid.enumerated() {
            let target = startRow + 1 + rowOffset
            for (columnOffset, cell) in cells.enumerated() {
                let targetColumn = startColumn + columnOffset
                if target == 0 {
                    guard header.indices.contains(targetColumn) else { continue }
                    header[targetColumn] = cell
                } else {
                    let rowIndex = target - 1
                    guard rows.indices.contains(rowIndex),
                          rows[rowIndex].indices.contains(targetColumn) else { continue }
                    rows[rowIndex][targetColumn] = cell
                }
            }
        }
        return true
    }

    /// Parses clipboard text copied from a spreadsheet. Requires at least one
    /// tab so ordinary prose or a list is never mistaken for cells.
    public static func parseTSV(_ text: String) -> [[String]]? {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.contains("\t") else { return nil }

        var lines = normalized.components(separatedBy: "\n")
        while let last = lines.last,
              last.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeLast()
        }
        guard !lines.isEmpty else { return nil }

        var grid = lines.map { line in
            line.components(separatedBy: "\t").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
        }

        // Spreadsheets often include empty trailing columns in a copied range.
        func isEmpty(at column: Int, in row: [String]) -> Bool {
            column >= row.count || row[column].isEmpty
        }
        var width = grid.map(\.count).max() ?? 0
        while width > 1, grid.allSatisfy({ isEmpty(at: width - 1, in: $0) }) {
            for index in grid.indices where grid[index].count >= width {
                grid[index].removeLast()
            }
            width -= 1
        }

        guard width > 0 else { return nil }
        return grid.map { row in
            row + Array(repeating: "", count: width - row.count)
        }
    }

    /// True when both strings are standalone tables with the same row count.
    /// Cell typing changes neither, so callers can skip re-measuring a page
    /// while a cell is being edited. This is deliberately cheaper than parsing
    /// and comparing two complete tables.
    public static func hasSameTableShape(_ lhs: String, _ rhs: String) -> Bool {
        guard let left = standaloneTableLines(lhs),
              let right = standaloneTableLines(rhs) else { return false }
        return left.count == right.count
    }

    private static func standaloneTableLines(_ markdown: String) -> [Substring]? {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return nil }
        let first = lines[0].trimmingCharacters(in: .whitespaces)
        guard first.hasPrefix("|") else { return nil }
        let separator = lines[1].trimmingCharacters(in: .whitespaces)
        guard separator.contains("-"),
              separator.allSatisfy({ "|-: \t".contains($0) }) else { return nil }
        return lines
    }

    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, header.indices.contains(index) else { return }
        header.remove(at: index)
        if alignments.indices.contains(index) {
            alignments.remove(at: index)
        }
        for rowIndex in rows.indices where rows[rowIndex].indices.contains(index) {
            rows[rowIndex].remove(at: index)
        }
    }

    // MARK: - Markdown plumbing

    private static func parseRow(_ raw: String) -> [String] {
        var line = Substring(raw.trimmingCharacters(in: .whitespaces))
        if line.hasPrefix("|") { line = line.dropFirst() }
        if line.hasSuffix("|") { line = line.dropLast() }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in line {
            if escaped {
                if character == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func isSeparatorCell(_ cell: String) -> Bool {
        let trimmed = cell.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return false }
        return trimmed.allSatisfy { character in
            character == "-" || character == ":" || character == " "
        }
    }

    private func escape(_ cell: String) -> String {
        cell
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "|", with: "\\|")
            .trimmingCharacters(in: .whitespaces)
    }
}
