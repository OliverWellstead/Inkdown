import Foundation

// MARK: - CSV import

public enum ChartCSV {
    /// Decodes a CSV file written by common spreadsheet exports. UTF-8 (with
    /// or without a byte-order mark) is preferred, then UTF-16 and Latin-1.
    public static func decodeText(_ data: Data) -> String? {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            bytes.removeFirst(3)
        }
        if let text = String(data: bytes, encoding: .utf8) { return text }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]),
           let text = String(data: bytes, encoding: .utf16) {
            return text
        }
        return String(data: bytes, encoding: .isoLatin1)
    }

    /// Parses a rectangular CSV table. The first row provides column names and
    /// the first column provides category labels; every remaining column becomes
    /// a numeric series.
    public static func parse(_ source: String) -> MarkdownTable? {
        let rows = parseRows(source)
        guard rows.count >= 2, let header = rows.first, header.count >= 2 else { return nil }
        let body = rows.dropFirst().map { row -> [String] in
            if row.count >= header.count { return Array(row.prefix(header.count)) }
            return row + Array(repeating: "", count: header.count - row.count)
        }
        return MarkdownTable(header: header, rows: body)
    }

    public static func parseChart(_ source: String, title: String = "Imported data") -> ChartData? {
        guard let table = parse(source), table.rows.count >= 1 else { return nil }
        return ChartTableBinding.chart(from: table, title: title)
    }

    private static func parseRows(_ source: String) -> [[String]] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var index = normalized.startIndex

        func finishField() {
            row.append(field.trimmingCharacters(in: .whitespaces))
            field = ""
        }

        func finishRow() {
            finishField()
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }

        while index < normalized.endIndex {
            let character = normalized[index]
            if quoted {
                if character == "\"" {
                    let next = normalized.index(after: index)
                    if next < normalized.endIndex, normalized[next] == "\"" {
                        field.append("\"")
                        index = normalized.index(after: next)
                        continue
                    }
                    quoted = false
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                quoted = true
            } else if character == "," {
                finishField()
            } else if character == "\n" {
                finishRow()
            } else {
                field.append(character)
            }
            index = normalized.index(after: index)
        }
        if !field.isEmpty || !row.isEmpty { finishRow() }
        return rows
    }
}

// MARK: - Table-backed charts

public enum ChartTableBinding {
    public static func chart(
        from table: MarkdownTable,
        title: String = "Table chart",
        sourceTableID: UUID? = nil
    ) -> ChartData {
        let labels = table.rows.map { $0.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let series = (1..<table.columnCount).map { column in
            let name = table.header[safe: column] ?? "Series \(column)"
            let values = table.rows.map { row in
                numericValue(row[safe: column] ?? "")
            }
            return ChartSeries(
                name: name.isEmpty ? "Series \(column)" : name,
                values: values,
                colorHex: ChartData.palette[(column - 1) % ChartData.palette.count]
            )
        }
        return ChartData(
            title: title,
            kind: .line,
            labels: labels,
            series: series,
            sourceTableID: sourceTableID,
            liveSource: sourceTableID != nil
        )
    }

    /// Refreshes labels and values while preserving chart type, titles, colors,
    /// and annotations where possible.
    public static func updating(_ chart: ChartData, from table: MarkdownTable) -> ChartData {
        var updated = chart
        updated.labels = table.rows.map { $0.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        var series: [ChartSeries] = []
        for column in 1..<table.columnCount {
            let existing = chart.series[safe: column - 1]
            let name = table.header[safe: column]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            series.append(ChartSeries(
                id: existing?.id ?? UUID(),
                name: name.isEmpty ? "Series \(column)" : name,
                values: table.rows.map { numericValue($0[safe: column] ?? "") },
                colorHex: existing?.colorHex ?? ChartData.palette[(column - 1) % ChartData.palette.count],
                expressions: existing?.expressions
            ))
        }
        updated.series = series
        updated.normalize()
        return updated
    }

    public static func numericValue(_ text: String) -> Double {
        let clean = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "£", with: "")
        if let value = Double(clean) { return value }
        if clean.hasSuffix("%"), let value = Double(clean.dropLast()) { return value / 100 }
        return 0
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
