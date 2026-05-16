//
//  MarkdownGFMStructures.swift
//  MarkdownEngineCore
//
//  Small platform-neutral structures for GFM-specific syntax.
//

import Foundation

public enum MarkdownTableAlignment: Sendable, Equatable {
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
    public let columns: [MarkdownTableColumn]

    public init(
        range: NSRange,
        headerRange: NSRange,
        delimiterRange: NSRange,
        bodyRanges: [NSRange],
        columns: [MarkdownTableColumn]
    ) {
        self.range = range
        self.headerRange = headerRange
        self.delimiterRange = delimiterRange
        self.bodyRanges = bodyRanges
        self.columns = columns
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
