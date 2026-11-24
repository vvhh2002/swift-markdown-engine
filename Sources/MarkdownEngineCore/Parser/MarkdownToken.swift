//
//  MarkdownToken.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Defines the basic Markdown building blocks the editor works with (bold,
// links, code, LaTeX, etc.), plus shared text attributes.
import Foundation

extension NSAttributedString.Key {
    public static let wikiLinkID = NSAttributedString.Key("NodeLinkID")
    public static let taskCheckbox = NSAttributedString.Key("TaskCheckbox")
    public static let blockQuoteLevel = NSAttributedString.Key("MarkdownBlockQuoteLevel")
    public static let blockQuoteBarColor = NSAttributedString.Key("MarkdownBlockQuoteBarColor")
    public static let blockQuoteBackgroundColor = NSAttributedString.Key("MarkdownBlockQuoteBackgroundColor")
    public static let horizontalRule = NSAttributedString.Key("MarkdownHorizontalRule")
    public static let horizontalRuleColor = NSAttributedString.Key("MarkdownHorizontalRuleColor")
    public static let markdownTable = NSAttributedString.Key("MarkdownTable")
    public static let markdownTableHeader = NSAttributedString.Key("MarkdownTableHeader")
    public static let markdownTableBorderColor = NSAttributedString.Key("MarkdownTableBorderColor")
    public static let markdownTableHeaderBackgroundColor = NSAttributedString.Key("MarkdownTableHeaderBackgroundColor")
    public static let markdownTableAlternateRowBackgroundColor = NSAttributedString.Key("MarkdownTableAlternateRowBackgroundColor")
    public static let markdownTableRowIndex = NSAttributedString.Key("MarkdownTableRowIndex")
    public static let markdownTableRowKey = NSAttributedString.Key("MarkdownTableRowKey")
    public static let markdownTableCellColumn = NSAttributedString.Key("MarkdownTableCellColumn")
    public static let markdownTableCellAlignment = NSAttributedString.Key("MarkdownTableCellAlignment")
    public static let markdownCodeBlock = NSAttributedString.Key("MarkdownCodeBlock")
    public static let markdownSourcePreviewContainer = NSAttributedString.Key("MarkdownSourcePreviewContainer")
    public static let markdownSourcePreviewLabel = NSAttributedString.Key("MarkdownSourcePreviewLabel")
}

public enum MarkdownTokenKind: Sendable, Equatable {
    case italic
    case boldItalic
    case bold
    case strikethrough
    case underline
    case highlight
    case subscriptText
    case superscriptText
    case htmlEntity
    case emojiShortcode
    case htmlInline
    case htmlBlock
    case image
    case htmlMedia
    case link
    case wikiLink
    case heading
    case codeBlock
    case mermaidBlock
    case horizontalRule
    case yamlFrontMatter
    case tocMarker
    case pageBreak
    case blockQuote
    case callout
    case inlineCode
    case table
    case listItem
    case taskListItem
    case footnoteDefinition
    case footnoteReference
    case linkReferenceDefinition
    case blockLatex
    case inlineLatex
    case imageEmbed
}

public extension MarkdownTokenKind {
    var isFencedCodeBlock: Bool {
        self == .codeBlock || self == .mermaidBlock
    }

    var suppressesInlineParsing: Bool {
        isFencedCodeBlock
            || self == .inlineCode
            || self == .horizontalRule
            || self == .yamlFrontMatter
            || self == .tocMarker
            || self == .pageBreak
            || self == .htmlBlock
            || self == .blockLatex
    }
}

public struct MarkdownToken: Sendable, Equatable {
    public let kind: MarkdownTokenKind
    public let range: NSRange
    public let contentRange: NSRange
    public let markerRanges: [NSRange]

    public init(
        kind: MarkdownTokenKind,
        range: NSRange,
        contentRange: NSRange,
        markerRanges: [NSRange]
    ) {
        self.kind = kind
        self.range = range
        self.contentRange = contentRange
        self.markerRanges = markerRanges
    }
}

extension MarkdownToken {
    public func standaloneParagraphRange(in text: NSString) -> NSRange? {
        let paragraphRange = text.paragraphRange(for: range)
        let paragraphText = text.substring(with: paragraphRange) as NSString
        let tokenRelativeRange = NSRange(
            location: range.location - paragraphRange.location,
            length: range.length
        )
        let mutableParagraph = paragraphText.mutableCopy() as! NSMutableString
        mutableParagraph.replaceCharacters(in: tokenRelativeRange, with: "")
        return mutableParagraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? paragraphRange : nil
    }

    public func containsSelectionOrStandaloneParagraph(_ selectionLocation: Int, in text: NSString) -> Bool {
        let start = range.location
        let end = NSMaxRange(range) - 1
        if selectionLocation >= start && selectionLocation <= end {
            return true
        }

        guard let paragraphRange = standaloneParagraphRange(in: text) else {
            return false
        }
        let paragraphEnd = NSMaxRange(paragraphRange)
        let isAtLastParagraphEnd = selectionLocation == text.length && paragraphEnd == text.length
        return (selectionLocation >= paragraphRange.location && selectionLocation < paragraphEnd)
            || isAtLastParagraphEnd
    }
}
