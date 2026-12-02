import AppKit
import InkdownCore
import SwiftUI

/// Edits a standalone table as cells instead of exposing its pipe-delimited
/// markdown. The markdown is still the document's source of truth, so previews,
/// exports, and saving remain unchanged.
struct InlineTableEditor: View {
    @Binding var markdown: String
    let fontSize: CGFloat
    var onHeightChange: ((CGFloat) -> Void)? = nil

    @State private var table: MarkdownTable
    @State private var serializedMarkdown: String
    @State private var measuredHeight: CGFloat = 0
    @State private var activeCell = CellID(row: -1, column: 0)
    @FocusState private var focusedCell: CellID?

    private struct CellID: Hashable {
        let row: Int
        let column: Int
    }

    private var rowHeight: CGFloat { 31 }

    private var activeRow: Int? {
        table.rows.indices.contains(activeCell.row) ? activeCell.row : nil
    }

    private var activeColumn: Int {
        min(max(0, activeCell.column), table.columnCount - 1)
    }

    init(
        markdown: Binding<String>,
        fontSize: CGFloat,
        initialRow: Int? = nil,
        initialColumn: Int? = nil,
        onHeightChange: ((CGFloat) -> Void)? = nil
    ) {
        let parsed = MarkdownTable.parse(markdown.wrappedValue) ?? .starter
        _markdown = markdown
        self.fontSize = fontSize
        self.onHeightChange = onHeightChange
        _table = State(initialValue: parsed)
        _serializedMarkdown = State(initialValue: parsed.markdown)
        let row = min(max(-1, initialRow ?? -1), parsed.rows.count - 1)
        let column = min(max(0, initialColumn ?? 0), parsed.columnCount - 1)
        _activeCell = State(initialValue: CellID(row: row, column: column))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            toolbar
            grid
        }
        .padding(.vertical, 2)
        .onAppear {
            focus(activeCell, delay: true)
        }
        // Self-originated edits are recognized by comparing against the last
        // serialization instead of parsing the markdown again, so typing in a
        // cell never round-trips through the parser.
        .onChange(of: markdown) { _, newValue in
            guard newValue != serializedMarkdown,
                  let parsed = MarkdownTable.parse(newValue),
                  parsed != table else { return }
            table = parsed
            serializedMarkdown = parsed.markdown
            normalizeActiveCell()
        }
        .onChange(of: table) { _, newValue in
            let serialized = newValue.markdown
            guard serialized != serializedMarkdown else { return }
            serializedMarkdown = serialized
            if markdown != serialized {
                markdown = serialized
            }
        }
        .onChange(of: focusedCell) { _, newValue in
            if let newValue { activeCell = newValue }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: InlineTableHeightKey.self, value: proxy.size.height)
            }
        )
        .onPreferenceChange(InlineTableHeightKey.self) { height in
            guard abs(height - measuredHeight) > 0.5 else { return }
            measuredHeight = height
            onHeightChange?(height)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 7) {
            Text("Table")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
                .tracking(0.5)

            Text("\(table.rows.count + 1) × \(table.columnCount)")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundStyle(Theme.secondaryInk.opacity(0.7))

            Spacer(minLength: 0)

            Button {
                appendRow()
            } label: {
                Label("Add row", systemImage: "arrow.down.to.line.compact")
                    .labelStyle(.iconOnly)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add a row at the end")
            .accessibilityLabel("Add row")

            Button {
                appendColumn()
            } label: {
                Label("Add column", systemImage: "arrow.right.to.line.compact")
                    .labelStyle(.iconOnly)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add a column at the end")
            .accessibilityLabel("Add column")

            Menu {
                tableActions
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryInk)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Table options")
            .accessibilityLabel("Table options")
        }
        .padding(.horizontal, 2)
    }

    private var grid: some View {
        GeometryReader { proxy in
            let cellWidth = proxy.size.width / CGFloat(table.columnCount)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(table.header.indices), id: \.self) { column in
                        cellField(row: nil, column: column, width: cellWidth)
                    }
                }
                .frame(height: rowHeight)
                .background(Theme.tableHeader)

                ForEach(Array(table.rows.indices), id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(Array(table.rows[row].indices), id: \.self) { column in
                            cellField(row: row, column: column, width: cellWidth)
                        }
                    }
                    .frame(height: rowHeight)
                    .background(row % 2 == 1 ? Color.black.opacity(0.015) : Color.clear)
                }
            }
        }
        .frame(height: rowHeight * CGFloat(table.rows.count + 1))
        .background(Color.white.opacity(0.32))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .contextMenu {
            tableActions
        }
    }

    @ViewBuilder
    private var tableActions: some View {
        Button("Add Row at End") { appendRow() }
        Button("Add Column at End") { appendColumn() }
        Divider()
        Button("Insert Row Above") { insertRow(above: true) }
            .disabled(activeRow == nil)
        Button("Insert Row Below") { insertRow(above: false) }
        Button("Insert Column Right") { insertColumn() }
        Menu("Column Alignment") {
            Button("Left") { setAlignment(.left) }
            Button("Centre") { setAlignment(.center) }
            Button("Right") { setAlignment(.right) }
            Button("Default") { setAlignment(.none) }
        }
        Divider()
        Button("Delete Row", role: .destructive) { deleteRow() }
            .disabled(activeRow == nil)
        Button("Delete Column", role: .destructive) { deleteColumn() }
            .disabled(table.columnCount <= 1)
        Divider()
        Button("Copy Table") { copyTable() }
        Button("Copy as TSV") { copyTable(asTSV: true) }
        Button("Paste Table or Cells") { pasteTable() }
    }

    private func cellField(row: Int?, column: Int, width: CGFloat) -> some View {
        let isHeader = row == nil
        let cellID = CellID(row: row ?? -1, column: column)
        let cellName = isHeader ? "Header" : "Row \((row ?? 0) + 1)"
        return HStack(spacing: 0) {
            TextField(isHeader ? "Header" : "", text: cellBinding(row: row, column: column))
                .textFieldStyle(.plain)
                .font(.system(
                    size: isHeader ? max(10, fontSize * 0.78) : max(10.5, fontSize * 0.84),
                    weight: isHeader ? .semibold : .regular
                ))
                .foregroundStyle(Theme.ink)
                .focused($focusedCell, equals: cellID)
                .onSubmit { focusBelow(after: cellID) }
                .onKeyPress(phases: .down) { press in
                    guard press.key == .tab else { return .ignored }
                    focusSibling(of: cellID, forward: !press.modifiers.contains(.shift))
                    return .handled
                }
                .accessibilityLabel("\(cellName), column \(column + 1)")
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)

            if column < (isHeader ? table.columnCount - 1 : table.rows[row ?? 0].count - 1) {
                Rectangle()
                    .fill(Theme.hairline.opacity(0.72))
                    .frame(width: 0.7, height: rowHeight)
            }
        }
        .frame(width: width, height: rowHeight)
        .background(focusedCell == cellID ? Theme.accent.opacity(0.06) : Color.clear)
        .overlay {
            if focusedCell == cellID {
                Rectangle()
                    .strokeBorder(Theme.accent.opacity(0.5), lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                activeCell = cellID
                focusedCell = cellID
            }
        )
    }

    private func cellBinding(row: Int?, column: Int) -> Binding<String> {
        Binding(
            get: {
                if let row, table.rows.indices.contains(row), table.rows[row].indices.contains(column) {
                    return table.rows[row][column]
                }
                guard table.header.indices.contains(column) else { return "" }
                return table.header[column]
            },
            set: { newValue in
                if let row, table.rows.indices.contains(row), table.rows[row].indices.contains(column) {
                    table.rows[row][column] = newValue
                } else if table.header.indices.contains(column) {
                    table.header[column] = newValue
                }
            }
        )
    }

    // MARK: Structural edits

    private func appendRow() {
        table.addRow()
        focus(CellID(row: table.rows.count - 1, column: activeColumn), delay: true)
    }

    private func appendColumn() {
        table.addColumn(after: table.columnCount - 1)
        focus(CellID(row: -1, column: table.columnCount - 1), delay: true)
    }

    private func insertRow(above: Bool) {
        let index: Int
        if let row = activeRow {
            index = above ? row : row + 1
        } else {
            index = 0
        }
        table.insertRow(at: index)
        focus(CellID(row: index, column: activeColumn), delay: true)
    }

    private func insertColumn() {
        let index = activeColumn + 1
        table.addColumn(after: activeColumn)
        focus(CellID(row: activeCell.row, column: min(index, table.columnCount - 1)), delay: true)
    }

    private func deleteRow() {
        guard let row = activeRow else { return }
        table.removeRow(at: row)
        normalizeActiveCell()
        focus(activeCell, delay: true)
    }

    private func setAlignment(_ alignment: MarkdownTableAlignment) {
        guard table.alignments.indices.contains(activeColumn) else { return }
        table.alignments[activeColumn] = alignment
    }

    private func deleteColumn() {
        guard table.columnCount > 1 else { return }
        table.removeColumn(at: activeColumn)
        normalizeActiveCell()
        focus(CellID(row: activeCell.row, column: activeColumn), delay: true)
    }

    private func copyTable(asTSV: Bool = false) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(asTSV ? table.tsv : table.markdown, forType: .string)
    }

    private func pasteTable() {
        guard let value = NSPasteboard.general.string(forType: .string),
              !value.isEmpty else { return }

        if let pasted = MarkdownTable.parse(value) {
            table = pasted
            normalizeActiveCell()
            focus(CellID(row: -1, column: 0), delay: true)
            return
        }

        // Spreadsheet copies fill from the active cell and grow the table as
        // needed; ordinary text still belongs to the focused text field.
        guard let grid = MarkdownTable.parseTSV(value) else { return }
        table.paste(grid, atRow: activeCell.row, column: activeColumn)
        normalizeActiveCell()
        focus(activeCell, delay: true)
    }

    private func normalizeActiveCell() {
        let row: Int
        if table.rows.isEmpty {
            row = -1
        } else {
            row = min(max(-1, activeCell.row), table.rows.count - 1)
        }
        activeCell = CellID(row: row, column: min(max(0, activeCell.column), table.columnCount - 1))
    }

    // MARK: Focus navigation

    private func focus(_ cell: CellID, delay: Bool = false) {
        activeCell = cell
        if delay {
            DispatchQueue.main.async {
                focusedCell = cell
            }
        } else {
            focusedCell = cell
        }
    }

    private func focusBelow(after cell: CellID) {
        if cell.row < 0 {
            focus(CellID(row: table.rows.isEmpty ? -1 : 0, column: cell.column), delay: true)
            return
        }
        if cell.row + 1 < table.rows.count {
            focus(CellID(row: cell.row + 1, column: cell.column), delay: true)
            return
        }
        table.addRow()
        focus(CellID(row: table.rows.count - 1, column: cell.column), delay: true)
    }

    private func focusSibling(of cell: CellID, forward: Bool) {
        let columns = table.columnCount
        let total = (table.rows.count + 1) * columns
        guard total > 0 else { return }

        let current = (cell.row + 1) * columns + min(max(0, cell.column), columns - 1)
        let next = (current + (forward ? 1 : -1) + total) % total
        let row = next / columns - 1
        let column = next % columns
        focus(CellID(row: row, column: column), delay: true)
    }
}

private struct InlineTableHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
