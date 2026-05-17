//
//  MarkdownASTParser.swift
//  MarkdownEngineCore
//
//  Source-to-AST Markdown parser used by the editor core.
//

import Foundation

enum MarkdownASTParser {
    private struct SourceLine {
        let fullRange: NSRange
        let contentRange: NSRange
        let text: String
    }

    private struct ListItemSyntax {
        let range: NSRange
        let contentRange: NSRange
        let marker: String
        let markerRanges: [NSRange]
        let orderedNumber: Int?
        let indentLevel: Int
        let checked: Bool?
    }

    private static let imageEmbedRegex = try! NSRegularExpression(
        pattern: "!\\[\\[([^\\]\\r\\n]*)\\]\\]"
    )
    private static let wikiLinkRegex = try! NSRegularExpression(
        pattern: "\\[\\[([^\\|\\]\\r\\n]*)\\|?([^\\]\\r\\n]*)\\]\\]"
    )
    private static let markdownImageInlineRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]\r\n]*)\]\(([^\r\n]*)\)"#
    )
    private static let markdownImageReferenceRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]\r\n]*)\]\[([^\]\r\n]+)\]"#
    )
    private static let markdownLinkRegex = try! NSRegularExpression(
        pattern: "\\[([^\\]\\r\\n]+)\\]\\(([^\\)\\r\\n]+)\\)"
    )
    private static let headingRegex = try! NSRegularExpression(
        pattern: "^\\s*(#{1,6}) +(.*)$",
        options: [.anchorsMatchLines]
    )
    private static let horizontalRuleRegex = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(?:(?:-[ \t]*){3,}|(?:_[ \t]*){3,}|(?:\*[ \t]*){3,})$"#,
        options: [.anchorsMatchLines]
    )
    private static let blockQuoteRegex = try! NSRegularExpression(
        pattern: #"^([ \t]{0,3})((?:>[ \t]?)+)([^\r\n]*)"#,
        options: [.anchorsMatchLines]
    )
    private static let taskListRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+*•]|\d+\.)([ \t]+)(\[[ xX]\])(?=[ \t])"#,
        options: [.anchorsMatchLines]
    )
    private static let listItemRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+*•]|\d+\.)([ \t]+)(.*)$"#,
        options: [.anchorsMatchLines]
    )
    private static let footnoteDefinitionRegex = try! NSRegularExpression(
        pattern: #"^\[\^([^\]\r\n]+)\]:[ \t]*(.*)$"#,
        options: [.anchorsMatchLines]
    )
    private static let footnoteReferenceRegex = try! NSRegularExpression(
        pattern: #"\[\^([^\]\r\n]+)\]"#
    )
    private static let linkReferenceDefinitionRegex = try! NSRegularExpression(
        pattern: #"^\[([^\]\r\n]+)\]:[ \t]*(\S.*?)[ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let codeBlockRegex = try! NSRegularExpression(
        pattern: #"^```[ \t]*([A-Za-z0-9_+#.-]*?)[ \t]*\r?\n((?:(?!^```[^\r\n]*$)[\s\S])*?)^(```)[^\r\n]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let inlineCodeRegex = try! NSRegularExpression(
        pattern: "`([^`\\n]+)`"
    )
    private static let blockLatexRegex = try! NSRegularExpression(
        pattern: #"(?s)(?<!\$)\$\$(.+?)\$\$"#
    )
    private static let inlineLatexRegex = try! NSRegularExpression(
        pattern: "(?<!\\$)\\$(?!\\$)([^$\\n]+?)\\$(?!\\$)"
    )
    private static let strikethroughRegex = try! NSRegularExpression(
        pattern: #"~~([^\r\n]+?)~~"#
    )

    static func parse(_ text: String) -> MarkdownMarkupNode {
        let nsText = text as NSString
        let sourceMap = MarkdownSourceMap(text: text)
        let fullRange = NSRange(location: 0, length: nsText.length)

        let fencedCodeNodes = fencedCodeBlockNodes(in: text, sourceMap: sourceMap)
        let indentedCodeNodes = indentedCodeBlockNodes(
            in: text,
            excluding: fencedCodeNodes,
            sourceMap: sourceMap
        )
        let codeNodes = (fencedCodeNodes + indentedCodeNodes).sorted(by: sourceOrder)
        let blockLatexNodes = blockLatexNodes(in: text, excluding: codeNodes, sourceMap: sourceMap)
        let suppressedBlocks = codeNodes + blockLatexNodes
        let inlineNodes = inlineNodes(in: text, excluding: suppressedBlocks, sourceMap: sourceMap)
        let blockNodes = structuralBlockNodes(
            in: text,
            lines: sourceLines(in: nsText),
            codeNodes: codeNodes,
            blockLatexNodes: blockLatexNodes,
            inlineNodes: inlineNodes,
            sourceMap: sourceMap
        )
        let coveredRanges = blockNodes.map(\.range)
        let paragraphs = paragraphNodes(
            in: text,
            nsText: nsText,
            inlineNodes: inlineNodes,
            coveredRanges: coveredRanges,
            sourceMap: sourceMap
        )
        let children = (blockNodes + paragraphs).sorted(by: sourceOrder)

        return makeNode(
            kind: .document,
            range: fullRange,
            contentRange: fullRange,
            children: children,
            sourceMap: sourceMap
        )
    }

    private static func structuralBlockNodes(
        in text: String,
        lines: [SourceLine],
        codeNodes: [MarkdownMarkupNode],
        blockLatexNodes: [MarkdownMarkupNode],
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let excludedNodes = codeNodes + blockLatexNodes
        var nodes = codeNodes + blockLatexNodes
        nodes.append(contentsOf: tableNodes(
            in: text,
            lines: lines,
            excludedNodes: excludedNodes,
            inlineNodes: inlineNodes,
            sourceMap: sourceMap
        ))

        var index = 0
        while index < lines.count {
            if rangeOverlaps(lines[index].contentRange, nodes.map(\.range)) {
                index += 1
                continue
            }

            if let end = listRunEnd(startingAt: index, lines: lines, occupiedRanges: nodes.map(\.range)),
               end > index {
                let run = Array(lines[index..<end])
                if let list = listNode(from: run, in: text, inlineNodes: inlineNodes, sourceMap: sourceMap) {
                    nodes.append(list)
                }
                index = end
                continue
            }

            index += 1
        }

        for line in lines {
            if rangeOverlaps(line.contentRange, nodes.map(\.range)) { continue }
            if let heading = headingNode(from: line, in: text, inlineNodes: inlineNodes, sourceMap: sourceMap) {
                nodes.append(heading)
                continue
            }
            if let thematicBreak = thematicBreakNode(from: line, in: text, sourceMap: sourceMap) {
                nodes.append(thematicBreak)
                continue
            }
            if let blockQuote = blockQuoteNode(from: line, in: text, inlineNodes: inlineNodes, sourceMap: sourceMap) {
                nodes.append(blockQuote)
                continue
            }
            if let footnote = footnoteDefinitionNode(from: line, in: text, sourceMap: sourceMap) {
                nodes.append(footnote)
                continue
            }
            if let reference = linkReferenceDefinitionNode(from: line, in: text, sourceMap: sourceMap) {
                nodes.append(reference)
            }
        }

        return nodes.sorted(by: sourceOrder)
    }

    private static func fencedCodeBlockNodes(
        in text: String,
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        return codeBlockRegex.matches(in: text, options: [], range: fullRange).map { match in
            let full = match.range(at: 0)
            let contentRange = match.range(at: 2)
            let closingFence = match.range(at: 3)
            let tokenEnd = NSMaxRange(closingFence)
            let range = NSRange(location: full.location, length: tokenEnd - full.location)
            let openingLength = max(3, min(contentRange.location - range.location, range.length))
            let openingMarker = NSRange(location: range.location, length: openingLength)
            let language = nsText.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let kind: MarkdownMarkupKind = isMermaidLanguage(language)
                ? .mermaidBlock
                : .codeBlock(language: language.isEmpty ? nil : language)
            return makeNode(
                kind: kind,
                range: range,
                contentRange: contentRange,
                markerRanges: [openingMarker, closingFence],
                sourceMap: sourceMap
            )
        }
    }

    private static func indentedCodeBlockNodes(
        in text: String,
        excluding excludedNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let lines = sourceLines(in: nsText)
        let excludedRanges = excludedNodes.map(\.range)
        var nodes: [MarkdownMarkupNode] = []
        var index = 0

        while index < lines.count {
            if rangeOverlaps(lines[index].contentRange, excludedRanges) {
                index += 1
                continue
            }
            guard indentationMarkerRange(in: lines[index]) != nil else {
                index += 1
                continue
            }

            var blockLines: [SourceLine] = []
            var lastIndentedLineIndex = -1
            var cursor = index
            while cursor < lines.count {
                let line = lines[cursor]
                if rangeOverlaps(line.contentRange, excludedRanges) { break }
                if indentationMarkerRange(in: line) != nil {
                    blockLines.append(line)
                    lastIndentedLineIndex = blockLines.count - 1
                    cursor += 1
                    continue
                }
                if line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    blockLines.append(line)
                    cursor += 1
                    continue
                }
                break
            }

            if lastIndentedLineIndex >= 0 {
                let meaningfulLines = Array(blockLines.prefix(lastIndentedLineIndex + 1))
                if let node = indentedCodeBlockNode(from: meaningfulLines, sourceMap: sourceMap) {
                    nodes.append(node)
                }
            }
            index = max(cursor, index + 1)
        }

        return nodes
    }

    private static func indentedCodeBlockNode(
        from lines: [SourceLine],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let first = lines.first,
              let last = lines.last,
              let firstMarker = indentationMarkerRange(in: first) else {
            return nil
        }
        let markerRanges = lines.compactMap(indentationMarkerRange)
        let range = NSRange(
            location: first.contentRange.location,
            length: NSMaxRange(last.contentRange) - first.contentRange.location
        )
        let contentStart = NSMaxRange(firstMarker)
        let contentRange = NSRange(
            location: contentStart,
            length: max(0, NSMaxRange(last.contentRange) - contentStart)
        )
        return makeNode(
            kind: .codeBlock(language: nil),
            range: range,
            contentRange: contentRange,
            markerRanges: markerRanges,
            sourceMap: sourceMap
        )
    }

    private static func indentationMarkerRange(in line: SourceLine) -> NSRange? {
        guard line.contentRange.length > 0 else { return nil }
        let fullRange = NSRange(location: 0, length: (line.text as NSString).length)
        if listItemRegex.firstMatch(in: line.text, options: [], range: fullRange) != nil ||
            taskListRegex.firstMatch(in: line.text, options: [], range: fullRange) != nil {
            return nil
        }
        if line.text.hasPrefix("\t") {
            return NSRange(location: line.contentRange.location, length: 1)
        }
        if line.text.hasPrefix("    ") {
            return NSRange(location: line.contentRange.location, length: 4)
        }
        return nil
    }

    private static func blockLatexNodes(
        in text: String,
        excluding codeNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        return blockLatexRegex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            guard !rangeOverlaps(full, codeNodes.map(\.range)) else { return nil }
            let content = match.range(at: 1)
            return makeNode(
                kind: .latexBlock,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
                ],
                sourceMap: sourceMap
            )
        }
    }

    private static func headingNode(
        from line: SourceLine,
        in text: String,
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let match = firstMatch(headingRegex, in: text, range: line.contentRange) else { return nil }
        let fullMatchRange = match.range(at: 0)
        let hashes = match.range(at: 1)
        let content = match.range(at: 2)
        let leadingWhitespaceLength = hashes.location - fullMatchRange.location
        let range = NSRange(location: hashes.location, length: fullMatchRange.length - leadingWhitespaceLength)
        var markerRanges = [hashes]
        let hashEnd = NSMaxRange(hashes)
        let nsText = text as NSString
        if hashEnd < nsText.length,
           nsText.substring(with: NSRange(location: hashEnd, length: 1)) == " " {
            markerRanges.append(NSRange(location: hashEnd, length: 1))
        }
        return makeNode(
            kind: .heading(level: hashes.length),
            range: range,
            contentRange: content,
            markerRanges: markerRanges,
            children: inlineChildNodes(containedIn: content, from: inlineNodes),
            sourceMap: sourceMap
        )
    }

    private static func thematicBreakNode(
        from line: SourceLine,
        in text: String,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard line.contentRange.length > 0,
              firstMatch(horizontalRuleRegex, in: text, range: line.contentRange) != nil else {
            return nil
        }
        return makeNode(
            kind: .thematicBreak,
            range: line.contentRange,
            contentRange: NSRange(location: line.contentRange.location, length: 0),
            markerRanges: [line.contentRange],
            sourceMap: sourceMap
        )
    }

    private static func blockQuoteNode(
        from line: SourceLine,
        in text: String,
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let match = firstMatch(blockQuoteRegex, in: text, range: line.contentRange) else { return nil }
        let full = match.range(at: 0)
        let content = match.range(at: 3)
        let marker = NSRange(location: full.location, length: max(0, content.location - full.location))
        guard marker.length > 0 else { return nil }
        let level = (text as NSString).substring(with: marker).reduce(0) { partial, character in
            character == ">" ? partial + 1 : partial
        }
        return makeNode(
            kind: .blockQuote(level: max(level, 1)),
            range: full,
            contentRange: content,
            markerRanges: [marker],
            children: inlineChildNodes(containedIn: content, from: inlineNodes),
            sourceMap: sourceMap
        )
    }

    private static func footnoteDefinitionNode(
        from line: SourceLine,
        in text: String,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let match = firstMatch(footnoteDefinitionRegex, in: text, range: line.contentRange) else { return nil }
        let full = match.range(at: 0)
        let idRange = match.range(at: 1)
        let contentRange = match.range(at: 2)
        let labelRange = NSRange(location: full.location, length: max(0, contentRange.location - full.location))
        let id = (text as NSString).substring(with: idRange)
        return makeNode(
            kind: .footnoteDefinition(id: id),
            range: full,
            contentRange: contentRange,
            markerRanges: [labelRange],
            sourceMap: sourceMap
        )
    }

    private static func linkReferenceDefinitionNode(
        from line: SourceLine,
        in text: String,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard let match = firstMatch(linkReferenceDefinitionRegex, in: text, range: line.contentRange) else { return nil }
        let idRange = match.range(at: 1)
        let nsText = text as NSString
        guard idRange.location >= 0,
              NSMaxRange(idRange) <= nsText.length,
              !nsText.substring(with: idRange).hasPrefix("^") else {
            return nil
        }
        return makeNode(
            kind: .linkReferenceDefinition(id: nsText.substring(with: idRange)),
            range: match.range(at: 0),
            contentRange: match.range(at: 2),
            markerRanges: [idRange],
            sourceMap: sourceMap
        )
    }

    private static func listRunEnd(
        startingAt startIndex: Int,
        lines: [SourceLine],
        occupiedRanges: [NSRange]
    ) -> Int? {
        guard listItemSyntax(from: lines[startIndex]) != nil else { return nil }
        var end = startIndex + 1
        while end < lines.count {
            if rangeOverlaps(lines[end].contentRange, occupiedRanges) { break }
            guard listItemSyntax(from: lines[end]) != nil else { break }
            let gap = lines[(end - 1)].fullRange.location + lines[(end - 1)].fullRange.length..<lines[end].contentRange.location
            if gap.lowerBound < gap.upperBound {
                // Source lines are adjacent in the common case; any non-whitespace gap ends the list run.
                // Empty lines end up as non-list lines and break above.
            }
            end += 1
        }
        return end
    }

    private static func listNode(
        from lines: [SourceLine],
        in text: String,
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let items = lines.compactMap(listItemSyntax(from:))
        guard !items.isEmpty, let firstItem = items.first, let lastItem = items.last else { return nil }
        let children = items.map { item in
            makeNode(
                kind: .listItem(
                    marker: item.marker,
                    orderedNumber: item.orderedNumber,
                    indentLevel: item.indentLevel,
                    checked: item.checked
                ),
                range: item.range,
                contentRange: item.contentRange,
                markerRanges: item.markerRanges,
                children: inlineChildNodes(containedIn: item.contentRange, from: inlineNodes),
                sourceMap: sourceMap
            )
        }
        let range = NSRange(
            location: firstItem.range.location,
            length: NSMaxRange(lastItem.range) - firstItem.range.location
        )
        let kind: MarkdownMarkupKind = firstItem.orderedNumber.map {
            .orderedList(startIndex: $0, indentLevel: firstItem.indentLevel)
        } ?? .unorderedList(indentLevel: firstItem.indentLevel)
        return makeNode(kind: kind, range: range, children: children, sourceMap: sourceMap)
    }

    private static func listItemSyntax(from line: SourceLine) -> ListItemSyntax? {
        let fullRange = NSRange(location: 0, length: (line.text as NSString).length)
        let localText = line.text as NSString
        guard horizontalRuleRegex.firstMatch(in: line.text, options: [], range: fullRange) == nil else {
            return nil
        }

        if let match = taskListRegex.firstMatch(in: line.text, options: [], range: fullRange) {
            let tokenRange = line.contentRange
            let localMarker = match.range(at: 2)
            let localCheckbox = match.range(at: 4)
            let markerRange = NSRange(location: line.contentRange.location + localMarker.location, length: localMarker.length)
            let checkboxRange = NSRange(location: line.contentRange.location + localCheckbox.location, length: localCheckbox.length)
            var contentStart = NSMaxRange(checkboxRange)
            let nsText = line.text as NSString
            while contentStart < NSMaxRange(tokenRange),
                  isHorizontalWhitespace(nsText.character(at: contentStart - line.contentRange.location)) {
                contentStart += 1
            }
            let marker = localText.substring(with: localMarker).trimmingCharacters(in: .whitespaces)
            return ListItemSyntax(
                range: tokenRange,
                contentRange: NSRange(location: contentStart, length: max(0, NSMaxRange(tokenRange) - contentStart)),
                marker: marker,
                markerRanges: [markerRange, checkboxRange],
                orderedNumber: marker.hasSuffix(".") ? Int(marker.dropLast()) : nil,
                indentLevel: MarkdownListRules.indentLevel(from: localText.substring(with: match.range(at: 1))),
                checked: localText.substring(with: localCheckbox).range(of: "[x]", options: [.caseInsensitive]) != nil
            )
        }

        guard let match = listItemRegex.firstMatch(in: line.text, options: [], range: fullRange) else { return nil }
        let localMarker = match.range(at: 2)
        let markerRange = NSRange(location: line.contentRange.location + localMarker.location, length: localMarker.length)
        var contentStart = line.contentRange.location + NSMaxRange(match.range(at: 3))
        while contentStart < NSMaxRange(line.contentRange),
              isHorizontalWhitespace(localText.character(at: contentStart - line.contentRange.location)) {
            contentStart += 1
        }
        let markerSyntaxRange = NSRange(location: markerRange.location, length: max(0, contentStart - markerRange.location))
        let marker = localText.substring(with: localMarker).trimmingCharacters(in: .whitespaces)
        return ListItemSyntax(
            range: line.contentRange,
            contentRange: NSRange(location: contentStart, length: max(0, NSMaxRange(line.contentRange) - contentStart)),
            marker: marker,
            markerRanges: [markerSyntaxRange],
            orderedNumber: marker.hasSuffix(".") ? Int(marker.dropLast()) : nil,
            indentLevel: MarkdownListRules.indentLevel(from: localText.substring(with: match.range(at: 1))),
            checked: nil
        )
    }

    private static func tableNodes(
        in text: String,
        lines: [SourceLine],
        excludedNodes: [MarkdownMarkupNode],
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        guard lines.count >= 2 else { return [] }
        var nodes: [MarkdownMarkupNode] = []
        var index = 0
        while index + 1 < lines.count {
            let header = lines[index]
            let delimiter = lines[index + 1]
            guard !rangeOverlaps(header.contentRange, excludedNodes.map(\.range)),
                  !rangeOverlaps(delimiter.contentRange, excludedNodes.map(\.range)),
                  isPotentialTableHeader(header.text),
                  let alignments = tableAlignments(in: delimiter.text),
                  let headerCells = splitTableCells(header.text),
                  headerCells.count == alignments.count else {
                index += 1
                continue
            }

            var lastLine = index + 1
            var cursor = index + 2
            while cursor < lines.count {
                let line = lines[cursor]
                guard !rangeOverlaps(line.contentRange, excludedNodes.map(\.range)),
                      isPotentialTableBody(line.text) else {
                    break
                }
                lastLine = cursor
                cursor += 1
            }

            let tableRange = NSRange(
                location: header.contentRange.location,
                length: NSMaxRange(lines[lastLine].contentRange) - header.contentRange.location
            )
            let columns = alignments.enumerated().map { index, alignment in
                MarkdownTableColumn(index: index, alignment: alignment)
            }
            let rowRanges = [header.contentRange] + lines[(index + 2)...lastLine].map(\.contentRange)
            let rows = rowRanges.enumerated().compactMap { rowIndex, range in
                tableRowNode(
                    rowIndex: rowIndex,
                    range: range,
                    columns: columns,
                    inlineNodes: inlineNodes,
                    nsText: nsText,
                    sourceMap: sourceMap
                )
            }
            let head = makeNode(
                kind: .tableHead,
                range: header.contentRange,
                children: rows.first.map { [$0] } ?? [],
                sourceMap: sourceMap
            )
            let bodyRows = Array(rows.dropFirst())
            let bodyRange = bodyRows.reduce(NSRange(location: NSMaxRange(delimiter.contentRange), length: 0)) { partial, row in
                if partial.length == 0 {
                    return row.range
                }
                let start = min(partial.location, row.range.location)
                let end = max(NSMaxRange(partial), NSMaxRange(row.range))
                return NSRange(location: start, length: end - start)
            }
            let body = makeNode(kind: .tableBody, range: bodyRange, children: bodyRows, sourceMap: sourceMap)
            nodes.append(makeNode(
                kind: .table(columns: columns),
                range: tableRange,
                contentRange: tableRange,
                markerRanges: [delimiter.contentRange],
                children: [head, body],
                sourceMap: sourceMap
            ))
            index = lastLine + 1
        }
        return nodes
    }

    private static func tableRowNode(
        rowIndex: Int,
        range: NSRange,
        columns: [MarkdownTableColumn],
        inlineNodes: [MarkdownMarkupNode],
        nsText: NSString,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let cells = normalizedTableCells(
            tableCells(in: range, rowIndex: rowIndex, in: nsText),
            rowIndex: rowIndex,
            rowRange: range,
            columnCount: columns.count
        ).map { cell in
            let alignment = columns.first { $0.index == cell.columnIndex }?.alignment ?? .none
            return makeNode(
                kind: .tableCell(row: cell.rowIndex, column: cell.columnIndex, alignment: alignment),
                range: cell.range,
                contentRange: cell.contentRange,
                children: inlineChildNodes(containedIn: cell.contentRange, from: inlineNodes),
                sourceMap: sourceMap
            )
        }
        return makeNode(kind: .tableRow(index: rowIndex), range: range, children: cells, sourceMap: sourceMap)
    }

    private static func inlineNodes(
        in text: String,
        excluding blockNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let excludedRanges = blockNodes.map(\.range)
        var nodes: [MarkdownMarkupNode] = []

        nodes.append(contentsOf: emphasisNodes(in: text, sourceMap: sourceMap))
        nodes.append(contentsOf: strikethroughRegex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard content.length > 0,
                  !nsText.substring(with: content).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return makeNode(
                kind: .strikethrough,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
                ],
                sourceMap: sourceMap
            )
        })

        var imageEmbedRanges: [NSRange] = []
        for match in imageEmbedRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            imageEmbedRanges.append(full)
            nodes.append(makeNode(
                kind: .imageEmbed,
                range: full,
                contentRange: match.range(at: 1),
                markerRanges: [
                    NSRange(location: full.location, length: 3),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
                ],
                sourceMap: sourceMap
            ))
        }

        var markdownImageRanges: [NSRange] = []
        for match in markdownImageInlineRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let alt = match.range(at: 1)
            let destination = match.range(at: 2)
            guard full.length > 0, destination.location != NSNotFound else { continue }
            nodes.append(makeNode(
                kind: .image,
                range: full,
                contentRange: alt,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(alt), length: 1),
                    NSRange(location: destination.location - 1, length: 1),
                    NSRange(location: NSMaxRange(destination), length: 1)
                ],
                sourceMap: sourceMap
            ))
            markdownImageRanges.append(full)
        }
        for match in markdownImageReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let alt = match.range(at: 1)
            let label = match.range(at: 2)
            guard full.length > 0,
                  label.location != NSNotFound,
                  !rangeOverlaps(full, markdownImageRanges) else {
                continue
            }
            nodes.append(makeNode(
                kind: .image,
                range: full,
                contentRange: alt,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(alt), length: 1),
                    NSRange(location: label.location - 1, length: 1),
                    NSRange(location: NSMaxRange(label), length: 1)
                ],
                sourceMap: sourceMap
            ))
            markdownImageRanges.append(full)
        }

        for match in wikiLinkRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard !rangeOverlaps(full, imageEmbedRanges) else { continue }
            nodes.append(makeNode(
                kind: .wikiLink,
                range: full,
                contentRange: match.range(at: 1),
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in markdownLinkRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range
            guard !rangeOverlaps(full, markdownImageRanges) else { continue }
            let textRange = match.range(at: 1)
            let urlRange = match.range(at: 2)
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: textRange,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(textRange), length: 1),
                    NSRange(location: urlRange.location - 1, length: 1),
                    NSRange(location: NSMaxRange(urlRange), length: 1)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in inlineCodeRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            nodes.append(makeNode(
                kind: .inlineCode,
                range: full,
                contentRange: match.range(at: 1),
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in inlineLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard !rangeOverlaps(full, excludedRanges),
                  isInlineMathContent(nsText.substring(with: content)) else {
                continue
            }
            nodes.append(makeNode(
                kind: .latexInline,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in footnoteReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            nodes.append(makeNode(
                kind: .footnoteReference(id: nsText.substring(with: match.range(at: 1))),
                range: full,
                contentRange: match.range(at: 1),
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            ))
        }

        return nodes
            .filter { !rangeOverlaps($0.range, excludedRanges) || $0.kind == .inlineCode }
            .sorted(by: sourceOrder)
    }

    private static func paragraphNodes(
        in text: String,
        nsText: NSString,
        inlineNodes: [MarkdownMarkupNode],
        coveredRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let eligible = inlineNodes
            .filter { !rangeOverlaps($0.range, coveredRanges) }
            .sorted(by: sourceOrder)

        var nodesByParagraph: [String: [MarkdownMarkupNode]] = [:]
        var paragraphRanges: [String: NSRange] = [:]
        for node in eligible {
            let paragraphRange = contentRangeExcludingLineEnding(nsText.paragraphRange(for: node.range), in: nsText)
            guard paragraphRange.length > 0 else { continue }
            let key = rangeKey(paragraphRange)
            nodesByParagraph[key, default: []].append(node)
            paragraphRanges[key] = paragraphRange
        }

        for line in sourceLines(in: nsText) {
            guard line.contentRange.length > 0,
                  !rangeOverlaps(line.contentRange, coveredRanges) else {
                continue
            }
            let key = rangeKey(line.contentRange)
            if paragraphRanges[key] == nil {
                paragraphRanges[key] = line.contentRange
            }
        }

        return paragraphRanges.values
            .sorted { $0.location < $1.location }
            .map { range in
                makeNode(
                    kind: .paragraph,
                    range: range,
                    contentRange: range,
                    children: nodesByParagraph[rangeKey(range)] ?? [],
                    sourceMap: sourceMap
                )
            }
    }

    private static func inlineChildNodes(
        containedIn range: NSRange,
        from nodes: [MarkdownMarkupNode]
    ) -> [MarkdownMarkupNode] {
        nodes
            .filter { contains($0.range, in: range) }
            .sorted(by: sourceOrder)
    }

    private static func sourceLines(in nsText: NSString) -> [SourceLine] {
        var lines: [SourceLine] = []
        var cursor = 0
        while cursor < nsText.length {
            let fullRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let contentRange = contentRangeExcludingLineEnding(fullRange, in: nsText)
            let lineText = contentRange.length > 0 ? nsText.substring(with: contentRange) : ""
            lines.append(SourceLine(fullRange: fullRange, contentRange: contentRange, text: lineText))
            let next = NSMaxRange(fullRange)
            if next <= cursor { break }
            cursor = next
        }
        if lines.isEmpty {
            lines.append(SourceLine(
                fullRange: NSRange(location: 0, length: 0),
                contentRange: NSRange(location: 0, length: 0),
                text: ""
            ))
        }
        return lines
    }

    private static func tableCells(in lineRange: NSRange, rowIndex: Int, in nsText: NSString) -> [MarkdownTableCell] {
        guard lineRange.location >= 0,
              NSMaxRange(lineRange) <= nsText.length,
              lineRange.length > 0 else { return [] }

        var firstContentLocation = lineRange.location
        var lastContentLocation = NSMaxRange(lineRange) - 1
        while firstContentLocation <= lastContentLocation,
              isHorizontalWhitespace(nsText.character(at: firstContentLocation)) {
            firstContentLocation += 1
        }
        while lastContentLocation >= firstContentLocation,
              isHorizontalWhitespace(nsText.character(at: lastContentLocation)) {
            lastContentLocation -= 1
        }
        guard firstContentLocation <= lastContentLocation else { return [] }

        let hasLeadingPipe = nsText.character(at: firstContentLocation) == 124
        let hasTrailingPipe = nsText.character(at: lastContentLocation) == 124
        let cellStart = hasLeadingPipe ? firstContentLocation + 1 : lineRange.location
        let cellEnd = hasTrailingPipe ? lastContentLocation : NSMaxRange(lineRange)
        guard cellStart <= cellEnd else { return [] }

        var separatorLocations: [Int] = []
        if cellStart < cellEnd {
            for location in cellStart..<cellEnd where nsText.character(at: location) == 124 {
                separatorLocations.append(location)
            }
        }

        var cells: [MarkdownTableCell] = []
        var start = cellStart
        for separator in separatorLocations {
            cells.append(tableCell(rowIndex: rowIndex, columnIndex: cells.count, start: start, end: separator, in: nsText))
            start = separator + 1
        }
        cells.append(tableCell(rowIndex: rowIndex, columnIndex: cells.count, start: start, end: cellEnd, in: nsText))
        return cells
    }

    private static func normalizedTableCells(
        _ cells: [MarkdownTableCell],
        rowIndex: Int,
        rowRange: NSRange,
        columnCount: Int
    ) -> [MarkdownTableCell] {
        guard columnCount > 0 else { return [] }
        var normalized = Array(cells.prefix(columnCount))
        if normalized.count < columnCount {
            let insertionLocation = NSMaxRange(rowRange)
            for column in normalized.count..<columnCount {
                normalized.append(MarkdownTableCell(
                    rowIndex: rowIndex,
                    columnIndex: column,
                    range: NSRange(location: insertionLocation, length: 0),
                    contentRange: NSRange(location: insertionLocation, length: 0)
                ))
            }
        }
        return normalized
    }

    private static func tableCell(
        rowIndex: Int,
        columnIndex: Int,
        start: Int,
        end: Int,
        in nsText: NSString
    ) -> MarkdownTableCell {
        var contentStart = start
        var contentEnd = max(start, end)
        while contentStart < contentEnd,
              isHorizontalWhitespace(nsText.character(at: contentStart)) {
            contentStart += 1
        }
        while contentEnd > contentStart,
              isHorizontalWhitespace(nsText.character(at: contentEnd - 1)) {
            contentEnd -= 1
        }
        return MarkdownTableCell(
            rowIndex: rowIndex,
            columnIndex: columnIndex,
            range: NSRange(location: start, length: max(0, end - start)),
            contentRange: NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
        )
    }

    private static func isPotentialTableHeader(_ line: String) -> Bool {
        guard let cells = splitTableCells(line), cells.count >= 2 else { return false }
        return cells.contains { !$0.isEmpty }
    }

    private static func isPotentialTableBody(_ line: String) -> Bool {
        guard let cells = splitTableCells(line), !cells.isEmpty else { return false }
        return true
    }

    private static func tableAlignments(in line: String) -> [MarkdownTableAlignment]? {
        guard let cells = splitTableCells(line), cells.count >= 2 else { return nil }
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            let trimmed = cell.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isDelimiterCell(trimmed) else { return nil }
            let left = trimmed.hasPrefix(":")
            let right = trimmed.hasSuffix(":")
            if left && right {
                alignments.append(.center)
            } else if right {
                alignments.append(.right)
            } else if left {
                alignments.append(.left)
            } else {
                alignments.append(.none)
            }
        }
        return alignments
    }

    private static func splitTableCells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("|") else { return nil }
        var body = trimmed
        if body.hasPrefix("|") {
            body.removeFirst()
        }
        if body.hasSuffix("|") {
            body.removeLast()
        }
        return body
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func isDelimiterCell(_ cell: String) -> Bool {
        var hyphenCount = 0
        for (index, character) in cell.enumerated() {
            if character == "-" {
                hyphenCount += 1
                continue
            }
            if character == ":" && (index == 0 || index == cell.count - 1) {
                continue
            }
            return false
        }
        return hyphenCount >= 3
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String, range: NSRange) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, options: [], range: range)
    }

    private static func isMermaidLanguage(_ language: String?) -> Bool {
        guard let language else { return false }
        let normalized = language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized == "mermaid" || normalized == "mmd"
    }

    private static func isInlineMathContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let currencyPattern = #"^[+-]?(\d{1,3}(?:,\d{3})*|\d+)(?:\.\d+)?$"#
        if trimmed.range(of: currencyPattern, options: .regularExpression) != nil {
            return false
        }

        let mathyPattern = #"[\\\^\_\{\}=+\-*/<>]"#
        let mathyRegex = try? NSRegularExpression(pattern: mathyPattern, options: [])
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        let mathyMatches = mathyRegex?.numberOfMatches(in: trimmed, options: [], range: range) ?? 0
        if mathyMatches == 0 {
            if trimmed.count <= 3 {
                return trimmed.range(of: #"^[A-Za-z]{1,3}$"#, options: .regularExpression) != nil
            }
            return false
        }

        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
        if mathyMatches >= 3 {
            if tokens.count > 120 { return false }
        } else if mathyMatches == 2 {
            if tokens.count > 40 { return false }
        } else if tokens.count > 6 {
            return false
        }

        return true
    }

    private static func contains(_ child: NSRange, in parent: NSRange) -> Bool {
        child.location >= parent.location && NSMaxRange(child) <= NSMaxRange(parent)
    }

    private static func rangeOverlaps(_ range: NSRange, _ ranges: [NSRange]) -> Bool {
        ranges.contains { NSIntersectionRange($0, range).length > 0 }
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

    private static func isHorizontalWhitespace(_ value: unichar) -> Bool {
        value == 32 || value == 9
    }

    private static func rangeKey(_ range: NSRange) -> String {
        "\(range.location):\(range.length)"
    }

    private static func sourceOrder(_ lhs: MarkdownMarkupNode, _ rhs: MarkdownMarkupNode) -> Bool {
        lhs.range.location == rhs.range.location
            ? lhs.range.length > rhs.range.length
            : lhs.range.location < rhs.range.location
    }

    private static func makeNode(
        kind: MarkdownMarkupKind,
        range: NSRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        children: [MarkdownMarkupNode] = [],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode {
        MarkdownMarkupNode(
            kind: kind,
            range: range,
            sourceRange: sourceMap.sourceRange(for: range),
            contentRange: contentRange,
            markerRanges: markerRanges,
            tokenIndex: nil,
            children: children
        )
    }
}

private extension MarkdownASTParser {
    struct DelimiterRun {
        let originalStart: Int
        let originalLength: Int
        let marker: unichar
        var leftEdge: Int
        var rightEdge: Int
        let openable: Bool
        let closeable: Bool
        let lineIndex: Int

        var remaining: Int { rightEdge - leftEdge }
    }

    static func emphasisNodes(in text: String, sourceMap: MarkdownSourceMap) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let length = nsText.length
        guard length > 0 else { return [] }

        let runs = collectDelimiterRuns(in: nsText, length: length)
        guard !runs.isEmpty else { return [] }

        var workingRuns = runs
        var stack: [Int] = []
        var nodes: [MarkdownMarkupNode] = []

        for closerIndex in workingRuns.indices {
            if workingRuns[closerIndex].closeable {
                closeEmphasis(
                    closerIndex: closerIndex,
                    runs: &workingRuns,
                    stack: &stack,
                    nodes: &nodes,
                    sourceMap: sourceMap
                )
            }
            if workingRuns[closerIndex].openable && workingRuns[closerIndex].remaining > 0 {
                stack.append(closerIndex)
            }
        }

        return nodes
    }

    static func collectDelimiterRuns(in nsText: NSString, length: Int) -> [DelimiterRun] {
        var result: [DelimiterRun] = []
        var lineIndex = 0
        var index = 0
        while index < length {
            let character = nsText.character(at: index)
            if character == 0x0A {
                lineIndex += 1
                index += 1
                continue
            }
            if character != 0x2A && character != 0x5F {
                index += 1
                continue
            }
            var end = index
            while end < length, nsText.character(at: end) == character {
                end += 1
            }

            let beforeIndex = index - 1
            let afterIndex = end
            let beforeWhitespace = isWhitespaceOrBoundary(at: beforeIndex, in: nsText, length: length)
            let beforePunctuation = isAsciiPunctuation(at: beforeIndex, in: nsText, length: length)
            let afterWhitespace = isWhitespaceOrBoundary(at: afterIndex, in: nsText, length: length)
            let afterPunctuation = isAsciiPunctuation(at: afterIndex, in: nsText, length: length)
            let leftFlanking = !afterWhitespace && (!afterPunctuation || beforeWhitespace || beforePunctuation)
            let rightFlanking = !beforeWhitespace && (!beforePunctuation || afterWhitespace || afterPunctuation)
            let openable: Bool
            let closeable: Bool
            if character == 0x5F {
                openable = leftFlanking && (!rightFlanking || beforePunctuation)
                closeable = rightFlanking && (!leftFlanking || afterPunctuation)
            } else {
                openable = leftFlanking
                closeable = rightFlanking
            }

            result.append(DelimiterRun(
                originalStart: index,
                originalLength: end - index,
                marker: character,
                leftEdge: index,
                rightEdge: end,
                openable: openable,
                closeable: closeable,
                lineIndex: lineIndex
            ))
            index = end
        }
        return result
    }

    static func closeEmphasis(
        closerIndex: Int,
        runs: inout [DelimiterRun],
        stack: inout [Int],
        nodes: inout [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) {
        var stackPointer = stack.count - 1
        while stackPointer >= 0 && runs[closerIndex].remaining > 0 {
            let openerIndex = stack[stackPointer]
            if runs[openerIndex].marker != runs[closerIndex].marker {
                stackPointer -= 1
                continue
            }
            if runs[openerIndex].lineIndex != runs[closerIndex].lineIndex {
                stack.remove(at: stackPointer)
                stackPointer -= 1
                continue
            }

            let available = min(runs[openerIndex].remaining, runs[closerIndex].remaining)
            if available == 0 {
                stack.remove(at: stackPointer)
                stackPointer -= 1
                continue
            }

            let openerCanBoth = runs[openerIndex].openable && runs[openerIndex].closeable
            let closerCanBoth = runs[closerIndex].openable && runs[closerIndex].closeable
            if openerCanBoth || closerCanBoth {
                let sum = runs[openerIndex].originalLength + runs[closerIndex].originalLength
                let bothMod3 = runs[openerIndex].originalLength % 3 == 0
                    && runs[closerIndex].originalLength % 3 == 0
                if sum % 3 == 0 && !bothMod3 {
                    stackPointer -= 1
                    continue
                }
            }

            let markerLength = available >= 3 ? 3 : (available >= 2 ? 2 : 1)
            let openerMarkerStart = runs[openerIndex].rightEdge - markerLength
            let closerMarkerStart = runs[closerIndex].leftEdge
            let fullStart = openerMarkerStart
            let fullEnd = closerMarkerStart + markerLength
            let contentStart = openerMarkerStart + markerLength
            let contentEnd = closerMarkerStart

            let kind: MarkdownMarkupKind
            switch markerLength {
            case 3:
                kind = .strongEmphasis
            case 2:
                kind = .strong
            default:
                kind = .emphasis
            }

            nodes.append(makeNode(
                kind: kind,
                range: NSRange(location: fullStart, length: fullEnd - fullStart),
                contentRange: NSRange(location: contentStart, length: contentEnd - contentStart),
                markerRanges: [
                    NSRange(location: openerMarkerStart, length: markerLength),
                    NSRange(location: closerMarkerStart, length: markerLength)
                ],
                sourceMap: sourceMap
            ))

            runs[openerIndex].rightEdge -= markerLength
            runs[closerIndex].leftEdge += markerLength
            if runs[openerIndex].remaining == 0 {
                stack.remove(at: stackPointer)
            }
            stackPointer -= 1
        }
    }

    static func isWhitespaceOrBoundary(at index: Int, in nsText: NSString, length: Int) -> Bool {
        guard index >= 0 && index < length else { return true }
        let character = nsText.character(at: index)
        return character == 0x20 || character == 0x09 || character == 0x0A || character == 0x0D
    }

    static func isAsciiPunctuation(at index: Int, in nsText: NSString, length: Int) -> Bool {
        guard index >= 0 && index < length else { return false }
        let character = nsText.character(at: index)
        return (character >= 0x21 && character <= 0x2F)
            || (character >= 0x3A && character <= 0x40)
            || (character >= 0x5B && character <= 0x60)
            || (character >= 0x7B && character <= 0x7E)
    }
}
