//
//  MarkdownTableEditingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral editing behavior for GFM tables.
//

import Foundation

public enum MarkdownTableEditCommand: String, Sendable, Equatable, Hashable, CaseIterable {
    case insertTable
    case insertRowAbove
    case insertRowBelow
    case deleteRow
    case insertColumnAfter
    case deleteColumn
    case alignColumnNone
    case alignColumnLeft
    case alignColumnCenter
    case alignColumnRight

    public static let notificationUserInfoKey = "command"

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownTableEditCommand {
            self = command
            return
        }
        guard let rawValue = value as? String,
              let command = MarkdownTableEditCommand(rawValue: rawValue) else {
            return nil
        }
        self = command
    }
}

public struct MarkdownTableEditAvailability: Sendable, Equatable {
    public static let notificationUserInfoKey = "tableEditAvailability"
    public static let availableCommandsUserInfoKey = "availableCommands"
    public static let isInTableUserInfoKey = "isInTable"
    public static let currentColumnAlignmentUserInfoKey = "currentColumnAlignment"

    public let availableCommands: Set<MarkdownTableEditCommand>
    public let currentColumnAlignment: MarkdownTableAlignment?

    public var isInTable: Bool {
        !availableCommands.isEmpty
    }

    public var availableCommandRawValues: [String] {
        MarkdownTableEditCommand.allCases
            .filter { availableCommands.contains($0) }
            .map(\.rawValue)
    }

    public var currentColumnAlignmentRawValue: String? {
        currentColumnAlignment?.rawValue
    }

    public init(
        availableCommands: Set<MarkdownTableEditCommand>,
        currentColumnAlignment: MarkdownTableAlignment? = nil
    ) {
        self.availableCommands = availableCommands
        self.currentColumnAlignment = currentColumnAlignment
    }

    public func canApply(_ command: MarkdownTableEditCommand) -> Bool {
        availableCommands.contains(command)
    }

    public static let none = MarkdownTableEditAvailability(availableCommands: [])
}

public enum MarkdownTableEditingRules {
    public static func availability(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTableEditAvailability {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return .none
        }

        let columnCount = max(
            located.structure.columns.count,
            located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
        )
        var commands: Set<MarkdownTableEditCommand> = [
            .insertRowAbove,
            .insertRowBelow,
            .insertColumnAfter,
            .alignColumnNone,
            .alignColumnLeft,
            .alignColumnCenter,
            .alignColumnRight
        ]
        if located.cell.rowIndex > 0 {
            commands.insert(.deleteRow)
        }
        if columnCount > 1 {
            commands.insert(.deleteColumn)
        }
        let alignment = located.structure.columns
            .first { $0.index == located.cell.columnIndex }?
            .alignment ?? .none
        return MarkdownTableEditAvailability(
            availableCommands: commands,
            currentColumnAlignment: alignment
        )
    }

