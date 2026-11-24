//
//  MarkdownMarkup.swift
//  MarkdownEngineCore
//
//  Platform-neutral Markdown syntax tree and source mapping.
//

import Foundation

public struct MarkdownSourceLocation: Sendable, Equatable, Hashable {
    public let line: Int
    public let columnUTF8: Int
    public let utf16Offset: Int

    public init(line: Int, columnUTF8: Int, utf16Offset: Int) {
        self.line = line
        self.columnUTF8 = columnUTF8
        self.utf16Offset = utf16Offset
    }
}

public struct MarkdownSourceRange: Sendable, Equatable, Hashable {
    public let start: MarkdownSourceLocation
    public let end: MarkdownSourceLocation
    public let nsRange: NSRange

    public init(start: MarkdownSourceLocation, end: MarkdownSourceLocation, nsRange: NSRange) {
        self.start = start
        self.end = end
        self.nsRange = nsRange
    }
}

public struct MarkdownSourceMap: Sendable, Equatable {
    private struct Line: Sendable, Equatable {
        let number: Int
        let fullRange: NSRange
        let contentRange: NSRange
        let text: String
    }

    private let text: String
    private let lines: [Line]

    public init(text: String) {
        self.text = text
        let nsText = text as NSString
        var lines: [Line] = []
        var cursor = 0
        var lineNumber = 1

        while cursor < nsText.length {
            let fullRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let contentRange = Self.contentRangeExcludingLineEnding(fullRange, in: nsText)
            let lineText = contentRange.length > 0 ? nsText.substring(with: contentRange) : ""
            lines.append(Line(
                number: lineNumber,
                fullRange: fullRange,
                contentRange: contentRange,
                text: lineText
            ))

            let next = NSMaxRange(fullRange)
            if next <= cursor { break }
            cursor = next
            lineNumber += 1
        }

        if lines.isEmpty {
            lines.append(Line(
                number: 1,
                fullRange: NSRange(location: 0, length: 0),
                contentRange: NSRange(location: 0, length: 0),
                text: ""
            ))
        }

        self.lines = lines
    }

    public func sourceRange(for nsRange: NSRange) -> MarkdownSourceRange {
        let nsText = text as NSString
        let start = sourceLocation(forUTF16Offset: max(0, min(nsRange.location, nsText.length)))
        let endLocation = max(0, min(NSMaxRange(nsRange), nsText.length))
        let end = sourceLocation(forUTF16Offset: endLocation)
        return MarkdownSourceRange(
            start: start,
            end: end,
            nsRange: NSRange(location: start.utf16Offset, length: end.utf16Offset - start.utf16Offset)
        )
    }

    public func nsRange(from sourceRange: MarkdownSourceRange) -> NSRange {
        let start = utf16Offset(for: sourceRange.start)
        let end = utf16Offset(for: sourceRange.end)
        return NSRange(location: min(start, end), length: abs(end - start))
    }

    public func sourceLocation(forUTF16Offset offset: Int) -> MarkdownSourceLocation {
        let nsText = text as NSString
        let clamped = max(0, min(offset, nsText.length))
        let line = line(containingUTF16Offset: clamped)
        let localEnd = max(line.contentRange.location, min(clamped, NSMaxRange(line.contentRange)))
        let prefixLength = max(0, localEnd - line.contentRange.location)
        let prefix = prefixLength > 0
            ? nsText.substring(with: NSRange(location: line.contentRange.location, length: prefixLength))
            : ""
        return MarkdownSourceLocation(
            line: line.number,
            columnUTF8: prefix.utf8.count,
            utf16Offset: clamped
        )
    }

    public func utf16Offset(for location: MarkdownSourceLocation) -> Int {
        let line = lines.first { $0.number == location.line } ?? lines.last!
        let localOffset = Self.utf16Offset(forUTF8Column: location.columnUTF8, in: line.text)
        return line.contentRange.location + localOffset
    }

    private func line(containingUTF16Offset offset: Int) -> Line {
        for (index, line) in lines.enumerated()
        where offset >= line.fullRange.location
            && (offset < NSMaxRange(line.fullRange) || index == lines.count - 1) {
            return line
        }
        return offset <= 0 ? lines[0] : lines[lines.count - 1]
    }

