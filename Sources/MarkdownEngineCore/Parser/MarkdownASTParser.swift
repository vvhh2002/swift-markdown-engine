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
    /// Reference link text: bare brackets, backslashes and line breaks cannot appear
    /// in it. A backslash-escaped character can, and so can one level of balanced
    /// brackets. Inline links are found by scanning, see `inlineBracketLinks`.
    private static let linkTextPattern = #"(?:\\[^\r\n]|[^\[\]\\\r\n]|\[[^\[\]\\\r\n]*\])*"#
    private static let markdownImageReferenceRegex = try! NSRegularExpression(
        pattern: #"!\[("# + linkTextPattern + #")\]\[([^\]\r\n]+)\]"#
    )
    private static let markdownLinkReferenceRegex = try! NSRegularExpression(
        pattern: #"\[("# + linkTextPattern + #")\]\[([^\]\r\n]*)\]"#
    )
    private static let markdownShortcutReferenceRegex = try! NSRegularExpression(
        pattern: #"\[([^\]\r\n]+)\]"#
    )
    private static let autolinkRegex = try! NSRegularExpression(
        pattern: #"<((?:https?://|ftp://)[^\s<>]+|[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})>"#,
        options: [.caseInsensitive]
    )
    private static let bareURLRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://|www\.)[^\s<>\[\]()]+(?:\([^\s<>\[\]]+\)|[^\s<>\[\]().,;:!?])?"#
    )
    private static let bareEmailRegex = try! NSRegularExpression(
        pattern: #"(?i)[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#
    )
    /// A backslash before an HTML tag, an entity or an emoji shortcode makes the
    /// character after it literal, so none of them may start there.
    private static let htmlTagRegex = try! NSRegularExpression(
        pattern: #"(?<!\\)</?[A-Za-z][A-Za-z0-9-]*(?:\s[^>\r\n]*)?>"#
    )
    private static let htmlPairedMediaTagRegex = try! NSRegularExpression(
        pattern: #"<(audio|video|iframe)\b([^>\r\n]*)>[\s\S]*?</\1>"#,
        options: [.caseInsensitive]
    )
    private static let htmlSingleMediaTagRegex = try! NSRegularExpression(
        pattern: #"<(img|audio|video|iframe)\b([^>\r\n]*?)(?:/\s*)?>"#,
        options: [.caseInsensitive]
    )
    private static let htmlAttributeRegex = try! NSRegularExpression(
        pattern: #"\b([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#,
        options: [.caseInsensitive]
    )
    private static let htmlPairedInlineTagRegex = try! NSRegularExpression(
        pattern: #"<([A-Za-z][A-Za-z0-9-]*)(?:\s[^>\r\n]*)?>([^\r\n]*?)</\1>"#,
        options: [.caseInsensitive]
    )
    private static let htmlSingleInlineTagRegex = try! NSRegularExpression(
        pattern: #"</?([A-Za-z][A-Za-z0-9-]*)(?:\s[^>\r\n]*)?/?>"#,
        options: [.caseInsensitive]
    )
    private static let headingRegex = try! NSRegularExpression(
        pattern: "^\\s*(#{1,6}) +(.*)$",
        options: [.anchorsMatchLines]
    )
    private static let yamlMetadataLineRegex = try! NSRegularExpression(
        pattern: #"^[A-Za-z][A-Za-z0-9_-]*[ \t]*:"#
    )
    private static let setextHeadingUnderlineRegex = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(=+|-+)[ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let horizontalRuleRegex = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(?:(?:-[ \t]*){3,}|(?:_[ \t]*){3,}|(?:\*[ \t]*){3,})$"#,
        options: [.anchorsMatchLines]
    )
    private static let tocMarkerRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*\[(?:toc|TOC|TOCM)\][ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let pageBreakRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*\[={3,}\][ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let blockQuoteRegex = try! NSRegularExpression(
        pattern: #"^([ \t]{0,3})((?:>[ \t]?)+)([^\r\n]*)"#,
        options: [.anchorsMatchLines]
    )
    private static let calloutMarkerRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*"#,
        options: [.caseInsensitive]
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
        pattern: #"^```[ \t]*([A-Za-z0-9_+#.-]*?)[ \t]*\r?\n((?:(?!^```[ \t]*$)[\s\S])*?)^(```)[ \t]*$"#,
        options: [.anchorsMatchLines]
    )
    /// CommonMark code spans: an opening backtick run is closed by the next run of
    /// the same length, so ``a ` b`` keeps its inner backtick inside the span.
    /// The content stays on one line, and a backslash-escaped backtick is not a
    /// delimiter.
    private static let inlineCodeRegex = try! NSRegularExpression(
        pattern: #"(?<!\\)(?<!`)(`+)(?!`)(.+?)(?<!`)(?<!\\)\1(?!`)"#
    )
    /// A backslash followed by ASCII punctuation: the punctuation is a literal.
    private static let backslashEscapeRegex = try! NSRegularExpression(
        pattern: ##"\\[!"#$%&'()*+,\-./:;<=>?@\[\\\]^_`{|}~]"##
    )
    private static let blockLatexRegex = try! NSRegularExpression(
        pattern: #"(?s)(?<!\$)\$\$(.+?)\$\$"#
    )
    private static let bracketBlockLatexRegex = try! NSRegularExpression(
        pattern: #"\\\[([\s\S]+?)\\\]"#
    )
    private static let inlineDoubleDollarLatexRegex = try! NSRegularExpression(
        pattern: #"(?<!\$)\$\$([^$\r\n]+?)\$\$(?!\$)"#
    )
    private static let inlineLatexRegex = try! NSRegularExpression(
        pattern: "(?<!\\$)\\$(?!\\$)([^$\\n]+?)\\$(?!\\$)"
    )
    private static let parenInlineLatexRegex = try! NSRegularExpression(
        pattern: #"\\\(([^\r\n]+?)\\\)"#
    )
    private static let strikethroughRegex = try! NSRegularExpression(
        pattern: #"~~([^\r\n]+?)~~"#
    )
    private static let highlightInlineRegex = try! NSRegularExpression(
        pattern: #"(?<!\=)==([^\r\n]+?)==(?!\=)"#
    )
    private static let subscriptInlineRegex = try! NSRegularExpression(
        pattern: #"(?<!~)~([^~\r\n]+?)~(?!~)"#
    )
    private static let superscriptInlineRegex = try! NSRegularExpression(
        pattern: #"(?<!\^)\^([^\^\r\n]+?)\^(?!\^)"#
    )
    private static let htmlInlineStyleRegex = try! NSRegularExpression(
        pattern: #"<(u|sub|sup|s|del|mark)\b[^>\r\n]*>([^<\r\n]+?)</\1>"#,
        options: [.caseInsensitive]
    )
    private static let htmlEntityRegex = try! NSRegularExpression(
        pattern: #"(?<!\\)&(?:amp|lt|gt|quot|apos|nbsp|#\d{1,7}|#x[0-9A-Fa-f]{1,6});"#,
        options: [.caseInsensitive]
    )
    private static let emojiShortcodeRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_+\-\\]):([A-Za-z][A-Za-z0-9_+\-]{0,63}):(?![A-Za-z0-9_+\-])"#
    )

    static func parse(
        _ text: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownMarkupNode {
        let nsText = text as NSString
        let sourceMap = MarkdownSourceMap(text: text)
        let fullRange = NSRange(location: 0, length: nsText.length)
        let lines = sourceLines(in: nsText)

        let fencedCodeNodes = fencedCodeBlockNodes(in: text, sourceMap: sourceMap)
        let indentedCodeNodes = indentedCodeBlockNodes(
            in: text,
            excluding: fencedCodeNodes,
            sourceMap: sourceMap
        )
        let codeNodes = (fencedCodeNodes + indentedCodeNodes).sorted(by: sourceOrder)
        let yamlFrontMatterNodes = yamlFrontMatterNodes(
            lines: lines,
            excluding: codeNodes,
            sourceMap: sourceMap
        )
        let blockLatexNodes = blockLatexNodes(
            in: text,
            excluding: codeNodes + yamlFrontMatterNodes,
            sourceMap: sourceMap
        )
        let suppressedBlocks = codeNodes + yamlFrontMatterNodes + blockLatexNodes
        let inlineNodes = inlineNodes(
            in: text,
            excluding: suppressedBlocks,
            sourceMap: sourceMap,
            syntaxExtensions: syntaxExtensions
        )
        let blockNodes = structuralBlockNodes(
            in: text,
            lines: lines,
            codeNodes: codeNodes,
            yamlFrontMatterNodes: yamlFrontMatterNodes,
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
        yamlFrontMatterNodes: [MarkdownMarkupNode],
        blockLatexNodes: [MarkdownMarkupNode],
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let excludedNodes = codeNodes + yamlFrontMatterNodes + blockLatexNodes
        var nodes = excludedNodes
        var nodeRanges = nodes.map(\.range)
        let tables = tableNodes(
            in: text,
            lines: lines,
            excludedNodes: excludedNodes,
            inlineNodes: inlineNodes,
            sourceMap: sourceMap
        )
        nodes.append(contentsOf: tables)
        nodeRanges.append(contentsOf: tables.map(\.range))

        var index = 0
        while index < lines.count {
            if rangeOverlaps(lines[index].contentRange, nodeRanges) {
                index += 1
                continue
            }

            if let end = listRunEnd(startingAt: index, lines: lines, occupiedRanges: nodeRanges),
               end > index {
                let run = Array(lines[index..<end])
                if let list = listNode(from: run, in: text, inlineNodes: inlineNodes, sourceMap: sourceMap) {
                    nodes.append(list)
                    nodeRanges.append(list.range)
                }
                index = end
                continue
            }

            index += 1
        }

        index = 0
        while index + 1 < lines.count {
            if rangeOverlaps(lines[index].contentRange, nodeRanges)
                || rangeOverlaps(lines[index + 1].contentRange, nodeRanges) {
                index += 1
                continue
            }
            if let heading = setextHeadingNode(
                from: lines[index],
                underline: lines[index + 1],
                inlineNodes: inlineNodes,
                sourceMap: sourceMap
            ) {
                nodes.append(heading)
                nodeRanges.append(heading.range)
                index += 2
                continue
            }
            index += 1
        }

        let htmlBlocks = htmlBlockNodes(
            lines: lines,
            excludedNodes: nodes,
            inlineNodes: inlineNodes,
            sourceMap: sourceMap
        )
        nodes.append(contentsOf: htmlBlocks)
        nodeRanges.append(contentsOf: htmlBlocks.map(\.range))

        var activeCalloutKind: MarkdownCalloutKind?
        for line in lines {
            if rangeOverlaps(line.contentRange, nodeRanges) {
                activeCalloutKind = nil
                continue
            }
            if let heading = headingNode(from: line, in: text, inlineNodes: inlineNodes, sourceMap: sourceMap) {
                activeCalloutKind = nil
                nodes.append(heading)
                nodeRanges.append(heading.range)
                continue
            }
            if let tocMarker = tocMarkerNode(from: line, sourceMap: sourceMap) {
                activeCalloutKind = nil
                nodes.append(tocMarker)
                nodeRanges.append(tocMarker.range)
                continue
            }
            if let pageBreak = pageBreakNode(from: line, sourceMap: sourceMap) {
                activeCalloutKind = nil
                nodes.append(pageBreak)
                nodeRanges.append(pageBreak.range)
                continue
            }
            if let thematicBreak = thematicBreakNode(from: line, in: text, sourceMap: sourceMap) {
                activeCalloutKind = nil
                nodes.append(thematicBreak)
                nodeRanges.append(thematicBreak.range)
                continue
            }
            if let blockQuote = blockQuoteNode(
                from: line,
                in: text,
                inlineNodes: inlineNodes,
                continuingCalloutKind: activeCalloutKind,
                sourceMap: sourceMap
            ) {
                if case .callout(let kind, _) = blockQuote.kind {
                    activeCalloutKind = kind
                } else {
                    activeCalloutKind = nil
                }
                nodes.append(blockQuote)
                nodeRanges.append(blockQuote.range)
                continue
            }
            activeCalloutKind = nil
            if let footnote = footnoteDefinitionNode(from: line, in: text, sourceMap: sourceMap) {
                nodes.append(footnote)
                nodeRanges.append(footnote.range)
                continue
            }
            if let reference = linkReferenceDefinitionNode(from: line, in: text, sourceMap: sourceMap) {
                nodes.append(reference)
                nodeRanges.append(reference.range)
            }
        }

        return nodes.sorted(by: sourceOrder)
    }

    private static func htmlBlockNodes(
        lines: [SourceLine],
        excludedNodes: [MarkdownMarkupNode],
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let excludedRanges = excludedNodes.map(\.range)
        var nodes: [MarkdownMarkupNode] = []
        var nodeRanges: [NSRange] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            guard !rangeOverlaps(line.contentRange, excludedRanges),
                  !rangeOverlaps(line.contentRange, nodeRanges),
                  isHTMLBlockStart(line.text) else {
                index += 1
                continue
            }

            var endIndex = index
            var cursor = index + 1
            while cursor < lines.count {
                let candidate = lines[cursor]
                guard !rangeOverlaps(candidate.contentRange, excludedRanges),
                      !rangeOverlaps(candidate.contentRange, nodeRanges),
                      !candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    break
                }
                endIndex = cursor
                cursor += 1
            }

            let start = lines[index].contentRange.location
            let end = NSMaxRange(lines[endIndex].contentRange)
            let range = NSRange(location: start, length: max(0, end - start))
            let node = makeNode(
                kind: .htmlBlock,
                range: range,
                contentRange: range,
                children: inlineChildNodes(containedIn: range, from: inlineNodes),
                sourceMap: sourceMap
            )
            nodes.append(node)
            nodeRanges.append(node.range)
            index = endIndex + 1
        }
        return nodes
    }

    private static func isHTMLBlockStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("<") else { return false }
        if trimmed.lowercased().hasPrefix("<!doctype") || trimmed.hasPrefix("<!--") {
            return true
        }
        guard let tagName = htmlTagName(atStartOf: trimmed) else { return false }
        return htmlBlockTagNames.contains(tagName)
    }

    private static let htmlBlockTagNames: Set<String> = [
        "address", "article", "aside", "audio", "base", "basefont", "blockquote", "body",
        "caption", "center", "col", "colgroup", "dd", "details", "dialog", "dir",
        "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form",
        "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header",
        "hr", "html", "iframe", "legend", "li", "link", "main", "menu", "menuitem",
        "nav", "noframes", "ol", "optgroup", "option", "p", "param", "section",
        "source", "style", "summary", "table", "tbody", "td", "tfoot", "th", "thead",
        "title", "tr", "track", "ul", "script", "pre", "video", "img"
    ]

    private static func htmlTagName(atStartOf text: String) -> String? {
        var value = text
        if value.hasPrefix("</") {
            value.removeFirst(2)
        } else if value.hasPrefix("<") {
            value.removeFirst()
        }
        let name = value.prefix { character in
            character.isLetter || character.isNumber || character == "-"
        }
        return name.isEmpty ? nil : name.lowercased()
    }

    private static func yamlFrontMatterNodes(
        lines: [SourceLine],
        excluding excludedNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        let excludedRanges = excludedNodes.map(\.range)
        guard lines.count >= 2,
              let first = lines.first,
              !rangeOverlaps(first.contentRange, excludedRanges),
              first.text.trimmingCharacters(in: .whitespacesAndNewlines) == "---" else {
            return []
        }

        for closingIndex in lines.indices.dropFirst() {
            let line = lines[closingIndex]
            guard !rangeOverlaps(line.contentRange, excludedRanges) else { break }
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed == "---" || trimmed == "..." else { continue }

            let contentStart = NSMaxRange(first.fullRange)
            let contentLength = max(0, line.contentRange.location - contentStart)
            let metadataLines = lines[lines.index(after: lines.startIndex)..<closingIndex]
            guard metadataLines.contains(where: isYAMLMetadataLine) else {
                return []
            }
            let range = NSRange(
                location: first.contentRange.location,
                length: NSMaxRange(line.fullRange) - first.contentRange.location
            )
            return [makeNode(
                kind: .yamlFrontMatter,
                range: range,
                contentRange: NSRange(location: contentStart, length: contentLength),
                markerRanges: [first.contentRange, line.contentRange],
                sourceMap: sourceMap
            )]
        }

        return []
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
            let kind: MarkdownMarkupKind
            if isMermaidLanguage(language) {
                kind = .mermaidBlock
            } else if isLatexFenceLanguage(language) {
                kind = .latexBlock
            } else {
                kind = .codeBlock(language: language.isEmpty ? nil : language)
            }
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
        let inlineCodeRanges = inlineCodeRegex
            .matches(in: text, options: [], range: fullRange)
            .map { $0.range(at: 0) }
        let excludedRanges = codeNodes.map(\.range) + inlineCodeRanges
        return (
            latexBlockNodes(
                in: text,
                regex: blockLatexRegex,
                fullRange: fullRange,
                excluding: excludedRanges,
                accepts: { full, _ in isBlockLatexLineBounded(full, in: nsText) },
                sourceMap: sourceMap
            )
            // `\[` and `\]` are also how CommonMark escapes brackets. They delimit
            // display math only when they sit on their own lines or when what they
            // wrap reads as a formula; `\[not a link\]` stays a literal pair of brackets.
            + latexBlockNodes(
                in: text,
                regex: bracketBlockLatexRegex,
                fullRange: fullRange,
                excluding: excludedRanges,
                accepts: { full, content in
                    isBlockLatexLineBounded(full, in: nsText)
                        || isInlineMathContent(nsText.substring(with: content))
                },
                sourceMap: sourceMap
            )
        ).sorted(by: sourceOrder)
    }

    private static func latexBlockNodes(
        in text: String,
        regex: NSRegularExpression,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        accepts: (_ full: NSRange, _ content: NSRange) -> Bool,
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        regex.matches(in: text, options: [], range: fullRange).compactMap { match -> MarkdownMarkupNode? in
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard !rangeOverlaps(full, excludedRanges),
                  accepts(full, content) else {
                return nil
            }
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

    private static func isBlockLatexLineBounded(_ range: NSRange, in text: NSString) -> Bool {
        guard range.length >= 4,
              NSMaxRange(range) <= text.length else {
            return false
        }
        let openingLineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
        let beforeOpening = NSRange(
            location: openingLineRange.location,
            length: range.location - openingLineRange.location
        )
        guard text.substring(with: beforeOpening)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty else {
            return false
        }

        let closingLocation = NSMaxRange(range) - 2
        let closingLineRange = text.lineRange(for: NSRange(location: closingLocation, length: 0))
        let afterClosingLocation = NSMaxRange(range)
        let afterClosing = NSRange(
            location: afterClosingLocation,
            length: max(0, NSMaxRange(closingLineRange) - afterClosingLocation)
        )
        return text.substring(with: afterClosing)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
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

    private static func setextHeadingNode(
        from line: SourceLine,
        underline: SourceLine,
        inlineNodes: [MarkdownMarkupNode],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let headingText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let headingLineRange = NSRange(location: 0, length: (line.text as NSString).length)
        guard !headingText.isEmpty,
              !headingText.hasPrefix("#"),
              horizontalRuleRegex.firstMatch(in: line.text, options: [], range: headingLineRange) == nil,
              firstMatch(setextHeadingUnderlineRegex, in: underline.text, range: NSRange(
                  location: 0,
                  length: (underline.text as NSString).length
              )) != nil else {
            return nil
        }

        let trimmedUnderline = underline.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedUnderline.allSatisfy({ $0 == "=" }) || trimmedUnderline.allSatisfy({ $0 == "-" }) else {
            return nil
        }

        let level = trimmedUnderline.first == "=" ? 1 : 2
        let range = NSRange(
            location: line.contentRange.location,
            length: NSMaxRange(underline.fullRange) - line.contentRange.location
        )
        return makeNode(
            kind: .heading(level: level),
            range: range,
            contentRange: line.contentRange,
            markerRanges: [underline.fullRange],
            children: inlineChildNodes(containedIn: line.contentRange, from: inlineNodes),
            sourceMap: sourceMap
        )
    }

    private static func tocMarkerNode(
        from line: SourceLine,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard line.contentRange.length > 0,
              firstMatch(tocMarkerRegex, in: line.text, range: NSRange(
                  location: 0,
                  length: (line.text as NSString).length
              )) != nil else {
            return nil
        }
        return makeNode(
            kind: .tocMarker,
            range: line.contentRange,
            contentRange: line.contentRange,
            markerRanges: [line.contentRange],
            sourceMap: sourceMap
        )
    }

    private static func pageBreakNode(
        from line: SourceLine,
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        guard line.contentRange.length > 0,
              firstMatch(pageBreakRegex, in: line.text, range: NSRange(
                  location: 0,
                  length: (line.text as NSString).length
              )) != nil else {
            return nil
        }
        return makeNode(
            kind: .pageBreak,
            range: line.contentRange,
            contentRange: NSRange(location: line.contentRange.location, length: 0),
            markerRanges: [line.contentRange],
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
        continuingCalloutKind: MarkdownCalloutKind? = nil,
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
        if let callout = calloutMarker(in: content, text: text) {
            return makeNode(
                kind: .callout(kind: callout.kind, level: max(level, 1)),
                range: full,
                contentRange: callout.contentRange,
                markerRanges: [marker, callout.markerRange],
                children: inlineChildNodes(containedIn: callout.contentRange, from: inlineNodes),
                sourceMap: sourceMap
            )
        }
        if let continuingCalloutKind {
            return makeNode(
                kind: .callout(kind: continuingCalloutKind, level: max(level, 1)),
                range: full,
                contentRange: content,
                markerRanges: [marker],
                children: inlineChildNodes(containedIn: content, from: inlineNodes),
                sourceMap: sourceMap
            )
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

    private static func calloutMarker(
        in contentRange: NSRange,
        text: String
    ) -> (kind: MarkdownCalloutKind, markerRange: NSRange, contentRange: NSRange)? {
        guard contentRange.length > 0 else { return nil }
        let nsText = text as NSString
        let localText = nsText.substring(with: contentRange)
        guard let match = calloutMarkerRegex.firstMatch(
            in: localText,
            range: NSRange(location: 0, length: (localText as NSString).length)
        ) else {
            return nil
        }
        let labelRange = match.range(at: 1)
        guard labelRange.location != NSNotFound,
              let kind = MarkdownCalloutKind(rawLabel: (localText as NSString).substring(with: labelRange)) else {
            return nil
        }

        let markerRange = NSRange(location: contentRange.location, length: match.range.length)
        let bodyStart = NSMaxRange(markerRange)
        return (
            kind: kind,
            markerRange: markerRange,
            contentRange: NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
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
        let excludedRanges = excludedNodes.map(\.range)
        var nodes: [MarkdownMarkupNode] = []
        var index = 0
        while index + 1 < lines.count {
            let header = lines[index]
            let delimiter = lines[index + 1]
            guard !rangeOverlaps(header.contentRange, excludedRanges),
                  !rangeOverlaps(delimiter.contentRange, excludedRanges),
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
                guard !rangeOverlaps(line.contentRange, excludedRanges),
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
        sourceMap: MarkdownSourceMap,
        syntaxExtensions: MarkdownSyntaxExtensionOptions
    ) -> [MarkdownMarkupNode] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let excludedRanges = blockNodes.map(\.range)
        let inlineCodeRanges = inlineCodeRegex
            .matches(in: text, options: [], range: fullRange)
            .map { $0.range(at: 0) }
        let htmlTagRanges = htmlTagRegex
            .matches(in: text, options: [], range: fullRange)
            .map { $0.range(at: 0) }
        let referenceDefinitionMatches = linkReferenceDefinitionRegex.matches(
            in: text,
            options: [],
            range: fullRange
        )
        let referenceDefinitionRanges = referenceDefinitionMatches.map { $0.range(at: 0) }
        let referenceIDs = Set(referenceDefinitionMatches.compactMap { match -> String? in
            let idRange = match.range(at: 1)
            guard idRange.location != NSNotFound else { return nil }
            let id = nsText.substring(with: idRange).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !id.hasPrefix("^") else { return nil }
            return normalizedReferenceID(id)
        })
        // Inline links and images come first: their destination is a literal string in
        // which no other syntax applies, not even backslash escapes.
        let autolinkMatches = autolinkRegex.matches(in: text, options: [], range: fullRange)
        let autolinkRanges = autolinkMatches.map { $0.range(at: 0) }
        let imageEmbedMatches = imageEmbedRegex.matches(in: text, options: [], range: fullRange)
            .filter { !rangeOverlaps($0.range(at: 0), htmlTagRanges) }
        let imageEmbedRanges = imageEmbedMatches.map { $0.range(at: 0) }
        let wikiLinkMatches = wikiLinkRegex.matches(in: text, options: [], range: fullRange)
            .filter { !rangeOverlaps($0.range(at: 0), imageEmbedRanges + htmlTagRanges) }
        let wikiLinkRanges = wikiLinkMatches.map { $0.range(at: 0) }
        let inlineLinks = inlineBracketLinks(
            in: nsText,
            fullRange: fullRange,
            blockRanges: excludedRanges,
            skipping: referenceDefinitionRanges + inlineCodeRanges + htmlTagRanges
                + imageEmbedRanges + wikiLinkRanges + autolinkRanges
        )
        let inlineDestinationRanges = inlineLinks.map(\.destination)

        // `\` followed by ASCII punctuation makes the punctuation literal. Escapes are
        // recognised outside code, HTML and link destinations, and no inline syntax may
        // use an escaped character as one of its delimiters.
        let escapeRanges = backslashEscapeRanges(
            in: text,
            nsText: nsText,
            fullRange: fullRange,
            excluding: excludedRanges + inlineCodeRanges + htmlTagRanges + inlineDestinationRanges
        )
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
        if syntaxExtensions.highlight {
            nodes.append(contentsOf: inlineExtensionNodes(
                kind: .highlight,
                regex: highlightInlineRegex,
                openingMarkerLength: 2,
                closingMarkerLength: 2,
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            ))
        }
        if syntaxExtensions.subscriptText {
            nodes.append(contentsOf: inlineExtensionNodes(
                kind: .subscriptText,
                regex: subscriptInlineRegex,
                openingMarkerLength: 1,
                closingMarkerLength: 1,
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            ))
        }
        if syntaxExtensions.superscriptText {
            nodes.append(contentsOf: inlineExtensionNodes(
                kind: .superscriptText,
                regex: superscriptInlineRegex,
                openingMarkerLength: 1,
                closingMarkerLength: 1,
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            ))
        }
        if syntaxExtensions.rawHtmlStyling {
            let htmlInlineStyleNodes = htmlInlineStyleNodes(
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            )
            nodes.append(contentsOf: htmlInlineStyleNodes)
            nodes.append(contentsOf: htmlEntityNodes(
                in: text,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            ))
            let htmlMediaNodes = htmlMediaNodes(
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges,
                sourceMap: sourceMap
            )
            nodes.append(contentsOf: htmlMediaNodes)
            nodes.append(contentsOf: htmlInlineNodes(
                in: text,
                nsText: nsText,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges + htmlInlineStyleNodes.map(\.range) + htmlMediaNodes.map(\.range),
                sourceMap: sourceMap
            ))
        }
        if syntaxExtensions.emojiShortcodes {
            nodes.append(contentsOf: emojiShortcodeNodes(
                in: text,
                fullRange: fullRange,
                excluding: excludedRanges + inlineCodeRanges + htmlTagRanges,
                sourceMap: sourceMap
            ))
        }

        var markdownImageRanges = inlineLinks.filter(\.isImage).map(\.range)
        for link in inlineLinks where link.isImage {
            nodes.append(makeNode(
                kind: .image,
                range: link.range,
                contentRange: link.text,
                markerRanges: [
                    NSRange(location: link.range.location, length: 2),
                    NSRange(location: NSMaxRange(link.text), length: 1),
                    NSRange(location: link.destination.location - 1, length: 1),
                    NSRange(location: NSMaxRange(link.destination), length: 1)
                ],
                sourceMap: sourceMap
            ))
        }
        for match in markdownImageReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let alt = match.range(at: 1)
            let label = match.range(at: 2)
            guard full.length > 0,
                  label.location != NSNotFound,
                  !rangeOverlaps(full, markdownImageRanges + htmlTagRanges) else {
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

        for match in wikiLinkMatches {
            let full = match.range(at: 0)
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
        for match in imageEmbedMatches {
            let full = match.range(at: 0)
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

        var markdownLinkRanges = inlineLinks.filter { !$0.isImage }.map(\.range)
        for link in inlineLinks where !link.isImage {
            nodes.append(makeNode(
                kind: .link,
                range: link.range,
                contentRange: link.text,
                markerRanges: [
                    NSRange(location: link.range.location, length: 1),
                    NSRange(location: NSMaxRange(link.text), length: 1),
                    NSRange(location: link.destination.location - 1, length: 1),
                    NSRange(location: NSMaxRange(link.destination), length: 1)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in markdownLinkReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let textRange = match.range(at: 1)
            let labelRange = match.range(at: 2)
            guard full.length > 0,
                  textRange.location != NSNotFound,
                  labelRange.location != NSNotFound,
                  !hasEscapedOrImagePrefix(full, in: nsText),
                  !rangeOverlaps(
                      full,
                      markdownImageRanges + imageEmbedRanges + wikiLinkRanges + markdownLinkRanges
                          + referenceDefinitionRanges + escapeRanges
                  ),
                  !overlapsOutsideContent(full, content: textRange, ranges: inlineCodeRanges + htmlTagRanges) else {
                continue
            }
            let rawLabel = labelRange.length > 0
                ? nsText.substring(with: labelRange)
                : nsText.substring(with: textRange)
            let normalizedID = normalizedReferenceID(rawLabel)
            guard referenceIDs.contains(normalizedID) else { continue }
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: textRange,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(textRange), length: 1),
                    NSRange(location: labelRange.location - 1, length: 1),
                    NSRange(location: NSMaxRange(labelRange), length: 1)
                ],
                sourceMap: sourceMap
            ))
            markdownLinkRanges.append(full)
        }

        for match in autolinkMatches {
            let full = match.range(at: 0)
            let contentRange = match.range(at: 1)
            guard full.length > 0,
                  contentRange.location != NSNotFound,
                  !rangeOverlaps(
                      full,
                      markdownImageRanges + imageEmbedRanges + wikiLinkRanges + markdownLinkRanges
                          + inlineCodeRanges + referenceDefinitionRanges + htmlTagRanges
                  ) else {
                continue
            }
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: contentRange,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            ))
            markdownLinkRanges.append(full)
        }

        for match in bareURLRegex.matches(in: text, options: [], range: fullRange) {
            let full = trimmedBareURLRange(match.range(at: 0), in: nsText)
            guard full.length > 0,
                  isBareLinkBoundary(full, in: nsText),
                  !rangeOverlaps(
                      full,
                      markdownImageRanges + imageEmbedRanges + wikiLinkRanges + markdownLinkRanges
                          + inlineCodeRanges + referenceDefinitionRanges + htmlTagRanges
                  ) else {
                continue
            }
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: full,
                sourceMap: sourceMap
            ))
            markdownLinkRanges.append(full)
        }

        for match in bareEmailRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard full.length > 0,
                  isBareLinkBoundary(full, in: nsText),
                  !rangeOverlaps(
                      full,
                      markdownImageRanges + imageEmbedRanges + wikiLinkRanges + markdownLinkRanges
                          + inlineCodeRanges + referenceDefinitionRanges + htmlTagRanges
                  ) else {
                continue
            }
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: full,
                sourceMap: sourceMap
            ))
            markdownLinkRanges.append(full)
        }

        for match in markdownShortcutReferenceRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let contentRange = match.range(at: 1)
            guard full.length > 0,
                  contentRange.location != NSNotFound,
                  isShortcutReferenceCandidate(full, in: nsText),
                  !rangeOverlaps(
                      full,
                      markdownImageRanges + imageEmbedRanges + wikiLinkRanges + markdownLinkRanges
                          + inlineCodeRanges + referenceDefinitionRanges + htmlTagRanges
                  ) else {
                continue
            }
            let label = nsText.substring(with: contentRange)
            guard !label.hasPrefix("^"),
                  !label.contains("["),
                  referenceIDs.contains(normalizedReferenceID(label)) else {
                continue
            }
            nodes.append(makeNode(
                kind: .link,
                range: full,
                contentRange: contentRange,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            ))
            markdownLinkRanges.append(full)
        }

        for match in inlineCodeRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let openingMarker = match.range(at: 1)
            nodes.append(makeNode(
                kind: .inlineCode,
                range: full,
                contentRange: match.range(at: 2),
                markerRanges: [
                    openingMarker,
                    NSRange(location: NSMaxRange(full) - openingMarker.length, length: openingMarker.length)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in inlineDoubleDollarLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard !rangeOverlaps(full, excludedRanges + inlineCodeRanges),
                  isInlineMathContent(nsText.substring(with: content)) else {
                continue
            }
            nodes.append(makeNode(
                kind: .latexInline,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
                ],
                sourceMap: sourceMap
            ))
        }

        for match in inlineLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard !rangeOverlaps(full, excludedRanges + inlineCodeRanges),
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
        for match in parenInlineLatexRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard !rangeOverlaps(full, excludedRanges + inlineCodeRanges),
                  isInlineMathContent(nsText.substring(with: content)) else {
                continue
            }
            nodes.append(makeNode(
                kind: .latexInline,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 2),
                    NSRange(location: NSMaxRange(full) - 2, length: 2)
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

        for range in escapeRanges {
            nodes.append(makeNode(
                kind: .escapedCharacter,
                range: range,
                contentRange: NSRange(location: NSMaxRange(range) - 1, length: 1),
                markerRanges: [NSRange(location: range.location, length: 1)],
                sourceMap: sourceMap
            ))
        }

        return nodes
            .filter { !rangeOverlaps($0.range, excludedRanges) || $0.kind == .inlineCode }
            // Syntax with an escaped delimiter is literal text: `\*a\*`, `\[x\]`, `\$5`.
            .filter { $0.kind == .escapedCharacter || !hasEscapedMarker($0, escapeRanges: escapeRanges) }
            // A link destination is a literal string: emphasis, tags or math that
            // happen to look right inside one are plain text.
            .filter { node in
                node.kind == .link || node.kind == .image
                    || (node.range.length > 0 && !isInsideSorted(node.range, inlineDestinationRanges))
            }
            .sorted(by: sourceOrder)
    }

    /// Whether `range` lies inside one of the sorted, disjoint `containers`.
    private static func isInsideSorted(_ range: NSRange, _ containers: [NSRange]) -> Bool {
        guard !containers.isEmpty, range.length > 0 else { return false }
        // The last container that begins at or before `range`.
        var low = 0
        var high = containers.count
        while low < high {
            let middle = (low + high) / 2
            if containers[middle].location <= range.location {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low > 0 else { return false }
        return contains(range, in: containers[low - 1])
    }

    /// Whether `range` overlaps one of the sorted, disjoint `ranges`.
    private static func overlapsSorted(_ range: NSRange, _ sorted: [NSRange]) -> Bool {
        guard !sorted.isEmpty, range.length > 0 else { return false }
        var low = 0
        var high = sorted.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(sorted[middle]) <= range.location {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < sorted.count && sorted[low].location < NSMaxRange(range)
    }

    private struct InlineBracketLink {
        let range: NSRange
        let text: NSRange
        let destination: NSRange
        let isImage: Bool
    }

    /// Inline links and images, `[text](destination)` and `![alt](destination)`,
    /// resolved the way CommonMark pairs brackets: a `]` closes the nearest `[`, and
    /// the innermost pair followed by a destination is the link. Link text may hold
    /// brackets, code spans, HTML and images, but no other link. Ranges in
    /// `skipping` (code spans, tags, wiki links…) are passed over, and a link never
    /// reaches into a block in `blockRanges`.
    private static func inlineBracketLinks(
        in nsText: NSString,
        fullRange: NSRange,
        blockRanges: [NSRange],
        skipping skippedRanges: [NSRange]
    ) -> [InlineBracketLink] {
        guard nsText.range(of: "[", options: [], range: fullRange).location != NSNotFound else {
            return []
        }

        struct Opener {
            let bracket: Int
            let isImage: Bool
            var holdsLink = false
        }

        let skipped = skippedRanges.filter { $0.length > 0 }.sorted { $0.location < $1.location }
        var openers: [Opener] = []
        var links: [InlineBracketLink] = []
        let end = NSMaxRange(fullRange)
        var skipIndex = 0
        var index = fullRange.location

        while index < end {
            while skipIndex < skipped.count, NSMaxRange(skipped[skipIndex]) <= index {
                skipIndex += 1
            }
            if skipIndex < skipped.count, skipped[skipIndex].location <= index {
                index = NSMaxRange(skipped[skipIndex])
                continue
            }

            let character = nsText.character(at: index)
            switch character {
            case 0x5C /* \ */ where isAsciiPunctuation(at: index + 1, in: nsText, length: end):
                index += 2
                continue
            case 0x0A, 0x0D:
                // Link text does not span a blank line.
                if index + 1 < end {
                    let next = nsText.character(at: index + 1)
                    if next == 0x0A || next == 0x0D {
                        openers.removeAll()
                    }
                }
            case 0x5B /* [ */:
                let isImage = index > fullRange.location
                    && nsText.character(at: index - 1) == 0x21 /* ! */
                    && !isEscapedCharacter(at: index - 1, in: nsText, limit: fullRange.location)
                openers.append(Opener(bracket: index, isImage: isImage))
            case 0x5D /* ] */:
                guard let opener = openers.popLast() else { break }
                let openParen = index + 1
                guard !opener.holdsLink,
                      openParen < end,
                      nsText.character(at: openParen) == 0x28 /* ( */,
                      let closeParen = inlineDestinationEnd(in: nsText, from: openParen + 1, limit: end) else {
                    break
                }
                let start = opener.isImage ? opener.bracket - 1 : opener.bracket
                let full = NSRange(location: start, length: closeParen + 1 - start)
                guard !isCut(full, by: skipped), !rangeOverlaps(full, blockRanges) else { break }
                links.append(InlineBracketLink(
                    range: full,
                    text: NSRange(location: opener.bracket + 1, length: index - opener.bracket - 1),
                    destination: NSRange(location: openParen + 1, length: closeParen - openParen - 1),
                    isImage: opener.isImage
                ))
                // Links may not contain other links; an image may sit in link text.
                if !opener.isImage {
                    for position in openers.indices where !openers[position].isImage {
                        openers[position].holdsLink = true
                    }
                }
                index = closeParen + 1
                continue
            default:
                break
            }
            index += 1
        }
        return links
    }

    /// Whether one of the sorted `ranges` overlaps `range` without lying inside it.
    private static func isCut(_ range: NSRange, by sortedRanges: [NSRange]) -> Bool {
        // The first range that ends after `range` begins.
        var low = 0
        var high = sortedRanges.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(sortedRanges[middle]) <= range.location {
                low = middle + 1
            } else {
                high = middle
            }
        }
        var index = low
        while index < sortedRanges.count, sortedRanges[index].location < NSMaxRange(range) {
            let other = sortedRanges[index]
            if other.location < range.location || NSMaxRange(other) > NSMaxRange(range) {
                return true
            }
            index += 1
        }
        return false
    }

    /// The index of the parenthesis closing the inline destination that starts at
    /// `start`, right after `](`. Parentheses are balanced, or literal inside `<…>`.
    /// `nil` when the line ends first.
    private static func inlineDestinationEnd(in nsText: NSString, from start: Int, limit: Int) -> Int? {
        var index = start
        var depth = 0
        var inAngleBrackets = false
        while index < limit {
            let character = nsText.character(at: index)
            switch character {
            case 0x0A, 0x0D:
                return nil
            case 0x5C /* \ */ where index + 1 < limit:
                index += 2
                continue
            case 0x3C where index == start:
                inAngleBrackets = true
            case 0x3E where inAngleBrackets:
                inAngleBrackets = false
            case 0x28 where !inAngleBrackets:
                depth += 1
            case 0x29:
                if !inAngleBrackets {
                    if depth == 0 { return index }
                    depth -= 1
                }
            default:
                break
            }
            index += 1
        }
        return nil
    }

    /// Whether the character at `location` follows an odd number of backslashes.
    private static func isEscapedCharacter(at location: Int, in nsText: NSString, limit: Int) -> Bool {
        var backslashes = 0
        var index = location - 1
        while index >= limit, nsText.character(at: index) == 0x5C /* \ */ {
            backslashes += 1
            index -= 1
        }
        return backslashes % 2 == 1
    }

    /// The backslash escapes in `text`: `\` followed by ASCII punctuation, outside the
    /// given ranges (code, tags, link destinations). Autolinks, bare addresses and
    /// inline LaTeX keep their backslashes.
    private static func backslashEscapeRanges(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange]
    ) -> [NSRange] {
        var keepsBackslashes = excludedRanges
        for match in autolinkRegex.matches(in: text, options: [], range: fullRange) {
            keepsBackslashes.append(match.range(at: 0))
        }
        for match in bareURLRegex.matches(in: text, options: [], range: fullRange) {
            keepsBackslashes.append(trimmedBareURLRange(match.range(at: 0), in: nsText))
        }
        for match in bareEmailRegex.matches(in: text, options: [], range: fullRange) {
            keepsBackslashes.append(match.range(at: 0))
        }
        for match in parenInlineLatexRegex.matches(in: text, options: [], range: fullRange) {
            guard isInlineMathContent(nsText.substring(with: match.range(at: 1))) else { continue }
            keepsBackslashes.append(match.range(at: 0))
        }
        return backslashEscapeRegex.matches(in: text, options: [], range: fullRange)
            .map(\.range)
            .filter { !rangeOverlaps($0, keepsBackslashes) }
    }

    /// Whether one of a node's delimiters is escaped. Nodes without marker ranges (bare
    /// links, entities, shortcodes) are checked at their first character.
    /// `escapeRanges` is sorted, as the matches of the escape regex are.
    private static func hasEscapedMarker(_ node: MarkdownMarkupNode, escapeRanges: [NSRange]) -> Bool {
        guard !escapeRanges.isEmpty, node.range.length > 0 else { return false }
        let delimiters = node.markerRanges.isEmpty
            ? [NSRange(location: node.range.location, length: min(1, node.range.length))]
            : node.markerRanges
        return delimiters.contains { overlapsSorted($0, escapeRanges) }
    }

    /// Whether `range` overlaps any of `innerRanges` that is not fully inside `content`:
    /// a code span may sit in link text, but a link-looking stretch inside a code span
    /// is plain code.
    private static func overlapsOutsideContent(_ range: NSRange, content: NSRange, ranges innerRanges: [NSRange]) -> Bool {
        innerRanges.contains { inner in
            guard NSIntersectionRange(range, inner).length > 0 else { return false }
            return inner.location < content.location || NSMaxRange(inner) > NSMaxRange(content)
        }
    }

    private static func inlineExtensionNodes(
        kind: MarkdownMarkupKind,
        regex: NSRegularExpression,
        openingMarkerLength: Int,
        closingMarkerLength: Int,
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        regex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard full.length > openingMarkerLength + closingMarkerLength,
                  content.location != NSNotFound,
                  isInlineExtensionContent(nsText.substring(with: content)),
                  !rangeOverlaps(full, excludedRanges) else {
                return nil
            }
            return makeNode(
                kind: kind,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: openingMarkerLength),
                    NSRange(location: NSMaxRange(full) - closingMarkerLength, length: closingMarkerLength)
                ],
                sourceMap: sourceMap
            )
        }
    }

    private static func htmlInlineStyleNodes(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        htmlInlineStyleRegex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            let tagRange = match.range(at: 1)
            let content = match.range(at: 2)
            guard full.length > 0,
                  tagRange.location != NSNotFound,
                  content.location != NSNotFound,
                  isInlineExtensionContent(nsText.substring(with: content)),
                  !rangeOverlaps(full, excludedRanges) else {
                return nil
            }

            let tagName = nsText.substring(with: tagRange).lowercased()
            guard let kind = htmlInlineStyleKind(for: tagName) else { return nil }
            let openingTag = NSRange(
                location: full.location,
                length: content.location - full.location
            )
            let closingTag = NSRange(
                location: NSMaxRange(content),
                length: NSMaxRange(full) - NSMaxRange(content)
            )
            return makeNode(
                kind: kind,
                range: full,
                contentRange: content,
                markerRanges: [openingTag, closingTag],
                sourceMap: sourceMap
            )
        }
    }

    private static func htmlInlineStyleKind(for tagName: String) -> MarkdownMarkupKind? {
        switch tagName {
        case "u":
            return .underline
        case "sub":
            return .subscriptText
        case "sup":
            return .superscriptText
        case "s", "del":
            return .strikethrough
        case "mark":
            return .highlight
        default:
            return nil
        }
    }

    private static func htmlInlineNodes(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        var coveredRanges: [NSRange] = []
        var nodes: [MarkdownMarkupNode] = []

        for match in htmlPairedInlineTagRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let tagRange = match.range(at: 1)
            let content = match.range(at: 2)
            guard full.length > 0,
                  tagRange.location != NSNotFound,
                  content.location != NSNotFound,
                  !rangeOverlaps(full, excludedRanges) else {
                continue
            }
            let tagName = nsText.substring(with: tagRange).lowercased()
            guard isRawHTMLInlineTag(tagName), !htmlBlockTagNames.contains(tagName) else { continue }
            let openingTag = NSRange(location: full.location, length: content.location - full.location)
            let closingTag = NSRange(location: NSMaxRange(content), length: NSMaxRange(full) - NSMaxRange(content))
            coveredRanges.append(full)
            nodes.append(makeNode(
                kind: .htmlInline(tagName: tagName),
                range: full,
                contentRange: content,
                markerRanges: [openingTag, closingTag],
                sourceMap: sourceMap
            ))
        }

        for match in htmlSingleInlineTagRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            let tagRange = match.range(at: 1)
            guard full.length > 0,
                  tagRange.location != NSNotFound,
                  !rangeOverlaps(full, excludedRanges + coveredRanges) else {
                continue
            }
            let tagName = nsText.substring(with: tagRange).lowercased()
            guard isRawHTMLInlineTag(tagName), !htmlBlockTagNames.contains(tagName) else { continue }
            coveredRanges.append(full)
            nodes.append(makeNode(
                kind: .htmlInline(tagName: tagName),
                range: full,
                contentRange: NSRange(location: NSMaxRange(full), length: 0),
                markerRanges: [full],
                sourceMap: sourceMap
            ))
        }

        return nodes.sorted(by: sourceOrder)
    }

    private static func isRawHTMLInlineTag(_ tagName: String) -> Bool {
        !["script", "style", "audio", "iframe", "video", "img"].contains(tagName)
    }

    private static func htmlMediaNodes(
        in text: String,
        nsText: NSString,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        var mediaRanges: [NSRange] = []
        var nodes: [MarkdownMarkupNode] = []

        for match in htmlPairedMediaTagRegex.matches(in: text, options: [], range: fullRange) {
            guard let node = htmlMediaNode(from: match, nsText: nsText, excluding: excludedRanges, sourceMap: sourceMap) else {
                continue
            }
            mediaRanges.append(node.range)
            nodes.append(node)
        }

        for match in htmlSingleMediaTagRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            guard !rangeOverlaps(full, mediaRanges),
                  let node = htmlMediaNode(from: match, nsText: nsText, excluding: excludedRanges, sourceMap: sourceMap) else {
                continue
            }
            nodes.append(node)
        }

        return nodes.sorted(by: sourceOrder)
    }

    private static func htmlMediaNode(
        from match: NSTextCheckingResult,
        nsText: NSString,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> MarkdownMarkupNode? {
        let full = match.range(at: 0)
        let tagRange = match.range(at: 1)
        let attributesRange = match.range(at: 2)
        guard full.length > 0,
              tagRange.location != NSNotFound,
              attributesRange.location != NSNotFound,
              !rangeOverlaps(full, excludedRanges) else {
            return nil
        }
        let tag = nsText.substring(with: tagRange).lowercased()
        let attributes = htmlAttributes(in: attributesRange, nsText: nsText)
        guard let source = attributes["src"], !source.value.isEmpty else { return nil }

        if tag == "img" {
            return makeNode(
                kind: .htmlImage,
                range: full,
                contentRange: source.range,
                markerRanges: [full],
                sourceMap: sourceMap
            )
        }

        guard let kind = MarkdownHTMLMediaKind(rawValue: tag) else { return nil }
        return makeNode(
            kind: .htmlMedia(kind: kind),
            range: full,
            contentRange: source.range,
            markerRanges: [full],
            sourceMap: sourceMap
        )
    }

    private static func htmlAttributes(
        in attributesRange: NSRange,
        nsText: NSString
    ) -> [String: (value: String, range: NSRange)] {
        guard attributesRange.location != NSNotFound,
              attributesRange.length >= 0,
              NSMaxRange(attributesRange) <= nsText.length else {
            return [:]
        }
        let rawAttributes = nsText.substring(with: attributesRange)
        let localRange = NSRange(location: 0, length: (rawAttributes as NSString).length)
        var result: [String: (value: String, range: NSRange)] = [:]
        for match in htmlAttributeRegex.matches(in: rawAttributes, options: [], range: localRange) {
            let nameRange = match.range(at: 1)
            guard nameRange.location != NSNotFound else { continue }
            let name = (rawAttributes as NSString).substring(with: nameRange).lowercased()
            let valueRange = [match.range(at: 2), match.range(at: 3), match.range(at: 4)]
                .first { $0.location != NSNotFound }
            guard let valueRange else { continue }
            result[name] = (
                value: (rawAttributes as NSString).substring(with: valueRange),
                range: NSRange(location: attributesRange.location + valueRange.location, length: valueRange.length)
            )
        }
        return result
    }

    private static func htmlEntityNodes(
        in text: String,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        htmlEntityRegex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            guard full.length > 0,
                  !rangeOverlaps(full, excludedRanges) else {
                return nil
            }
            return makeNode(
                kind: .htmlEntity,
                range: full,
                contentRange: full,
                sourceMap: sourceMap
            )
        }
    }

    private static func emojiShortcodeNodes(
        in text: String,
        fullRange: NSRange,
        excluding excludedRanges: [NSRange],
        sourceMap: MarkdownSourceMap
    ) -> [MarkdownMarkupNode] {
        emojiShortcodeRegex.matches(in: text, options: [], range: fullRange).compactMap { match in
            let full = match.range(at: 0)
            let content = match.range(at: 1)
            guard full.length > 0,
                  content.location != NSNotFound,
                  !rangeOverlaps(full, excludedRanges) else {
                return nil
            }
            return makeNode(
                kind: .emojiShortcode,
                range: full,
                contentRange: content,
                markerRanges: [
                    NSRange(location: full.location, length: 1),
                    NSRange(location: NSMaxRange(full) - 1, length: 1)
                ],
                sourceMap: sourceMap
            )
        }
    }

    private static func isInlineExtensionContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed == content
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

    private static func isYAMLMetadataLine(_ line: SourceLine) -> Bool {
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        return yamlMetadataLineRegex.firstMatch(in: trimmed, options: [], range: range) != nil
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
        guard trimmed.hasPrefix("|"), trimmed.hasSuffix("|") else { return nil }
        var body = trimmed
        body.removeFirst()
        body.removeLast()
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
        return ["mermaid", "mmd", "flow", "sequence", "seq"].contains(normalized)
    }

    private static func isLatexFenceLanguage(_ language: String?) -> Bool {
        guard let language else { return false }
        let normalized = language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return ["math", "katex", "latex"].contains(normalized)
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

    private static func normalizedReferenceID(_ id: String) -> String {
        id.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()
    }

    private static func hasEscapedOrImagePrefix(_ range: NSRange, in nsText: NSString) -> Bool {
        guard range.location > 0 else { return false }
        let previous = nsText.character(at: range.location - 1)
        return previous == 33 || previous == 92
    }

    private static func isShortcutReferenceCandidate(_ range: NSRange, in nsText: NSString) -> Bool {
        if range.location > 0 {
            let previous = nsText.character(at: range.location - 1)
            if previous == 33 || previous == 91 || previous == 92 || previous == 93 {
                return false
            }
        }

        let end = NSMaxRange(range)
        if end < nsText.length {
            let next = nsText.character(at: end)
            if next == 40 || next == 91 {
                return false
            }
        }

        return true
    }

    private static func trimmedBareURLRange(_ range: NSRange, in nsText: NSString) -> NSRange {
        guard range.location != NSNotFound, range.length > 0 else { return range }
        var end = NSMaxRange(range)
        while end > range.location {
            let value = nsText.character(at: end - 1)
            if value == 33 || value == 44 || value == 46 || value == 58 || value == 59 || value == 63 {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: range.location, length: end - range.location)
    }

    private static func isBareLinkBoundary(_ range: NSRange, in nsText: NSString) -> Bool {
        guard range.location != NSNotFound, range.length > 0 else { return false }
        if range.location > 0 {
            let previous = nsText.character(at: range.location - 1)
            if isBareLinkAdjacentCharacter(previous) || previous == 46 || previous == 47 {
                return false
            }
        }

        let end = NSMaxRange(range)
        if end < nsText.length {
            let next = nsText.character(at: end)
            if isBareLinkAdjacentCharacter(next) {
                return false
            }
        }

        return true
    }

    private static func isBareLinkAdjacentCharacter(_ value: unichar) -> Bool {
        let ascii = Int(value)
        return (48...57).contains(ascii)
            || (65...90).contains(ascii)
            || (97...122).contains(ascii)
            || value == 45
            || value == 64
            || value == 95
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
            if character == 0x5C,
               index + 1 < length,
               isAsciiPunctuation(at: index + 1, in: nsText, length: length) {
                // `\*` and `\_` are escaped, so they never act as emphasis delimiters.
                index += 2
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