    public static func edit(
        for text: String,
        selectedRange: NSRange,
        command: MarkdownTableEditCommand
    ) -> MarkdownTextEdit? {
        switch command {
        case .insertTable:
            return insertTableEdit(for: text, selectedRange: selectedRange)
        case .insertRowAbove:
            return insertRowAboveEdit(for: text, selectedRange: selectedRange)
        case .insertRowBelow:
            return insertRowBelowEdit(for: text, selectedRange: selectedRange)
        case .deleteRow:
            return deleteRowEdit(for: text, selectedRange: selectedRange)
        case .insertColumnAfter:
            return insertColumnAfterEdit(for: text, selectedRange: selectedRange)
        case .deleteColumn:
            return deleteColumnEdit(for: text, selectedRange: selectedRange)
        case .alignColumnNone:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .none)
        case .alignColumnLeft:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .left)
        case .alignColumnCenter:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .center)
        case .alignColumnRight:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .right)
        }
    }

    public static func insertTableEdit(
        for text: String,
        selectedRange: NSRange,
        columnCount: Int = 3,
        bodyRowCount: Int = 1
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              selectedRange.location <= nsText.length,
              NSMaxRange(selectedRange) <= nsText.length else {
            return nil
        }

        let columnCount = max(2, columnCount)
        let bodyRowCount = max(1, bodyRowCount)
        let headers = (1...columnCount).map { "Column \($0)" }
        let headerLine = "| " + headers.joined(separator: " | ") + " |"
        let delimiterLine = "| " + Array(repeating: "---", count: columnCount).joined(separator: " | ") + " |"
        let bodyLine = "| " + Array(repeating: "", count: columnCount).joined(separator: " | ") + " |"
        let table = ([headerLine, delimiterLine] + Array(repeating: bodyLine, count: bodyRowCount)).joined(separator: "\n")

        let prefix = needsLeadingBlockSeparator(in: nsText, at: selectedRange.location) ? "\n" : ""
        let suffix = needsTrailingBlockSeparator(in: nsText, after: NSMaxRange(selectedRange)) ? "\n" : ""
        let replacement = prefix + table + suffix
        let selection = NSRange(
            location: selectedRange.location + (prefix as NSString).length + 2,
            length: ("Column 1" as NSString).length
        )

        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: selection
        )
    }

    public static func nextCellEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        cellNavigationEdit(for: text, selectedRange: selectedRange, direction: .forward)
    }

    public static func previousCellEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        cellNavigationEdit(for: text, selectedRange: selectedRange, direction: .backward)
    }

    public static func insertRowBelowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              let row = located.structure.rows.first(where: { $0.index == located.cell.rowIndex }) else {
            return nil
        }

        let insertionLocation = located.cell.rowIndex == 0
            ? NSMaxRange(located.structure.delimiterRange)
            : NSMaxRange(row.range)
        return appendRowEdit(
            after: located.structure,
            at: insertionLocation,
            selectedColumn: located.cell.columnIndex
        )
    }

    public static func insertRowAboveEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              let row = located.structure.rows.first(where: { $0.index == located.cell.rowIndex }) else {
            return nil
        }

        if located.cell.rowIndex == 0 {
            return appendRowEdit(
                after: located.structure,
                at: NSMaxRange(located.structure.delimiterRange),
                selectedColumn: located.cell.columnIndex
            )
        }

        return prependRowEdit(
            before: row,
            in: located.structure,
            selectedColumn: located.cell.columnIndex
        )
    }

    public static func deleteRowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              located.cell.rowIndex > 0,
              let row = located.structure.rows.first(where: { $0.index == located.cell.rowIndex }) else {
            return nil
        }

        let deletionRange = rowDeletionRange(for: row, in: nsText)
        return MarkdownTextEdit(
            range: deletionRange,
            replacement: "",
            selectedRange: selectedCellAfterDeleting(
                row: row,
                column: located.cell.columnIndex,
                structure: located.structure,
                deletionRange: deletionRange
            )
        )
    }

    public static func insertColumnAfterEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return nil
        }

        let rendered = renderTable(
            located.structure,
            in: nsText,
            operation: .insertColumn(after: located.cell.columnIndex)
        )
        let selectedColumn = min(located.cell.columnIndex + 1, rendered.columnCount - 1)
        let selectedRange = rendered.absoluteContentRange(
            row: located.cell.rowIndex,
            column: selectedColumn,
            tableLocation: located.structure.range.location
        ) ?? NSRange(location: located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    public static func deleteColumnEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return nil
        }

        let columnCount = max(located.structure.columns.count, located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0)
        guard columnCount > 1 else { return nil }

        let rendered = renderTable(
            located.structure,
            in: nsText,
            operation: .deleteColumn(located.cell.columnIndex)
        )
        let selectedColumn = min(located.cell.columnIndex, rendered.columnCount - 1)
        let selectedRange = rendered.absoluteContentRange(
            row: located.cell.rowIndex,
            column: selectedColumn,
            tableLocation: located.structure.range.location
        ) ?? NSRange(location: located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    public static func setColumnAlignmentEdit(
        for text: String,
        selectedRange: NSRange,
        alignment: MarkdownTableAlignment
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return nil
        }

        let rendered = renderTable(
            located.structure,
            in: nsText,
            operation: .setAlignment(column: located.cell.columnIndex, alignment: alignment)
        )
        let selectedRange = rendered.absoluteContentRange(
            row: located.cell.rowIndex,
            column: located.cell.columnIndex,
            tableLocation: located.structure.range.location
        ) ?? NSRange(location: located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    public static func deleteEmptyRowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              located.cell.rowIndex > 0,
              let row = located.structure.rows.first(where: { $0.index == located.cell.rowIndex }),
              row.cells.allSatisfy({ $0.contentRange.length == 0 }) else {
            return nil
        }

        let deletionRange = rowDeletionRange(for: row, in: nsText)
        return MarkdownTextEdit(
            range: deletionRange,
            replacement: "",
            selectedRange: selectedCellAfterDeleting(
                row: row,
                column: located.cell.columnIndex,
                structure: located.structure,
                deletionRange: deletionRange
            )
        )
    }

    private enum NavigationDirection {
        case forward
        case backward
    }

    private enum ColumnOperation {
        case insertColumn(after: Int)
        case deleteColumn(Int)
        case setAlignment(column: Int, alignment: MarkdownTableAlignment)
    }

    private struct LocatedCell {
        let cell: MarkdownTableCell
        let flattenedIndex: Int
        let flattenedCells: [MarkdownTableCell]
        let structure: MarkdownTableStructure
    }

    private struct CellKey: Hashable {
        let row: Int
        let column: Int
    }

    private struct RenderedTable {
        let text: String
        let columnCount: Int
        let contentRanges: [CellKey: NSRange]

        func absoluteContentRange(row: Int, column: Int, tableLocation: Int) -> NSRange? {
            guard let range = contentRanges[CellKey(row: row, column: column)] else { return nil }
            return NSRange(location: tableLocation + range.location, length: range.length)
        }
    }

    private static func cellNavigationEdit(
        for text: String,
        selectedRange: NSRange,
        direction: NavigationDirection
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return nil
        }

        let targetIndex: Int
        switch direction {
        case .forward:
            targetIndex = located.flattenedIndex + 1
        case .backward:
            targetIndex = located.flattenedIndex - 1
        }

        guard targetIndex >= 0,
              targetIndex < located.flattenedCells.count else {
            if direction == .forward,
               targetIndex == located.flattenedCells.count {
                return appendRowEdit(
                    after: located.structure,
                    at: nil,
                    selectedColumn: 0
                )
            }
            return nil
        }

        return MarkdownTextEdit(
            range: NSRange(location: selectedRange.location, length: 0),
            replacement: "",
            selectedRange: located.flattenedCells[targetIndex].contentRange
        )
    }

    private static func locatedCell(for text: String, selectedRange: NSRange) -> LocatedCell? {
        let document = MarkdownMarkupParser.parse(text)
        for node in document.descendants(includingSelf: true) {
            guard let structure = tableStructure(from: node) else {
                continue
            }
            let cells = structure.rows.flatMap(\.cells)
            guard let index = cells.firstIndex(where: { selection(selectedRange, isInside: $0) }) else {
                continue
            }
            return LocatedCell(cell: cells[index], flattenedIndex: index, flattenedCells: cells, structure: structure)
        }
        return nil
    }

    private static func tableStructure(from node: MarkdownMarkupNode) -> MarkdownTableStructure? {
        guard case .table(let columns) = node.kind,
              let delimiterRange = node.markerRanges.first else {
            return nil
        }

        let rows = node.descendants()
            .compactMap(tableRow(from:))
            .sorted { lhs, rhs in lhs.index < rhs.index }
        guard let header = rows.first(where: { $0.index == 0 }) else {
            return nil
        }

        return MarkdownTableStructure(
            range: node.range,
            headerRange: header.range,
            delimiterRange: delimiterRange,
            bodyRanges: rows.filter { $0.index > 0 }.map(\.range),
            rows: rows,
            columns: columns
        )
    }

    private static func tableRow(from node: MarkdownMarkupNode) -> MarkdownTableRow? {
        guard case .tableRow(let index) = node.kind else { return nil }
        let cells = node.children
            .compactMap(tableCell(from:))
            .sorted { lhs, rhs in lhs.columnIndex < rhs.columnIndex }
        return MarkdownTableRow(index: index, range: node.range, cells: cells)
    }

    private static func tableCell(from node: MarkdownMarkupNode) -> MarkdownTableCell? {
        guard case .tableCell(let row, let column, _) = node.kind,
              let contentRange = node.contentRange else {
            return nil
        }
        return MarkdownTableCell(
            rowIndex: row,
            columnIndex: column,
            range: node.range,
            contentRange: contentRange
        )
    }

    private static func renderTable(
        _ structure: MarkdownTableStructure,
        in text: NSString,
        operation: ColumnOperation
    ) -> RenderedTable {
        let originalColumnCount = max(
            structure.columns.count,
            structure.rows.map { row in
                row.cells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
            }.max() ?? 0
        )
        var alignments = (0..<originalColumnCount).map { column -> MarkdownTableAlignment in
            structure.columns.first { $0.index == column }?.alignment ?? .none
        }
        var rowContents = structure.rows.map { row -> (index: Int, cells: [String]) in
            let cells = (0..<originalColumnCount).map { column -> String in
                guard let cell = row.cells.first(where: { $0.columnIndex == column }),
                      cell.contentRange.location >= 0,
                      NSMaxRange(cell.contentRange) <= text.length else {
                    return ""
                }
                return text.substring(with: cell.contentRange)
            }
            return (row.index, cells)
        }

        switch operation {
        case .insertColumn(let column):
            let insertionIndex = max(0, min(column + 1, alignments.count))
            alignments.insert(.none, at: insertionIndex)
            rowContents = rowContents.map { row in
                var cells = row.cells
                cells.insert("", at: min(insertionIndex, cells.count))
                return (row.index, cells)
            }
        case .deleteColumn(let column):
            let deletionIndex = max(0, min(column, max(0, alignments.count - 1)))
            if !alignments.isEmpty {
                alignments.remove(at: deletionIndex)
            }
            rowContents = rowContents.map { row in
                var cells = row.cells
                if deletionIndex < cells.count {
                    cells.remove(at: deletionIndex)
                }
                return (row.index, cells)
            }
        case .setAlignment(let column, let alignment):
            let alignmentIndex = max(0, min(column, max(0, alignments.count - 1)))
            if !alignments.isEmpty {
                alignments[alignmentIndex] = alignment
            }
        }

        var rendered = ""
        var ranges: [CellKey: NSRange] = [:]
        for (offset, row) in rowContents.enumerated() {
            if offset > 0 {
                rendered.append("\n")
            }
            appendTableRow(row.cells, rowIndex: row.index, to: &rendered, ranges: &ranges)
            if offset == 0 {
                rendered.append("\n")
                rendered.append(delimiterRow(for: alignments))
            }
        }

        return RenderedTable(text: rendered, columnCount: alignments.count, contentRanges: ranges)
    }

    private static func appendTableRow(
        _ cells: [String],
        rowIndex: Int,
        to rendered: inout String,
        ranges: inout [CellKey: NSRange]
    ) {
        rendered.append("| ")
        for (column, content) in cells.enumerated() {
            let start = (rendered as NSString).length
            rendered.append(content)
            let contentLocation = content.isEmpty ? start + 1 : start
            ranges[CellKey(row: rowIndex, column: column)] = NSRange(
                location: contentLocation,
                length: (content as NSString).length
            )
            rendered.append(column == cells.count - 1 ? " |" : " | ")
        }
    }

    private static func delimiterRow(for alignments: [MarkdownTableAlignment]) -> String {
        "| \(alignments.map(delimiterCell(for:)).joined(separator: " | ")) |"
    }

    private static func delimiterCell(for alignment: MarkdownTableAlignment) -> String {
        switch alignment {
        case .none:
            return "---"
        case .left:
            return ":---"
        case .center:
            return ":---:"
        case .right:
            return "---:"
        }
    }

    private static func appendRowEdit(
        after structure: MarkdownTableStructure,
        at insertionLocation: Int?,
        selectedColumn: Int
    ) -> MarkdownTextEdit? {
        let columnCount = max(structure.columns.count, structure.rows.first?.cells.count ?? 0)
        guard columnCount > 0 else { return nil }

        let insertionLocation = insertionLocation
            ?? structure.rows.last.map { NSMaxRange($0.range) }
            ?? NSMaxRange(structure.delimiterRange)
        let row = emptyBodyRow(columnCount: columnCount)
        let replacement = "\n\(row)"
        let selectedColumn = max(0, min(selectedColumn, columnCount - 1))

        return MarkdownTextEdit(
            range: NSRange(location: insertionLocation, length: 0),
            replacement: replacement,
            selectedRange: NSRange(
                location: insertionLocation + emptyBodyCellContentOffset(column: selectedColumn),
                length: 0
            )
        )
    }

    private static func prependRowEdit(
        before row: MarkdownTableRow,
        in structure: MarkdownTableStructure,
        selectedColumn: Int
    ) -> MarkdownTextEdit? {
        let columnCount = max(structure.columns.count, structure.rows.first?.cells.count ?? 0)
        guard columnCount > 0 else { return nil }

        let replacement = "\(emptyBodyRow(columnCount: columnCount))\n"
        let selectedColumn = max(0, min(selectedColumn, columnCount - 1))

        return MarkdownTextEdit(
            range: NSRange(location: row.range.location, length: 0),
            replacement: replacement,
            selectedRange: NSRange(
                location: row.range.location + emptyBodyCellContentOffsetWithoutLeadingNewline(column: selectedColumn),
                length: 0
            )
        )
    }

    private static func emptyBodyRow(columnCount: Int) -> String {
        "| \(Array(repeating: "", count: columnCount).joined(separator: " | ")) |"
    }

    private static func emptyBodyCellContentOffset(column: Int) -> Int {
        ("\n" as NSString).length + ((column + 1) * 3)
    }

    private static func emptyBodyCellContentOffsetWithoutLeadingNewline(column: Int) -> Int {
        (column + 1) * 3
    }

    private static func rowDeletionRange(for row: MarkdownTableRow, in text: NSString) -> NSRange {
        if row.range.location > 0,
           text.substring(with: NSRange(location: row.range.location - 1, length: 1)) == "\n" {
            return NSRange(location: row.range.location - 1, length: row.range.length + 1)
        }

        let rowEnd = NSMaxRange(row.range)
        if rowEnd < text.length,
           text.substring(with: NSRange(location: rowEnd, length: 1)) == "\n" {
            return NSRange(location: row.range.location, length: row.range.length + 1)
        }

        return row.range
    }

    private static func selectedCellAfterDeleting(
        row: MarkdownTableRow,
        column: Int,
        structure: MarkdownTableStructure,
        deletionRange: NSRange
    ) -> NSRange {
        let candidate = structure.rows.first { $0.index > row.index }
            ?? structure.rows.last { $0.index < row.index }

        guard let candidate,
              !candidate.cells.isEmpty else {
            return NSRange(location: deletionRange.location, length: 0)
        }

        let selectedColumn = max(0, min(column, candidate.cells.count - 1))
        return adjustedRange(candidate.cells[selectedColumn].contentRange, afterDeleting: deletionRange)
    }

    private static func adjustedRange(_ range: NSRange, afterDeleting deletionRange: NSRange) -> NSRange {
        guard range.location >= NSMaxRange(deletionRange) else { return range }
        return NSRange(location: range.location - deletionRange.length, length: range.length)
    }

    private static func selection(_ selection: NSRange, isInside cell: MarkdownTableCell) -> Bool {
        if selection.length == 0 {
            return contains(selection.location, inInclusiveRange: cell.contentRange)
                || contains(selection.location, inInclusiveRange: cell.range)
        }

        return NSIntersectionRange(selection, cell.contentRange).length > 0
            || NSIntersectionRange(selection, cell.range).length > 0
    }

    private static func contains(_ location: Int, inInclusiveRange range: NSRange) -> Bool {
        location >= range.location && location <= NSMaxRange(range)
    }

    private static func needsLeadingBlockSeparator(in text: NSString, at location: Int) -> Bool {
        guard location > 0, location <= text.length else { return false }
        return !isLineEnding(text.character(at: location - 1))
    }

    private static func needsTrailingBlockSeparator(in text: NSString, after location: Int) -> Bool {
        guard location >= 0, location < text.length else { return false }
        return !isLineEnding(text.character(at: location))
    }

    private static func isLineEnding(_ character: unichar) -> Bool {
        character == 10 || character == 13
    }
}
