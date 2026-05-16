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

public enum MarkdownMarkupKind: Sendable, Equatable {
    case document
    case paragraph
    case heading(level: Int)
    case blockQuote(level: Int)
    case thematicBreak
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
    case imageEmbed
    case inlineCode
    case emphasis
    case strong
    case strongEmphasis
    case strikethrough
    case footnoteDefinition(id: String)
    case footnoteReference(id: String)
    case linkReferenceDefinition(id: String)
    case latexBlock
    case latexInline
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
}

public protocol MarkdownMarkupVisitor {
    associatedtype Result

    mutating func defaultVisit(_ node: MarkdownMarkupNode) -> Result
    mutating func visit(_ node: MarkdownMarkupNode) -> Result
    mutating func visitDocument(_ node: MarkdownMarkupNode) -> Result
    mutating func visitParagraph(_ node: MarkdownMarkupNode) -> Result
    mutating func visitHeading(_ node: MarkdownMarkupNode) -> Result
    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) -> Result
    mutating func visitThematicBreak(_ node: MarkdownMarkupNode) -> Result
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
        case .blockQuote:
            return visitBlockQuote(node)
        case .thematicBreak:
            return visitThematicBreak(node)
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
        case .link, .wikiLink, .image, .imageEmbed, .inlineCode, .emphasis, .strong, .strongEmphasis,
             .strikethrough, .footnoteDefinition, .footnoteReference, .linkReferenceDefinition, .latexBlock, .latexInline:
            return visitInline(node)
        }
    }

    mutating func visitDocument(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitParagraph(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitHeading(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
    mutating func visitThematicBreak(_ node: MarkdownMarkupNode) -> Result { defaultVisit(node) }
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
    private struct IndexedToken {
        let index: Int
        let token: MarkdownToken
    }

    public static func parse(_ text: String, tokens precomputedTokens: [MarkdownToken]? = nil) -> MarkdownMarkupNode {
        let tokens = precomputedTokens ?? MarkdownTokenizer.parseTokens(in: text)
        let sourceMap = MarkdownSourceMap(text: text)
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        return makeNode(
            kind: .document,
            range: fullRange,
            contentRange: fullRange,
            children: blockNodes(in: text, tokens: tokens, sourceMap: sourceMap),
            sourceMap: sourceMap
        )
    }

    private static func blockNodes(
        in text: String,
        tokens: [MarkdownToken],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let indexedTokens = tokens.enumerated().map { IndexedToken(index: $0.offset, token: $0.element) }
        let sortedTokens = indexedTokens
            .filter { isStructuralToken($0.token) }
            .sorted { lhs, rhs in
                lhs.token.range.location == rhs.token.range.location
                    ? lhs.token.range.length > rhs.token.range.length
                    : lhs.token.range.location < rhs.token.range.location
            }

        var nodes: [MarkdownMarkupNode] = []
        var index = 0
        while index < sortedTokens.count {
            let token = sortedTokens[index]
            switch token.token.kind {
            case .table:
                if let table = tableNode(from: token, in: text, tokens: indexedTokens, sourceMap: sourceMap) {
                    nodes.append(table)
                }
                index += 1
            case .listItem, .taskListItem:
                let end = listRunEnd(startingAt: index, in: sortedTokens, text: text)
                let run = Array(sortedTokens[index..<end])
                if let list = listNode(from: run, in: text, tokens: indexedTokens, sourceMap: sourceMap) {
                    nodes.append(list)
                }
                index = end
            default:
                if let node = node(from: token, in: text, tokens: indexedTokens, sourceMap: sourceMap) {
                    nodes.append(node)
                }
                index += 1
            }
        }

        nodes.append(contentsOf: paragraphNodes(
            in: text,
            nsText: nsText,
            tokens: indexedTokens,
            coveredRanges: nodes.map(\.range),
            sourceMap: sourceMap
        ))

        return nodes.sorted { lhs, rhs in
            lhs.range.location == rhs.range.location
                ? lhs.range.length > rhs.range.length
                : lhs.range.location < rhs.range.location
        }
    }

    private static func isStructuralToken(_ token: MarkdownToken) -> Bool {
        switch token.kind {
        case .heading, .codeBlock, .mermaidBlock, .horizontalRule, .blockQuote,
             .table, .listItem, .taskListItem, .footnoteDefinition, .linkReferenceDefinition,
             .blockLatex:
            return true
        default:
            return false
        }
    }

    private static func isInlineToken(_ token: MarkdownToken) -> Bool {
        switch token.kind {
        case .italic, .boldItalic, .bold, .strikethrough, .image, .link, .wikiLink,
             .inlineCode, .footnoteReference, .inlineLatex, .imageEmbed:
            return true
        default:
            return false
        }
    }

    private static func listRunEnd(
        startingAt startIndex: Int,
        in tokens: [IndexedToken],
        text: String
    ) -> Int {
        let nsText = text as NSString
        var end = startIndex + 1
        var previousRange = tokens[startIndex].token.range
        while end < tokens.count,
              tokens[end].token.kind == .listItem || tokens[end].token.kind == .taskListItem {
            let gapLocation = NSMaxRange(previousRange)
            let gapLength = tokens[end].token.range.location - gapLocation
            if gapLength > 0 {
                let gap = nsText.substring(with: NSRange(location: gapLocation, length: gapLength))
                if !gap.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    break
                }
            }
            previousRange = tokens[end].token.range
            end += 1
        }
        return end
    }

    private static func listNode(
        from tokens: [IndexedToken],
        in text: String,
        tokens allTokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let firstToken = tokens.first,
              let firstItem = listItem(from: firstToken.token, in: text) else {
            return nil
        }

        let children = tokens.compactMap { indexedToken -> MarkdownMarkupNode? in
            let token = indexedToken.token
            guard let item = listItem(from: token, in: text) else { return nil }
            return makeNode(
                kind: .listItem(
                    marker: item.marker,
                    orderedNumber: item.orderedNumber,
                    indentLevel: item.indentLevel,
                    checked: item.checked
                ),
                range: item.range,
                contentRange: item.contentRange,
                markerRanges: token.markerRanges,
                tokenIndex: indexedToken.index,
                children: inlineNodes(in: item.contentRange, text: text, tokens: allTokens, sourceMap: sourceMap),
                sourceMap: sourceMap
            )
        }

        guard let lastRange = tokens.last?.token.range else { return nil }
        let range = NSRange(
            location: firstToken.token.range.location,
            length: NSMaxRange(lastRange) - firstToken.token.range.location
        )
        let kind: MarkdownMarkupKind
        if let startIndex = firstItem.orderedNumber {
            kind = .orderedList(startIndex: startIndex, indentLevel: firstItem.indentLevel)
        } else {
            kind = .unorderedList(indentLevel: firstItem.indentLevel)
        }
        return makeNode(kind: kind, range: range, children: children, sourceMap: sourceMap)
    }

    private struct ListItemSyntax {
        let range: NSRange
        let contentRange: NSRange
        let marker: String
        let orderedNumber: Int?
        let indentLevel: Int
        let checked: Bool?
    }

    private static func listItem(from token: MarkdownToken, in text: String) -> ListItemSyntax? {
        let nsText = text as NSString
        if token.kind == .listItem,
           let item = MarkdownTokenizer.listItem(from: token, in: text) {
            return ListItemSyntax(
                range: item.range,
                contentRange: item.contentRange,
                marker: item.marker,
                orderedNumber: item.orderedNumber,
                indentLevel: item.indentLevel,
                checked: nil
            )
        }

        guard token.kind == .taskListItem,
              let item = MarkdownTokenizer.taskListItem(from: token, in: text),
              let markerRange = token.markerRanges.first,
              markerRange.location >= 0,
              NSMaxRange(markerRange) <= nsText.length else {
            return nil
        }

        let marker = nsText.substring(with: markerRange).trimmingCharacters(in: .whitespaces)
        let orderedNumber = marker.hasSuffix(".") ? Int(marker.dropLast()) : nil
        return ListItemSyntax(
            range: item.range,
            contentRange: item.contentRange,
            marker: marker,
            orderedNumber: orderedNumber,
            indentLevel: item.indentLevel,
            checked: item.checked
        )
    }

    private static func tableNode(
        from indexedToken: IndexedToken,
        in text: String,
        tokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let token = indexedToken.token
        guard let structure = MarkdownTokenizer.tableStructure(from: token, in: text) else { return nil }
        let headRow = tableRowNode(
            from: structure.rows.first { $0.index == 0 },
            columns: structure.columns,
            text: text,
            tokens: tokens,
            sourceMap: sourceMap
        )
        let headChildren = headRow.map { [$0] } ?? []
        let head = makeNode(
            kind: .tableHead,
            range: structure.headerRange,
            children: headChildren,
            sourceMap: sourceMap
        )

        let bodyRows = structure.rows
            .filter { $0.index > 0 }
            .compactMap {
                tableRowNode(from: $0, columns: structure.columns, text: text, tokens: tokens, sourceMap: sourceMap)
            }
        let bodyRange = bodyRows.reduce(NSRange(location: NSMaxRange(structure.delimiterRange), length: 0)) { partial, row in
            if partial.length == 0 {
                return row.range
            }
            let start = min(partial.location, row.range.location)
            let end = max(NSMaxRange(partial), NSMaxRange(row.range))
            return NSRange(location: start, length: end - start)
        }
        let body = makeNode(kind: .tableBody, range: bodyRange, children: bodyRows, sourceMap: sourceMap)

        return makeNode(
            kind: .table(columns: structure.columns),
            range: structure.range,
            contentRange: structure.range,
            markerRanges: token.markerRanges,
            tokenIndex: indexedToken.index,
            children: [head, body],
            sourceMap: sourceMap
        )
    }

    private static func tableRowNode(
        from row: MarkdownTableRow?,
        columns: [MarkdownTableColumn],
        text: String,
        tokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let row else { return nil }
        let cells = row.cells.map { cell in
            let alignment = columns.first { $0.index == cell.columnIndex }?.alignment ?? .none
            return makeNode(
                kind: .tableCell(row: cell.rowIndex, column: cell.columnIndex, alignment: alignment),
                range: cell.range,
                contentRange: cell.contentRange,
                children: inlineNodes(in: cell.contentRange, text: text, tokens: tokens, sourceMap: sourceMap),
                sourceMap: sourceMap
            )
        }
        return makeNode(
            kind: .tableRow(index: row.index),
            range: row.range,
            children: cells,
            sourceMap: sourceMap
        )
    }

    private static func node(
        from indexedToken: IndexedToken,
        in text: String,
        tokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let token = indexedToken.token
        let kind: MarkdownMarkupKind
        switch token.kind {
        case .heading:
            kind = .heading(level: token.markerRanges.first?.length ?? 1)
        case .blockQuote:
            kind = .blockQuote(level: MarkdownTokenizer.blockQuoteLevel(from: token, in: text) ?? 1)
        case .horizontalRule:
            kind = .thematicBreak
        case .codeBlock:
            kind = .codeBlock(language: MarkdownTokenizer.extractLanguage(from: token, in: text))
        case .mermaidBlock:
            kind = .mermaidBlock
        case .footnoteDefinition:
            kind = .footnoteDefinition(id: MarkdownTokenizer.footnote(from: token, in: text)?.id ?? "")
        case .linkReferenceDefinition:
            kind = .linkReferenceDefinition(id: MarkdownTokenizer.linkReferenceDefinition(from: token, in: text)?.id ?? "")
        case .blockLatex:
            kind = .latexBlock
        default:
            return nil
        }

        return makeNode(
            kind: kind,
            range: token.range,
            contentRange: token.contentRange,
            markerRanges: token.markerRanges,
            tokenIndex: indexedToken.index,
            children: childNodes(for: token, text: text, tokens: tokens, sourceMap: sourceMap),
            sourceMap: sourceMap
        )
    }

    private static func childNodes(
        for token: MarkdownToken,
        text: String,
        tokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        switch token.kind {
        case .heading, .blockQuote:
            return inlineNodes(in: token.contentRange, text: text, tokens: tokens, sourceMap: sourceMap)
        default:
            return []
        }
    }

    private static func paragraphNodes(
        in text: String,
        nsText: NSString,
        tokens: [IndexedToken],
        coveredRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let inlineTokens = tokens
            .filter { isInlineToken($0.token) }
            .filter { token in
                !coveredRanges.contains { NSIntersectionRange($0, token.token.range).length > 0 }
            }
            .sorted { $0.token.range.location < $1.token.range.location }

        var tokensByParagraph: [String: [IndexedToken]] = [:]
        var paragraphRanges: [String: NSRange] = [:]
        for indexedToken in inlineTokens {
            let paragraphRange = contentRangeExcludingLineEnding(nsText.paragraphRange(for: indexedToken.token.range), in: nsText)
            guard paragraphRange.length > 0 else { continue }
            let key = rangeKey(paragraphRange)
            tokensByParagraph[key, default: []].append(indexedToken)
            paragraphRanges[key] = paragraphRange
        }

        return paragraphRanges.values
            .sorted { $0.location < $1.location }
            .map { range in
                makeNode(
                    kind: .paragraph,
                    range: range,
                    contentRange: range,
                    children: inlineNodes(
                        in: range,
                        text: text,
                        tokens: tokensByParagraph[rangeKey(range)] ?? [],
                        sourceMap: sourceMap
                    ),
                    sourceMap: sourceMap
                )
            }
    }

    private static func inlineNodes(
        in range: NSRange,
        text: String,
        tokens: [IndexedToken],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        tokens
            .filter { isInlineToken($0.token) }
            .filter { contains($0.token.range, in: range) }
            .sorted { lhs, rhs in
                lhs.token.range.location == rhs.token.range.location
                    ? lhs.token.range.length > rhs.token.range.length
                    : lhs.token.range.location < rhs.token.range.location
            }
            .compactMap { inlineNode(from: $0, in: text, sourceMap: sourceMap) }
    }

    private static func inlineNode(
        from indexedToken: IndexedToken,
        in text: String,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let token = indexedToken.token
        let kind: MarkdownMarkupKind
        switch token.kind {
        case .italic:
            kind = .emphasis
        case .bold:
            kind = .strong
        case .boldItalic:
            kind = .strongEmphasis
        case .strikethrough:
            kind = .strikethrough
        case .image:
            kind = .image
        case .link:
            kind = .link
        case .wikiLink:
            kind = .wikiLink
        case .inlineCode:
            kind = .inlineCode
        case .footnoteReference:
            kind = .footnoteReference(id: MarkdownTokenizer.footnote(from: token, in: text)?.id ?? "")
        case .inlineLatex:
            kind = .latexInline
        case .imageEmbed:
            kind = .imageEmbed
        default:
            return nil
        }

        return makeNode(
            kind: kind,
            range: token.range,
            contentRange: token.contentRange,
            markerRanges: token.markerRanges,
            tokenIndex: indexedToken.index,
            sourceMap: sourceMap
        )
    }

    private static func contains(_ child: NSRange, in parent: NSRange) -> Bool {
        child.location >= parent.location && NSMaxRange(child) <= NSMaxRange(parent)
    }

    private static func contentRangeExcludingLineEnding(_ range: NSRange, in text: NSString) -> NSRange {
        var end = NSMaxRange(range)
        while end > range.location {
            let value = text.character(at: end - 1)
            if value == 10 || value == 13 {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: range.location, length: end - range.location)
    }

    private static func rangeKey(_ range: NSRange) -> String {
        "\(range.location):\(range.length)"
    }

    private static func makeNode(
        kind: MarkdownMarkupKind,
        range: NSRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        tokenIndex: Int? = nil,
        children: [MarkdownMarkupNode] = [],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode {
        MarkdownMarkupNode(
            kind: kind,
            range: range,
            sourceRange: sourceMap.sourceRange(for: range),
            contentRange: contentRange,
            markerRanges: markerRanges,
            tokenIndex: tokenIndex,
            children: children
        )
    }
}
