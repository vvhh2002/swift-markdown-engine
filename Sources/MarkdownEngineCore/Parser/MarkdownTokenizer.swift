//
//  MarkdownTokenizer.swift
//  MarkdownEngineCore
//
//  Deprecated token facade backed by the AST parser.
//

import Foundation

public enum MarkdownTokenizer {
    public static func parseTokens(
        in text: String,
        configuration: MarkdownCoreConfiguration = .default
    ) -> [MarkdownToken] {
        MarkdownParsedDocument.parse(text, configuration: configuration).tokens
    }

    public static func parseEmphasisTokens(
        in text: String,
        configuration: MarkdownCoreConfiguration = .default
    ) -> [MarkdownToken] {
        parseTokens(in: text, configuration: configuration).filter {
            $0.kind == .italic || $0.kind == .bold || $0.kind == .boldItalic
        }
    }

    public static func extractLanguage(from token: MarkdownToken, in text: String) -> String? {
        guard token.kind.isFencedCodeBlock || token.kind == .blockLatex,
              let openingMarker = token.markerRanges.first,
              openingMarker.length > 4 else { return nil }

        let nsText = text as NSString
        let languageRange = NSRange(location: openingMarker.location + 3, length: openingMarker.length - 4)
        guard languageRange.location >= 0,
              NSMaxRange(languageRange) <= nsText.length else {
            return nil
        }

        let language = nsText.substring(with: languageRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return language.isEmpty ? nil : language
    }

    public static func mermaidDiagramRequest(from token: MarkdownToken, in text: String) -> MermaidDiagramRequest? {
        guard token.kind == .mermaidBlock else { return nil }
        let nsText = text as NSString
        guard token.contentRange.location >= 0,
              NSMaxRange(token.contentRange) <= nsText.length else { return nil }
        let source = nsText.substring(with: token.contentRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        return MermaidDiagramRequest(source: source, language: extractLanguage(from: token, in: text) ?? "mermaid")
    }

    public static func isMermaidLanguage(_ language: String?) -> Bool {
        guard let language else { return false }
        let normalized = language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return ["mermaid", "mmd", "flow", "sequence", "seq"].contains(normalized)
    }

    public static func blockQuoteLevel(from token: MarkdownToken, in text: String) -> Int? {
        guard token.kind == .blockQuote,
              let markerRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard isValid(markerRange, in: nsText) else { return nil }
        let markers = nsText.substring(with: markerRange)
        let level = markers.reduce(0) { $1 == ">" ? $0 + 1 : $0 }
        return max(level, 1)
    }

    public static func markdownImageRequest(
        from token: MarkdownToken,
        in text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil
    ) -> MarkdownImageRequest? {
        let markup = MarkdownDocumentQuery.document(
            text: text,
            tokens: precomputedTokens,
            document: precomputedDocument,
            syntaxExtensions: precomputedDocument?.syntaxExtensions ?? .default
        ).markup
        guard let node = markup.descendants(includingSelf: true).first(where: {
            ($0.kind == .image || $0.kind == .htmlImage) && $0.range == token.range
        }) else {
            return nil
        }
        return node.markdownImageRequest(in: text, markup: markup)
    }

    public static func linkReferenceDefinition(
        from token: MarkdownToken,
        in text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil
    ) -> MarkdownLinkReferenceDefinition? {
        let markup = MarkdownDocumentQuery.document(
            text: text,
            tokens: precomputedTokens,
            document: precomputedDocument,
            syntaxExtensions: precomputedDocument?.syntaxExtensions ?? .default
        ).markup
        return markup.descendants(includingSelf: true).first {
            if case .linkReferenceDefinition = $0.kind {
                return $0.range == token.range
            }
            return false
        }?.linkReferenceDefinition(in: text)
    }

    public static func taskListItem(from token: MarkdownToken, in text: String) -> MarkdownTaskListItem? {
        guard token.kind == .taskListItem,
              let checkboxRange = token.markerRanges.last else { return nil }
        let nsText = text as NSString
        guard isValid(token.range, in: nsText),
              isValid(checkboxRange, in: nsText) else { return nil }
        let linePrefix = nsText.substring(with: NSRange(
            location: token.range.location,
            length: max(0, checkboxRange.location - token.range.location)
        ))
        let leadingWhitespace = String(linePrefix.prefix { $0 == " " || $0 == "\t" })
        let checkbox = nsText.substring(with: checkboxRange)
        return MarkdownTaskListItem(
            range: token.range,
            checkboxRange: checkboxRange,
            contentRange: token.contentRange,
            checked: checkbox.range(of: "[x]", options: [.caseInsensitive]) != nil,
            indentLevel: MarkdownListRules.indentLevel(from: leadingWhitespace)
        )
    }

    public static func listItem(from token: MarkdownToken, in text: String) -> MarkdownListItem? {
        guard token.kind == .listItem,
              let markerRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard isValid(token.range, in: nsText),
              isValid(markerRange, in: nsText) else { return nil }

        let line = nsText.substring(with: token.range)
        let lineRange = NSRange(location: 0, length: (line as NSString).length)
        let leadingWhitespaceRange = MarkdownListRules.leadingWhitespaceRegex
            .firstMatch(in: line, range: lineRange)?
            .range ?? NSRange(location: 0, length: 0)
        let leadingWhitespace = (line as NSString).substring(with: leadingWhitespaceRange)
        let marker = nsText.substring(with: markerRange)
            .trimmingCharacters(in: .whitespaces)
        return MarkdownListItem(
            range: token.range,
            markerRange: markerRange,
            contentRange: token.contentRange,
            marker: marker,
            orderedNumber: marker.hasSuffix(".") ? Int(marker.dropLast()) : nil,
            indentLevel: MarkdownListRules.indentLevel(from: leadingWhitespace)
        )
    }

    public static func tableStructure(from token: MarkdownToken, in text: String) -> MarkdownTableStructure? {
        guard token.kind == .table,
              let delimiterRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard isValid(token.range, in: nsText),
              delimiterRange.location >= token.range.location,
              NSMaxRange(delimiterRange) <= NSMaxRange(token.range) else { return nil }

        let headerLineRange = nsText.lineRange(for: NSRange(location: token.range.location, length: 0))
        let headerRange = contentRangeExcludingLineEnding(headerLineRange, in: nsText)
        guard let alignments = tableAlignments(in: nsText.substring(with: delimiterRange)) else { return nil }
        let bodyRanges = bodyTableLineRanges(
            tokenRange: token.range,
            headerRange: headerRange,
            delimiterRange: delimiterRange,
            in: nsText
        )
        let rowRanges = [headerRange] + bodyRanges
        let rows = rowRanges.enumerated().map { index, range in
            MarkdownTableRow(
                index: index,
                range: range,
                cells: normalizedTableCells(
                    tableCells(in: range, rowIndex: index, in: nsText),
                    rowIndex: index,
                    rowRange: range,
                    columnCount: alignments.count
                )
            )
        }
        return MarkdownTableStructure(
            range: token.range,
            headerRange: headerRange,
            delimiterRange: delimiterRange,
            bodyRanges: bodyRanges,
            rows: rows,
            columns: alignments.enumerated().map { index, alignment in
                MarkdownTableColumn(index: index, alignment: alignment)
            }
        )
    }

    public static func footnote(from token: MarkdownToken, in text: String) -> MarkdownFootnote? {
        guard token.kind == .footnoteDefinition || token.kind == .footnoteReference else { return nil }
        let nsText = text as NSString
        guard isValid(token.contentRange, in: nsText) else { return nil }
        if token.kind == .footnoteDefinition,
           let labelRange = token.markerRanges.first,
           isValid(labelRange, in: nsText) {
            let label = nsText.substring(with: labelRange)
            guard let id = footnoteID(fromLabel: label) else { return nil }
            return MarkdownFootnote(id: id, labelRange: labelRange, contentRange: token.contentRange)
        }
        return MarkdownFootnote(
            id: nsText.substring(with: token.contentRange),
            labelRange: token.markerRanges.first ?? token.range,
            contentRange: token.contentRange
        )
    }

    private static func bodyTableLineRanges(
        tokenRange: NSRange,
        headerRange: NSRange,
        delimiterRange: NSRange,
        in nsText: NSString
    ) -> [NSRange] {
        var ranges: [NSRange] = []
        var cursor = NSMaxRange(delimiterRange)
        while cursor < NSMaxRange(tokenRange) {
            let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let contentRange = contentRangeExcludingLineEnding(lineRange, in: nsText)
            if contentRange.location > NSMaxRange(tokenRange) { break }
            if contentRange != headerRange && contentRange != delimiterRange && contentRange.length > 0 {
                ranges.append(contentRange)
            }
            let next = NSMaxRange(lineRange)
            if next <= cursor { break }
            cursor = next
        }
        return ranges
    }

    private static func tableCells(in lineRange: NSRange, rowIndex: Int, in nsText: NSString) -> [MarkdownTableCell] {
        guard isValid(lineRange, in: nsText), lineRange.length > 0 else { return [] }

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

    private static func footnoteID(fromLabel label: String) -> String? {
        guard let start = label.firstIndex(of: "^"),
              let end = label[start...].firstIndex(of: "]"),
              start < end else { return nil }
        let idStart = label.index(after: start)
        guard idStart < end else { return nil }
        return String(label[idStart..<end])
    }

    private static func isHorizontalWhitespace(_ value: unichar) -> Bool {
        value == 32 || value == 9
    }

    private static func isValid(_ range: NSRange, in text: NSString) -> Bool {
        range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= text.length
    }
}
