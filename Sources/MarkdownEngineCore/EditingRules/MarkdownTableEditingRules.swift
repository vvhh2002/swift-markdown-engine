//
//  MarkdownTableEditingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral editing behavior for GFM tables.
//

import Foundation

public enum MarkdownTableEditingRules {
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

    private struct LocatedCell {
        let cell: MarkdownTableCell
        let flattenedIndex: Int
        let flattenedCells: [MarkdownTableCell]
        let structure: MarkdownTableStructure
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
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        for token in tokens where token.kind == .table {
            guard let structure = MarkdownTokenizer.tableStructure(from: token, in: text) else {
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

    private static func emptyBodyRow(columnCount: Int) -> String {
        "| \(Array(repeating: "", count: columnCount).joined(separator: " | ")) |"
    }

    private static func emptyBodyCellContentOffset(column: Int) -> Int {
        ("\n" as NSString).length + ((column + 1) * 3)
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
}