    private static func contentRangeExcludingLineEnding(_ lineRange: NSRange, in nsText: NSString) -> NSRange {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location {
            let value = nsText.character(at: end - 1)
            if value == 10 || value == 13 {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: lineRange.location, length: end - lineRange.location)
    }

    private static func utf16Offset(forUTF8Column column: Int, in line: String) -> Int {
        let target = max(0, column)
        var consumedUTF8 = 0
        var consumedUTF16 = 0

        for scalar in line.unicodeScalars {
            let scalarText = String(scalar)
            let nextUTF8 = consumedUTF8 + scalarText.utf8.count
            if nextUTF8 > target {
                break
            }
            consumedUTF8 = nextUTF8
            consumedUTF16 += scalarText.utf16.count
        }

        return consumedUTF16
    }
}

public enum MarkdownCalloutKind: String, Sendable, Equatable, CaseIterable {
    case note
    case tip
    case important
    case warning
    case caution

    public init?(rawLabel: String) {
        self.init(rawValue: rawLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    public var label: String {
        rawValue.uppercased()
    }
}

public enum MarkdownMarkupKind: Sendable, Equatable {
    case document
    case paragraph
    case heading(level: Int)
    case yamlFrontMatter
    case tocMarker
    case pageBreak
    case blockQuote(level: Int)
    case callout(kind: MarkdownCalloutKind, level: Int)
    case thematicBreak
    case htmlBlock
    case codeBlock(language: String?)
    case mermaidBlock
    case orderedList(startIndex: Int, indentLevel: Int)
    case unorderedList(indentLevel: Int)
    case listItem(marker: String, orderedNumber: Int?, indentLevel: Int, checked: Bool?)
    case table(columns: [MarkdownTableColumn])
    case tableHead
    case tableBody
    case tableRow(index: Int)
    case tableCell(row: Int, column: Int, alignment: MarkdownTableAlignment)
    case link
    case wikiLink
    case image
    case htmlImage
    case imageEmbed
    case inlineCode
    case emphasis
    case strong
    case strongEmphasis
    case strikethrough
    case underline
    case highlight
    case subscriptText
    case superscriptText
    case htmlInline(tagName: String)
    case htmlEntity
    /// A backslash-escaped ASCII punctuation character: the marker is the backslash,
    /// the content the character it makes literal.
    case escapedCharacter
    case htmlMedia(kind: MarkdownHTMLMediaKind)
    case emojiShortcode
    case footnoteDefinition(id: String)
    case footnoteReference(id: String)
    case linkReferenceDefinition(id: String)
    case latexBlock
    case latexInline
}

public extension MarkdownMarkupKind {
    var isSourceRevealBlockWhenActive: Bool {
        switch self {
        case .heading, .yamlFrontMatter, .tocMarker, .pageBreak, .blockQuote, .callout, .thematicBreak,
             .htmlBlock, .codeBlock, .mermaidBlock, .listItem, .latexBlock:
            return true
        default:
            return false
        }
    }

    var isSourceRevealInlineWhenActive: Bool {
        switch self {
        case .link, .wikiLink, .image, .htmlImage, .imageEmbed, .inlineCode, .emphasis, .strong,
             .strongEmphasis, .strikethrough, .underline, .highlight, .subscriptText, .superscriptText,
             .htmlInline, .htmlEntity, .escapedCharacter, .htmlMedia, .emojiShortcode, .latexInline:
            return true
        default:
            return false
        }
    }

    var isSourceRevealWhenActive: Bool {
        isSourceRevealBlockWhenActive || isSourceRevealInlineWhenActive
    }
}

public struct MarkdownMarkupNode: Sendable, Equatable {
    public let kind: MarkdownMarkupKind
    public let range: NSRange
    public let sourceRange: MarkdownSourceRange
    public let contentRange: NSRange?
    public let markerRanges: [NSRange]
    public let tokenIndex: Int?
    public let children: [MarkdownMarkupNode]

    public init(
        kind: MarkdownMarkupKind,
        range: NSRange,
        sourceRange: MarkdownSourceRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        tokenIndex: Int? = nil,
        children: [MarkdownMarkupNode] = []
    ) {
        self.kind = kind
        self.range = range
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.markerRanges = markerRanges
        self.tokenIndex = tokenIndex
        self.children = children
    }

    public func descendants(includingSelf: Bool = false) -> [MarkdownMarkupNode] {
        var result: [MarkdownMarkupNode] = includingSelf ? [self] : []
        for child in children {
            result.append(child)
            result.append(contentsOf: child.descendants())
        }
        return result
    }

    public func firstDescendant(where predicate: (MarkdownMarkupNode) -> Bool) -> MarkdownMarkupNode? {
        for child in children {
            if predicate(child) {
                return child
            }
            if let match = child.firstDescendant(where: predicate) {
                return match
            }
        }
        return nil
    }

    public var isSourceRevealBlockWhenActive: Bool {
        kind.isSourceRevealBlockWhenActive
    }

    public var isSourceRevealInlineWhenActive: Bool {
        kind.isSourceRevealInlineWhenActive
    }

    public var isSourceRevealWhenActive: Bool {
        kind.isSourceRevealWhenActive
    }
}

public protocol MarkdownMarkupVisitor {
    associatedtype Result

    mutating func defaultVisit(_ node: MarkdownMarkupNode) -> Result
    mutating func visit(_ node: MarkdownMarkupNode) -> Result
    mutating func visitDocument(_ node: MarkdownMarkupNode) -> Result
    mutating func visitParagraph(_ node: MarkdownMarkupNode) -> Result
    mutating func visitHeading(_ node: MarkdownMarkupNode) -> Result
    mutating func visitYamlFrontMatter(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTocMarker(_ node: MarkdownMarkupNode) -> Result
    mutating func visitPageBreak(_ node: MarkdownMarkupNode) -> Result
    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) -> Result
    mutating func visitCallout(_ node: MarkdownMarkupNode) -> Result
    mutating func visitThematicBreak(_ node: MarkdownMarkupNode) -> Result
    mutating func visitHTMLBlock(_ node: MarkdownMarkupNode) -> Result
    mutating func visitCodeBlock(_ node: MarkdownMarkupNode) -> Result
    mutating func visitMermaidBlock(_ node: MarkdownMarkupNode) -> Result
    mutating func visitOrderedList(_ node: MarkdownMarkupNode) -> Result
    mutating func visitUnorderedList(_ node: MarkdownMarkupNode) -> Result
    mutating func visitListItem(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTable(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTableHead(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTableBody(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTableRow(_ node: MarkdownMarkupNode) -> Result
    mutating func visitTableCell(_ node: MarkdownMarkupNode) -> Result
    mutating func visitInline(_ node: MarkdownMarkupNode) -> Result
}

public extension MarkdownMarkupVisitor {
    mutating func visit(_ node: MarkdownMarkupNode) -> Result {
        switch node.kind {
        case .document:
            return visitDocument(node)
        case .paragraph:
            return visitParagraph(node)
        case .heading:
            return visitHeading(node)
        case .yamlFrontMatter:
            return visitYamlFrontMatter(node)
        case .tocMarker:
            return visitTocMarker(node)
        case .pageBreak:
            return visitPageBreak(node)
        case .blockQuote:
            return visitBlockQuote(node)
        case .callout:
            return visitCallout(node)
        case .thematicBreak:
            return visitThematicBreak(node)
        case .htmlBlock:
            return visitHTMLBlock(node)
        case .codeBlock:
            return visitCodeBlock(node)
        case .mermaidBlock:
            return visitMermaidBlock(node)
        case .orderedList:
            return visitOrderedList(node)
        case .unorderedList:
            return visitUnorderedList(node)
        case .listItem:
            return visitListItem(node)
        case .table:
            return visitTable(node)
        case .tableHead:
            return visitTableHead(node)
        case .tableBody:
            return visitTableBody(node)
        case .tableRow:
            return visitTableRow(node)
        case .tableCell:
            return visitTableCell(node)
        case .link, .wikiLink, .image, .htmlImage, .imageEmbed, .inlineCode, .emphasis, .strong,
             .strongEmphasis, .strikethrough, .underline, .highlight, .subscriptText, .superscriptText,
             .htmlInline, .htmlEntity, .escapedCharacter, .htmlMedia, .emojiShortcode, .footnoteDefinition, .footnoteReference,
             .linkReferenceDefinition, .latexBlock, .latexInline:
            return visitInline(node)
        }
    }

    mutating func visitDocument(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitParagraph(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitHeading(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitYamlFrontMatter(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTocMarker(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitPageBreak(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitCallout(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitThematicBreak(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitHTMLBlock(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitCodeBlock(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitMermaidBlock(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitOrderedList(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitUnorderedList(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitListItem(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTable(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTableHead(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTableBody(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTableRow(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitTableCell(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitInline(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
}

public enum MarkdownMarkupParser {
    public static func parse(
        _ text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownMarkupNode {
        MarkdownTokenCompatibility.indexedMarkup(MarkdownASTParser.parse(
            text,
            syntaxExtensions: syntaxExtensions
        ))
    }

    public static func parse(
        _ text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownMarkupNode {
        parse(text, tokens: precomputedTokens, syntaxExtensions: configuration.syntaxExtensions)
    }
}
