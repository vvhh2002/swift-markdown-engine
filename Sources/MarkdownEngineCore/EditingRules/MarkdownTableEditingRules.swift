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

    private enum NavigationDirection {
        case forward
        case backward
    }

    private struct LocatedCell {
        let flattenedIndex: Int
        let flattenedCells: [MarkdownTableCell]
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
            return LocatedCell(flattenedIndex: index, flattenedCells: cells)
        }
        return nil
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
