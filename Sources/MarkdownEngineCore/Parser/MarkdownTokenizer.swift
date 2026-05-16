//
//  MarkdownTokenizer.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Reads plain Markdown text and breaks it into recognizable parts like
// headings, links, lists, code blocks, and LaTeX.
import Foundation

// MARK: - Static Regexes
private extension MarkdownTokenizer {
    static let imageEmbedRegex = try! NSRegularExpression(
        pattern: "!\\[\\[([^\\]\\r\\n]*)\\]\\]"
    )
    static let wikiLinkRegex = try! NSRegularExpression(
        pattern: "\\[\\[([^\\|\\]\\r\\n]*)\\|?([^\\]\\r\\n]*)\\]\\]"
    )
    static let markdownImageInlineRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]\r\n]*)\]\(([^\r\n]*)\)"#
    )
    static let markdownImageReferenceRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]\r\n]*)\]\[([^\]\r\n]+)\]"#
    )
    static let markdownLinkRegex = try! NSRegularExpression(
        pattern: "\\[([^\\]\\r\\n]+)\\]\\(([^\\)\\r\\n]+)\\)"
    )
    static let headingRegex = try! NSRegularExpression(
        pattern: "^\\s*(#{1,6}) +(.*)$",
        options: [.anchorsMatchLines]
    )
    static let taskListRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+*•]|\d+\.)([ \t]+)(\[[ xX]\])(?=[ \t])"#,
        options: [.anchorsMatchLines]
    )
    static let listItemRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+*•]|\d+\.)([ \t]+)(.*)$"#,
        options: [.anchorsMatchLines]
    )
    static let footnoteDefinitionRegex = try! NSRegularExpression(
        pattern: #"^\[\^([^\]\r\n]+)\]:[ \t]*(.*)$"#,
        options: [.anchorsMatchLines]
    )
    static let footnoteReferenceRegex = try! NSRegularExpression(
        pattern: #"\[\^([^\]\r\n]+)\]"#
    )
    static let linkReferenceDefinitionRegex = try! NSRegularExpression(
        pattern: #"^\[([^\]\r\n]+)\]:[ \t]*(\S.*?)[ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    static let codeBlockRegex = try! NSRegularExpression(
        pattern: #"^```[ \t]*([A-Za-z0-9_+#.-]*?)[ \t]*\r?\n((?:(?!^```[^\r\n]*$)[\s\S])*?)^(```)[^\r\n]*$"#,
        options: [.anchorsMatchLines]
    )
    static let inlineCodeRegex = try! NSRegularExpression(
        pattern: "`([^`\\n]+)`",
        options: []
    )
    static let blockLatexRegex = try! NSRegularExpression(
        pattern: #"(?s)(?<!\$)\$\$(.+?)\$\$"#,
        options: []
    )
    static let inlineLatexRegex = try! NSRegularExpression(
        pattern: "(?<!\\$)\\$(?!\\$)([^$\\n]+?)\\$(?!\\$)",
        options: []
    )
}

// MARK: - Tokenizer
public enum MarkdownTokenizer {

    public static func parseTokens(in text: String) -> [MarkdownToken] {
        var tokens: [MarkdownToken] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        // Emphasis via stack parser.
        tokens.append(contentsOf: parseEmphasisTokens(in: text))

        // Image embeds ![[Name]] (must be parsed before wikiLinks)
        var imageEmbedRanges: [NSRange] = []
        for match in imageEmbedRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            let openMarker = NSRange(location: full.location, length: 3) // ![[
            let closeMarker = NSRange(location: full.location + full.length - 2, length: 2) // ]]
            tokens.append(MarkdownToken(kind: .imageEmbed,
                                        range: full,
                                        contentRange: content,
                                        markerRanges: [openMarker, closeMarker]))
            imageEmbedRanges.append(full)
        }

