//
//  MarkdownGFMStructures.swift
//  MarkdownEngineCore
//
//  Small platform-neutral structures for GFM-specific syntax.
//

import Foundation

public enum MarkdownTableAlignment: String, Sendable, Equatable, Hashable, CaseIterable {
    case none
    case left
    case center
    case right
}

public struct MarkdownTableColumn: Sendable, Equatable {
    public let index: Int
    public let alignment: MarkdownTableAlignment

    public init(index: Int, alignment: MarkdownTableAlignment) {
        self.index = index
        self.alignment = alignment
    }
}

public struct MarkdownTableStructure: Sendable, Equatable {
    public let range: NSRange
    public let headerRange: NSRange
    public let delimiterRange: NSRange
    public let bodyRanges: [NSRange]
    public let rows: [MarkdownTableRow]
    public let columns: [MarkdownTableColumn]

    public init(
        range: NSRange,
        headerRange: NSRange,
        delimiterRange: NSRange,
        bodyRanges: [NSRange],
        rows: [MarkdownTableRow] = [],
        columns: [MarkdownTableColumn]
    ) {
        self.range = range
        self.headerRange = headerRange
        self.delimiterRange = delimiterRange
        self.bodyRanges = bodyRanges
        self.rows = rows
        self.columns = columns
    }
}

public struct MarkdownTableRow: Sendable, Equatable {
    public let index: Int
    public let range: NSRange
    public let cells: [MarkdownTableCell]

    public init(index: Int, range: NSRange, cells: [MarkdownTableCell]) {
        self.index = index
        self.range = range
        self.cells = cells
    }
}

public struct MarkdownTableCell: Sendable, Equatable {
    public let rowIndex: Int
    public let columnIndex: Int
    public let range: NSRange
    public let contentRange: NSRange

    public init(rowIndex: Int, columnIndex: Int, range: NSRange, contentRange: NSRange) {
        self.rowIndex = rowIndex
        self.columnIndex = columnIndex
        self.range = range
        self.contentRange = contentRange
    }
}

public struct MarkdownTaskListItem: Sendable, Equatable {
    public let range: NSRange
    public let checkboxRange: NSRange
    public let contentRange: NSRange
    public let checked: Bool
    public let indentLevel: Int

    public init(
        range: NSRange,
        checkboxRange: NSRange,
        contentRange: NSRange,
        checked: Bool,
        indentLevel: Int
    ) {
        self.range = range
        self.checkboxRange = checkboxRange
        self.contentRange = contentRange
        self.checked = checked
        self.indentLevel = indentLevel
    }
}

public struct MarkdownListItem: Sendable, Equatable {
    public let range: NSRange
    public let markerRange: NSRange
    public let contentRange: NSRange
    public let marker: String
    public let orderedNumber: Int?
    public let indentLevel: Int

    public init(
        range: NSRange,
        markerRange: NSRange,
        contentRange: NSRange,
        marker: String,
        orderedNumber: Int?,
        indentLevel: Int
    ) {
        self.range = range
        self.markerRange = markerRange
        self.contentRange = contentRange
        self.marker = marker
        self.orderedNumber = orderedNumber
        self.indentLevel = indentLevel
    }
}

public struct MarkdownFootnote: Sendable, Equatable {
    public let id: String
    public let labelRange: NSRange
    public let contentRange: NSRange

    public init(id: String, labelRange: NSRange, contentRange: NSRange) {
        self.id = id
        self.labelRange = labelRange
        self.contentRange = contentRange
    }
}