        // Standard Markdown images must be parsed before Markdown links, because
        // the link pattern would otherwise match the `[alt](url)` suffix.
        var markdownImageRanges: [NSRange] = []
        for match in markdownImageInlineRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let alt = match.range(at: 1)
            let destination = match.range(at: 2)
            guard full.length > 0, destination.location != NSNotFound else { continue }
            let bangOpen = NSRange(location: full.location, length: 2)
            let closeBracket = NSRange(location: NSMaxRange(alt), length: 1)
            let openParen = NSRange(location: destination.location - 1, length: 1)
            let closeParen = NSRange(location: NSMaxRange(destination), length: 1)
            tokens.append(MarkdownToken(
                kind: .image,
                range: full,
                contentRange: alt,
                markerRanges: [bangOpen, closeBracket, openParen, closeParen]
            ))
            markdownImageRanges.append(full)
        }
        for match in markdownImageReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let alt = match.range(at: 1)
            let label = match.range(at: 2)
            guard full.length > 0, label.location != NSNotFound else { continue }
            let overlapsInlineImage = markdownImageRanges.contains { NSIntersectionRange($0, full).length > 0 }
            if overlapsInlineImage { continue }
            let bangOpen = NSRange(location: full.location, length: 2)
            let closeAltBracket = NSRange(location: NSMaxRange(alt), length: 1)
            let openLabelBracket = NSRange(location: label.location - 1, length: 1)
            let closeLabelBracket = NSRange(location: NSMaxRange(label), length: 1)
            tokens.append(MarkdownToken(
                kind: .image,
                range: full,
                contentRange: alt,
                markerRanges: [bangOpen, closeAltBracket, openLabelBracket, closeLabelBracket]
            ))
            markdownImageRanges.append(full)
        }

        // Node links [[Name]]
        for match in wikiLinkRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            // Skip ranges already claimed by imageEmbed tokens
            let overlapsImage = imageEmbedRanges.contains { NSIntersectionRange($0, full).length > 0 }
            if overlapsImage { continue }
            let content = match.range(at: 1)
            let open = NSRange(location: full.location, length: 2)
            let close = NSRange(location: full.location + full.length - 2, length: 2)
            tokens.append(MarkdownToken(kind: .wikiLink,
                                        range: full,
                                        contentRange: content,
                                        markerRanges: [open, close]))
        }

        // Markdown links [Text](URL)
        for match in markdownLinkRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range
            let overlapsImage = markdownImageRanges.contains { NSIntersectionRange($0, full).length > 0 }
            if overlapsImage { continue }
            let textRange = match.range(at: 1)
            let urlRange = match.range(at: 2)
            let openBracket = NSRange(location: full.location, length: 1)
            let closeBracket = NSRange(location: textRange.location + textRange.length, length: 1)
            let openParen = NSRange(location: urlRange.location - 1, length: 1)
            let closeParen = NSRange(location: urlRange.location + urlRange.length, length: 1)
            tokens.append(MarkdownToken(kind: .link,
                                        range: full,
                                        contentRange: textRange,
                                        markerRanges: [openBracket, closeBracket, openParen, closeParen]))
        }

        // Headings #... up to ######
        for match in headingRegex.matches(in: text, options: [], range: fullRange) {
            let fullMatchRange = match.range(at: 0)
            let hashes = match.range(at: 1)
            let content = match.range(at: 2)
            let leadingWsLength = hashes.location - fullMatchRange.location
            let tokenRange = NSRange(location: hashes.location, length: fullMatchRange.length - leadingWsLength)
            var markerRanges = [hashes]
            let hashEnd = hashes.location + hashes.length
            if hashEnd < nsText.length {
                let spaceRange = NSRange(location: hashEnd, length: 1)
                if nsText.substring(with: spaceRange) == " " {
                    markerRanges.append(spaceRange)
                }
            }
            tokens.append(MarkdownToken(kind: .heading,
                                        range: tokenRange,
                                        contentRange: content,
                                        markerRanges: markerRanges))
        }

        // Fenced code blocks ```lang\n...\n```
        for match in codeBlockRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let contentRange = match.range(at: 2)
            let closingFence = match.range(at: 3)
            let tokenEnd = closingFence.location + closingFence.length
            let tokenRange = NSRange(location: full.location, length: tokenEnd - full.location)
            let openingLength = max(3, min(contentRange.location - tokenRange.location, tokenRange.length))
            let openingMarker = NSRange(location: tokenRange.location, length: openingLength)
            _ = contentRange.location + contentRange.length
            let closingMarker = closingFence
            
            let language = nsText.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let kind: MarkdownTokenKind = isMermaidLanguage(language) ? .mermaidBlock : .codeBlock

            tokens.append(MarkdownToken(kind: kind,
                                        range: tokenRange,
                                        contentRange: contentRange,
                                        markerRanges: [openingMarker, closingMarker]))
        }

        let fencedCodeTokens = tokens.filter { $0.kind.isFencedCodeBlock }
        appendHorizontalRuleTokens(in: text, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendStrikethroughTokens(in: text, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendBlockQuoteTokens(in: text, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendTaskListTokens(in: text, nsText: nsText, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendListItemTokens(in: text, nsText: nsText, fullRange: fullRange, codeTokens: fencedCodeTokens, existingTokens: tokens, to: &tokens)
        appendFootnoteDefinitionTokens(in: text, nsText: nsText, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendLinkReferenceDefinitionTokens(in: text, nsText: nsText, fullRange: fullRange, codeTokens: fencedCodeTokens, to: &tokens)
        appendTableTokens(nsText: nsText, codeTokens: fencedCodeTokens, to: &tokens)
        appendFootnoteReferenceTokens(in: text, fullRange: fullRange, codeTokens: fencedCodeTokens, existingTokens: tokens, to: &tokens)
        
        // Block LaTeX $$...$$ (multiline)
        for match in blockLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let inCode = tokens.contains { $0.kind.isFencedCodeBlock && NSIntersectionRange($0.range, full).length > 0 }
            if inCode { continue }
            
            let content = match.range(at: 1)
            let openMarker = NSRange(location: full.location, length: 2)
            let closeMarker = NSRange(location: full.location + full.length - 2, length: 2)
            tokens.append(MarkdownToken(kind: .blockLatex,
                                        range: full,
                                        contentRange: content,
                                        markerRanges: [openMarker, closeMarker]))
        }

        // Inline code `code`
        for match in inlineCodeRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            let openBacktick = NSRange(location: full.location, length: 1)
            let closeBacktick = NSRange(location: full.location + full.length - 1, length: 1)
            tokens.append(MarkdownToken(kind: .inlineCode,
                                        range: full,
                                        contentRange: content,
                                        markerRanges: [openBacktick, closeBacktick]))
        }

        // Inline LaTeX $formula$
        for match in inlineLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            let isInsideBlock = tokens.contains {
                ($0.kind.isFencedCodeBlock || $0.kind == .blockLatex) &&
                NSIntersectionRange($0.range, full).length > 0
            }
            if isInsideBlock { continue }
            let contentString = nsText.substring(with: content)
            if !isInlineMathContent(contentString) { continue }
            let openDollar = NSRange(location: full.location, length: 1)
            let closeDollar = NSRange(location: full.location + full.length - 1, length: 1)
            tokens.append(MarkdownToken(kind: .inlineLatex,
                                        range: full,
                                        contentRange: content,
                                        markerRanges: [openDollar, closeDollar]))
        }

        return tokens
    }

    // MARK: - Code Block Helpers

    public static func extractLanguage(from token: MarkdownToken, in text: String) -> String? {
        guard token.kind.isFencedCodeBlock,
              let openingMarker = token.markerRanges.first,
              openingMarker.length > 4 else { return nil }
        
        let nsText = text as NSString
        let langRange = NSRange(location: openingMarker.location + 3, length: openingMarker.length - 4)
        
        guard langRange.location + langRange.length <= nsText.length else { return nil }
        
        let langString = nsText.substring(with: langRange).trimmingCharacters(in: .whitespacesAndNewlines)
        return langString.isEmpty ? nil : langString
    }

    public static func mermaidDiagramRequest(from token: MarkdownToken, in text: String) -> MermaidDiagramRequest? {
        guard token.kind == .mermaidBlock else { return nil }
        let nsText = text as NSString
        guard token.contentRange.location >= 0,
              NSMaxRange(token.contentRange) <= nsText.length else { return nil }
        let source = nsText.substring(with: token.contentRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        return MermaidDiagramRequest(
            source: source,
            language: extractLanguage(from: token, in: text) ?? "mermaid"
        )
    }

    public static func isMermaidLanguage(_ language: String?) -> Bool {
        guard let language else { return false }
        let normalized = language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized == "mermaid" || normalized == "mmd"
    }

    public static func blockQuoteLevel(from token: MarkdownToken, in text: String) -> Int? {
        guard token.kind == .blockQuote,
              let markerRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard markerRange.location >= 0, NSMaxRange(markerRange) <= nsText.length else { return nil }
        let markers = nsText.substring(with: markerRange)
        let level = markers.reduce(0) { $1 == ">" ? $0 + 1 : $0 }
        return max(level, 1)
    }

    public static func markdownImageRequest(
        from token: MarkdownToken,
        in text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil
    ) -> MarkdownImageRequest? {
        guard token.kind == .image,
              token.contentRange.location >= 0 else { return nil }
        let nsText = text as NSString
        guard token.range.location >= 0,
              NSMaxRange(token.range) <= nsText.length,
              NSMaxRange(token.contentRange) <= nsText.length else { return nil }

        let raw = nsText.substring(with: token.range) as NSString
        let altText = nsText.substring(with: token.contentRange)

        let inlineRange = raw.range(of: #"\]\("#, options: .regularExpression)
        if inlineRange.location != NSNotFound {
            let destinationStart = inlineRange.location + inlineRange.length
            let destinationLength = raw.length - destinationStart - 1
            guard destinationLength >= 0 else { return nil }
            let rawDestination = raw.substring(with: NSRange(location: destinationStart, length: destinationLength))
            guard let destination = markdownDestinationAndTitle(from: rawDestination) else { return nil }
            return MarkdownImageRequest(
                altText: altText,
                source: destination.source,
                title: destination.title
            )
        }

        guard let referenceID = markdownImageReferenceID(fromRawImage: raw as String) else { return nil }
        let tokens = precomputedTokens ?? parseTokens(in: text)
        let definitions = markdownReferenceDefinitions(from: tokens, in: text)
        guard let definition = definitions[normalizedReferenceID(referenceID)] else { return nil }
        return MarkdownImageRequest(
            altText: altText,
            source: definition.destination,
            title: definition.title,
            referenceID: referenceID
        )
    }

    public static func linkReferenceDefinition(
        from token: MarkdownToken,
        in text: String
    ) -> MarkdownLinkReferenceDefinition? {
        guard token.kind == .linkReferenceDefinition,
              let idRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard idRange.location >= 0,
              NSMaxRange(idRange) <= nsText.length,
              token.contentRange.location >= 0,
              NSMaxRange(token.contentRange) <= nsText.length else { return nil }
        guard let destination = markdownDestinationAndTitle(from: nsText.substring(with: token.contentRange)) else {
            return nil
        }
        return MarkdownLinkReferenceDefinition(
            id: nsText.substring(with: idRange),
            destination: destination.source,
            title: destination.title
        )
    }

    private static func markdownReferenceDefinitions(
        from tokens: [MarkdownToken],
        in text: String
    ) -> [String: MarkdownLinkReferenceDefinition] {
        var definitions: [String: MarkdownLinkReferenceDefinition] = [:]
        for token in tokens where token.kind == .linkReferenceDefinition {
            guard let definition = linkReferenceDefinition(from: token, in: text) else { continue }
            let key = normalizedReferenceID(definition.id)
            if definitions[key] == nil {
                definitions[key] = definition
            }
        }
        return definitions
    }

    private static func markdownImageReferenceID(fromRawImage raw: String) -> String? {
        guard raw.hasPrefix("!["),
              raw.hasSuffix("]"),
              let separator = raw.range(of: "][", options: .backwards) else {
            return nil
        }
        let id = raw[separator.upperBound..<raw.index(before: raw.endIndex)]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    private static func markdownDestinationAndTitle(from raw: String) -> (source: String, title: String?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let source: String
        let remainder: String
        if trimmed.hasPrefix("<"), let close = trimmed.firstIndex(of: ">") {
            source = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            remainder = String(trimmed[trimmed.index(after: close)...])
        } else {
            let splitIndex = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" })
            if let splitIndex {
                source = String(trimmed[..<splitIndex])
                remainder = String(trimmed[splitIndex...])
            } else {
                source = trimmed
                remainder = ""
            }
        }

        let title = markdownOptionalTitle(from: remainder)
        return source.isEmpty ? nil : (source, title)
    }

    private static func markdownOptionalTitle(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let first = trimmed.first
        let last = trimmed.last
        let isQuoted = (first == "\"" && last == "\"")
            || (first == "'" && last == "'")
            || (first == "(" && last == ")")
        guard isQuoted else { return nil }
        return String(trimmed.dropFirst().dropLast())
    }

    private static func normalizedReferenceID(_ id: String) -> String {
        id.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()
    }

    // MARK: - GFM Helpers

    public static func taskListItem(from token: MarkdownToken, in text: String) -> MarkdownTaskListItem? {
        guard token.kind == .taskListItem,
              let checkboxRange = token.markerRanges.last else { return nil }
        let nsText = text as NSString
        guard token.range.location >= 0,
              NSMaxRange(token.range) <= nsText.length,
              checkboxRange.location >= 0,
              NSMaxRange(checkboxRange) <= nsText.length else { return nil }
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
        guard token.range.location >= 0,
              NSMaxRange(token.range) <= nsText.length,
              markerRange.location >= 0,
              NSMaxRange(markerRange) <= nsText.length else { return nil }

        let line = nsText.substring(with: token.range)
        let fullRange = NSRange(location: 0, length: (line as NSString).length)
        let leadingWhitespaceRange = MarkdownListRules.leadingWhitespaceRegex
            .firstMatch(in: line, range: fullRange)?
            .range ?? NSRange(location: 0, length: 0)
        let leadingWhitespace = (line as NSString).substring(with: leadingWhitespaceRange)
        let marker = nsText.substring(with: markerRange)
            .trimmingCharacters(in: .whitespaces)
        let orderedNumber: Int?
        if marker.hasSuffix(".") {
            orderedNumber = Int(marker.dropLast())
        } else {
            orderedNumber = nil
        }
        return MarkdownListItem(
            range: token.range,
            markerRange: markerRange,
            contentRange: token.contentRange,
            marker: marker,
            orderedNumber: orderedNumber,
            indentLevel: MarkdownListRules.indentLevel(from: leadingWhitespace)
        )
    }

    public static func tableStructure(from token: MarkdownToken, in text: String) -> MarkdownTableStructure? {
        guard token.kind == .table,
              let delimiterRange = token.markerRanges.first else { return nil }
        let nsText = text as NSString
        guard token.range.location >= 0,
              NSMaxRange(token.range) <= nsText.length,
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
        guard token.kind == .footnoteDefinition || token.kind == .footnoteReference,
              token.contentRange.location >= 0 else { return nil }
        let nsText = text as NSString
        guard NSMaxRange(token.contentRange) <= nsText.length else { return nil }
        if token.kind == .footnoteDefinition,
           let labelRange = token.markerRanges.first,
           labelRange.location >= 0,
           NSMaxRange(labelRange) <= nsText.length {
            let label = nsText.substring(with: labelRange)
            guard let id = footnoteID(fromLabel: label) else { return nil }
            return MarkdownFootnote(
                id: id,
                labelRange: labelRange,
                contentRange: token.contentRange
            )
        }
        return MarkdownFootnote(
            id: nsText.substring(with: token.contentRange),
            labelRange: token.markerRanges.first ?? token.range,
            contentRange: token.contentRange
        )
    }

    // MARK: - Inline LaTeX Heuristics

    private static func isInlineMathContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        
        let currencyPattern = #"^[+-]?(\d{1,3}(?:,\d{3})*|\d+)(?:\.\d+)?$"#
        if trimmed.range(of: currencyPattern, options: .regularExpression) != nil {
            return false
        }
        
        let mathyPattern = #"[\\\^\_\{\}=+\-*/<>]"#
        let mathyRegex = try? NSRegularExpression(pattern: mathyPattern, options: [])
        let mathyMatches = mathyRegex?.numberOfMatches(in: trimmed, options: [], range: NSRange(location: 0, length: trimmed.utf16.count)) ?? 0
        if mathyMatches == 0 {
            if trimmed.count <= 3 {
                let isSimpleSingleLetter = trimmed.range(of: #"^[A-Za-z]{1,3}$"#, options: .regularExpression) != nil
                if isSimpleSingleLetter { return true }
            }
            return false
        }
        
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
        if mathyMatches >= 3 {
            if tokens.count > 120 { return false }
        } else if mathyMatches == 2 {
            if tokens.count > 40 { return false }
        } else {
            if tokens.count > 6 { return false }
        }
        
        return true
    }
}

private extension MarkdownTokenizer {
    struct SourceLine {
        let fullRange: NSRange
        let contentRange: NSRange
        let text: String
    }

    static func appendTaskListTokens(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in taskListRegex.matches(in: text, options: [], range: fullRange) {
            let prefixRange = match.range(at: 0)
            guard !MarkdownDetection.isInsideCodeBlock(range: prefixRange, codeTokens: codeTokens) else { continue }
            let lineRange = nsText.lineRange(for: prefixRange)
            let tokenRange = contentRangeExcludingLineEnding(lineRange, in: nsText)
            let checkboxRange = match.range(at: 4)
            var contentStart = NSMaxRange(checkboxRange)
            while contentStart < NSMaxRange(tokenRange),
                  isHorizontalWhitespace(nsText.character(at: contentStart)) {
                contentStart += 1
            }
            let contentRange = NSRange(location: contentStart, length: max(0, NSMaxRange(tokenRange) - contentStart))
            tokens.append(MarkdownToken(
                kind: .taskListItem,
                range: tokenRange,
                contentRange: contentRange,
                markerRanges: [match.range(at: 2), checkboxRange]
            ))
        }
    }

    static func appendListItemTokens(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        existingTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in listItemRegex.matches(in: text, options: [], range: fullRange) {
            let prefixRange = match.range(at: 0)
            guard !MarkdownDetection.isInsideCodeBlock(range: prefixRange, codeTokens: codeTokens) else { continue }
            guard !existingTokens.contains(where: {
                ($0.kind == .horizontalRule || $0.kind == .taskListItem)
                    && NSIntersectionRange($0.range, prefixRange).length > 0
            }) else { continue }

            let lineRange = nsText.lineRange(for: prefixRange)
            let tokenRange = contentRangeExcludingLineEnding(lineRange, in: nsText)
            let markerRange = match.range(at: 2)
            var contentStart = NSMaxRange(match.range(at: 3))
            while contentStart < NSMaxRange(tokenRange),
                  isHorizontalWhitespace(nsText.character(at: contentStart)) {
                contentStart += 1
            }
            let markerSyntaxRange = NSRange(
                location: markerRange.location,
                length: max(0, contentStart - markerRange.location)
            )
            let contentRange = NSRange(location: contentStart, length: max(0, NSMaxRange(tokenRange) - contentStart))
            tokens.append(MarkdownToken(
                kind: .listItem,
                range: tokenRange,
                contentRange: contentRange,
                markerRanges: [markerSyntaxRange]
            ))
        }
    }

    static func appendFootnoteDefinitionTokens(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in footnoteDefinitionRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard !MarkdownDetection.isInsideCodeBlock(range: full, codeTokens: codeTokens) else { continue }
            let idRange = match.range(at: 1)
            let contentRange = match.range(at: 2)
            let labelRange = NSRange(location: full.location, length: max(0, contentRange.location - full.location))
            guard idRange.location >= 0,
                  NSMaxRange(idRange) <= nsText.length else { continue }
            tokens.append(MarkdownToken(
                kind: .footnoteDefinition,
                range: full,
                contentRange: contentRange,
                markerRanges: [labelRange]
            ))
        }
    }

    static func appendFootnoteReferenceTokens(
        in text: String,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        existingTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in footnoteReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard !MarkdownDetection.isInsideCodeBlock(range: full, codeTokens: codeTokens) else { continue }
            let isDefinitionLabel = existingTokens.contains { token in
                token.kind == .footnoteDefinition
                    && token.markerRanges.contains { NSIntersectionRange($0, full).length > 0 }
            }
            if isDefinitionLabel { continue }
            tokens.append(MarkdownToken(
                kind: .footnoteReference,
                range: full,
                contentRange: match.range(at: 1),
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ]
            ))
        }
    }

    static func appendLinkReferenceDefinitionTokens(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in linkReferenceDefinitionRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard !MarkdownDetection.isInsideCodeBlock(range: full, codeTokens: codeTokens) else { continue }
            let idRange = match.range(at: 1)
            guard idRange.location >= 0,
                  NSMaxRange(idRange) <= nsText.length,
                  !nsText.substring(with: idRange).hasPrefix("^") else {
                continue
            }
            let contentRange = match.range(at: 2)
            tokens.append(MarkdownToken(
                kind: .linkReferenceDefinition,
                range: full,
                contentRange: contentRange,
                markerRanges: [idRange]
            ))
        }
    }

    static func appendTableTokens(
        nsText: NSString,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        let lines = sourceLines(in: nsText)
        guard lines.count >= 2 else { return }

        var index = 0
        while index + 1 < lines.count {
            let header = lines[index]
            let delimiter = lines[index + 1]
            guard !MarkdownDetection.isInsideCodeBlock(range: header.contentRange, codeTokens: codeTokens),
                  !MarkdownDetection.isInsideCodeBlock(range: delimiter.contentRange, codeTokens: codeTokens),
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
                guard !MarkdownDetection.isInsideCodeBlock(range: line.contentRange, codeTokens: codeTokens),
                      isPotentialTableBody(line.text) else {
                    break
                }
                lastLine = cursor
                cursor += 1
            }

            let tokenRange = NSRange(
                location: header.contentRange.location,
                length: NSMaxRange(lines[lastLine].contentRange) - header.contentRange.location
            )
            tokens.append(MarkdownToken(
                kind: .table,
                range: tokenRange,
                contentRange: tokenRange,
                markerRanges: [delimiter.contentRange]
            ))
            index = lastLine + 1
        }
    }

    static func sourceLines(in nsText: NSString) -> [SourceLine] {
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
        return lines
    }

    static func contentRangeExcludingLineEnding(_ lineRange: NSRange, in nsText: NSString) -> NSRange {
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

    static func bodyTableLineRanges(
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

    static func tableCells(in lineRange: NSRange, rowIndex: Int, in nsText: NSString) -> [MarkdownTableCell] {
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

    static func normalizedTableCells(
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

    static func tableCell(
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

    static func isPotentialTableHeader(_ line: String) -> Bool {
        guard let cells = splitTableCells(line), cells.count >= 2 else { return false }
        return cells.contains { !$0.isEmpty }
    }

    static func isPotentialTableBody(_ line: String) -> Bool {
        guard let cells = splitTableCells(line), !cells.isEmpty else { return false }
        return true
    }

    static func tableAlignments(in line: String) -> [MarkdownTableAlignment]? {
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

    static func splitTableCells(_ line: String) -> [String]? {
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

    static func isDelimiterCell(_ cell: String) -> Bool {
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

    static func isHorizontalWhitespace(_ value: unichar) -> Bool {
        value == 32 || value == 9
    }

    static func footnoteID(fromLabel label: String) -> String? {
        guard let start = label.firstIndex(of: "^"),
              let end = label[start...].firstIndex(of: "]"),
              start < end else { return nil }
        let idStart = label.index(after: start)
        guard idStart < end else { return nil }
        return String(label[idStart..<end])
    }
}
