//
//  MarkdownPasteRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral paste normalization helpers.
//

import Foundation

public enum MarkdownClipboardCopyMode: Sendable, Equatable {
    case automatic
    case markdownSource
    case htmlCode
    case withoutThemeStyling
}

public enum MarkdownClipboardPasteMode: Sendable, Equatable {
    case automatic
    case plainText
    case markdownSource
}

public enum MarkdownClipboardHTMLStyle: Sendable, Equatable {
    case semantic
    case withoutThemeStyling
}

public struct MarkdownClipboardPayload: Sendable, Equatable {
    public var markdown: String
    public var html: String
    public var visibleText: String
    public var rtfData: Data?

    public init(
        markdown: String,
        html: String,
        visibleText: String,
        rtfData: Data? = nil
    ) {
        self.markdown = markdown
        self.html = html
        self.visibleText = visibleText
        self.rtfData = rtfData
    }
}

public enum MarkdownPasteRules {
    public static let markdownPasteboardTypeIdentifiers: [String] = [
        "net.daringfireball.markdown",
        "public.markdown",
        "text/markdown"
    ]

    public static let pastableTextExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "txt", "text"
    ]

    public static func sanitizedText(_ text: String) -> String {
        text
    }

    public static func markdownText(fromHTML html: String) -> String {
        MarkdownHTMLPasteConverter(html: html).convert()
    }

    public static func visiblePlainText(fromMarkdown markdown: String) -> String {
        MarkdownVisiblePlainTextRenderer(markdown: markdown).render()
    }

    public static func clipboardHTML(
        fromMarkdown markdown: String,
        style: MarkdownClipboardHTMLStyle = .semantic
    ) -> String {
        htmlFragment(fromMarkdown: markdown)
    }

    public static func clipboardPayload(
        fromMarkdown markdown: String,
        visibleText: String? = nil,
        rtfData: Data? = nil,
        htmlStyle: MarkdownClipboardHTMLStyle = .semantic
    ) -> MarkdownClipboardPayload {
        MarkdownClipboardPayload(
            markdown: markdown,
            html: clipboardHTML(fromMarkdown: markdown, style: htmlStyle),
            visibleText: visibleText ?? visiblePlainText(fromMarkdown: markdown),
            rtfData: rtfData
        )
    }

    public static func htmlFragment(fromMarkdown markdown: String) -> String {
        MarkdownClipboardHTMLRenderer(markdown: markdown).render()
    }

    public static func looksLikeMarkdownSource(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let markdownPatterns = [
            #"(?m)^\s{0,3}#{1,6}\s+\S"#,
            #"(?m)^\s{0,3}([-*+]|\d+[.)])\s+\S"#,
            #"(?m)^\s{0,3}[-*+]\s+\[[ xX]\]\s+\S"#,
            #"(?m)^\s{0,3}```"#,
            #"(?m)^\s{0,3}>\s+\S"#,
            #"\[[^\]\n]+\]\([^) \n]+(?:\s+"[^"\n]+")?\)"#,
            #"\!\[[^\]\n]*\]\([^) \n]+\)"#,
            #"\*\*[^*\n]+\*\*|__[^_\n]+__"#,
            #"(?m)^\s*\|.+\|\s*$"#
        ]
        return markdownPatterns.contains { pattern in
            MarkdownClipboardRegex.firstMatch(pattern: pattern, in: trimmed) != nil
        }
    }

    public static func blockEmbedEdit(
        embed: String,
        in text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard !embed.isEmpty else { return nil }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else { return nil }

        var prefix = ""
        var suffix = ""
        if selectedRange.location > 0,
           nsText.character(at: selectedRange.location - 1) != 0x0A {
            prefix = "\n"
        }

        let afterLocation = selectedRange.location + selectedRange.length
        if afterLocation < nsText.length,
           nsText.character(at: afterLocation) != 0x0A {
            suffix = "\n"
        }

        let replacement = prefix + embed + suffix
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: selectedRange.location + (replacement as NSString).length, length: 0)
        )
    }
}

private enum MarkdownClipboardRegex {
    static func firstMatch(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]
    ) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        return regex.firstMatch(
            in: text,
            options: [],
            range: NSRange(location: 0, length: (text as NSString).length)
        )
    }

    static func replace(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators],
        transform: (NSTextCheckingResult, NSString) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let source = text as NSString
        let matches = regex.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: source.length)
        )
        guard !matches.isEmpty else { return text }

        var result = text
        for match in matches.reversed() {
            let replacement = transform(match, source)
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: replacement)
            }
        }
        return result
    }

    static func group(_ index: Int, from match: NSTextCheckingResult, in source: NSString) -> String {
        guard index < match.numberOfRanges else { return "" }
        let range = match.range(at: index)
        guard range.location != NSNotFound, range.length >= 0 else { return "" }
        return source.substring(with: range)
    }

    static func matches(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]
    ) -> [(NSTextCheckingResult, NSString)] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let source = text as NSString
        return regex.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: source.length)
        ).map { ($0, source) }
    }
}

private struct MarkdownHTMLPasteConverter {
    private let html: String

    init(html: String) {
        self.html = html
    }

    func convert() -> String {
        var text = html
        text = removeHTMLNoise(text)
        text = bodyContents(from: text)
        text = convertPreformattedBlocks(in: text)
        text = convertTables(in: text)
        text = convertHeadings(in: text)
        text = convertBlockquotes(in: text)
        text = convertLists(in: text)
        text = convertParagraphContainers(in: text)
        text = text.replacingOccurrences(
            of: #"(?i)<br\s*/?>"#,
            with: "\n",
            options: .regularExpression
        )
        text = inlineMarkdown(fromHTML: text)
        return normalizeMarkdown(text)
    }

    private func removeHTMLNoise(_ text: String) -> String {
        var result = text
        let patterns = [
            #"(?is)<!--.*?-->"#,
            #"(?is)<script\b[^>]*>.*?</script>"#,
            #"(?is)<style\b[^>]*>.*?</style>"#,
            #"(?is)<meta\b[^>]*>"#,
            #"(?is)<link\b[^>]*>"#
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return result
    }

    private func bodyContents(from text: String) -> String {
        guard let match = MarkdownClipboardRegex.firstMatch(pattern: #"(?is)<body\b[^>]*>(.*?)</body>"#, in: text) else {
            return text
        }
        return MarkdownClipboardRegex.group(1, from: match, in: text as NSString)
    }

    private func convertPreformattedBlocks(in text: String) -> String {
        MarkdownClipboardRegex.replace(pattern: #"(?is)<pre\b[^>]*>(.*?)</pre>"#, in: text) { match, source in
            let body = MarkdownClipboardRegex.group(1, from: match, in: source)
            let language = languageHint(from: body)
            let stripped = stripTags(body)
            let decoded = decodeHTMLEntities(stripped)
                .trimmingCharacters(in: .newlines)
            return "\n\n```\(language)\n\(decoded)\n```\n\n"
        }
    }

    private func languageHint(from html: String) -> String {
        let classPatterns = [
            #"class\s*=\s*["'][^"']*language-([A-Za-z0-9_+-]+)[^"']*["']"#,
            #"class\s*=\s*["'][^"']*lang-([A-Za-z0-9_+-]+)[^"']*["']"#
        ]
        for pattern in classPatterns {
            if let match = MarkdownClipboardRegex.firstMatch(pattern: pattern, in: html) {
                return MarkdownClipboardRegex.group(1, from: match, in: html as NSString)
            }
        }
        return ""
    }

    private func convertTables(in text: String) -> String {
        MarkdownClipboardRegex.replace(pattern: #"(?is)<table\b[^>]*>(.*?)</table>"#, in: text) { match, source in
            let body = MarkdownClipboardRegex.group(1, from: match, in: source)
            let rows = tableRows(from: body)
            guard !rows.isEmpty else { return "" }
            let columnCount = rows.map(\.count).max() ?? 0
            guard columnCount > 0 else { return "" }

            let normalizedRows = rows.map { row in
                row + Array(repeating: "", count: max(0, columnCount - row.count))
            }
            let header = normalizedRows[0]
            let separator = Array(repeating: "---", count: columnCount)
            let bodyRows = normalizedRows.dropFirst()
            let tableLines = [
                markdownTableLine(header),
                markdownTableLine(separator)
            ] + bodyRows.map(markdownTableLine)
            return "\n\n" + tableLines.joined(separator: "\n") + "\n\n"
        }
    }

    private func tableRows(from html: String) -> [[String]] {
        MarkdownClipboardRegex.matches(pattern: #"(?is)<tr\b[^>]*>(.*?)</tr>"#, in: html).compactMap { match, source in
            let rowHTML = MarkdownClipboardRegex.group(1, from: match, in: source)
            let cells = MarkdownClipboardRegex.matches(pattern: #"(?is)<t[hd]\b[^>]*>(.*?)</t[hd]>"#, in: rowHTML)
                .map { cellMatch, cellSource in
                    let cellHTML = MarkdownClipboardRegex.group(1, from: cellMatch, in: cellSource)
                    return tableCellText(inlineMarkdown(fromHTML: cellHTML))
                }
            return cells.isEmpty ? nil : cells
        }
    }

    private func markdownTableLine(_ cells: [String]) -> String {
        "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
    }

    private func tableCellText(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func convertHeadings(in text: String) -> String {
        MarkdownClipboardRegex.replace(pattern: #"(?is)<h([1-6])\b[^>]*>(.*?)</h\1>"#, in: text) { match, source in
            let level = Int(MarkdownClipboardRegex.group(1, from: match, in: source)) ?? 1
            let content = MarkdownClipboardRegex.group(2, from: match, in: source)
            let heading = inlineMarkdown(fromHTML: content)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !heading.isEmpty else { return "" }
            return "\n\n" + String(repeating: "#", count: min(max(level, 1), 6)) + " " + heading + "\n\n"
        }
    }

    private func convertBlockquotes(in text: String) -> String {
        MarkdownClipboardRegex.replace(pattern: #"(?is)<blockquote\b[^>]*>(.*?)</blockquote>"#, in: text) { match, source in
            let body = MarkdownClipboardRegex.group(1, from: match, in: source)
            let markdown = MarkdownHTMLPasteConverter(html: body).convert()
            let quoted = markdown
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.isEmpty ? ">" : "> \($0)" }
                .joined(separator: "\n")
            return "\n\n\(quoted)\n\n"
        }
    }

    private func convertLists(in text: String) -> String {
        var result = text
        var guardCount = 0
        while guardCount < 50,
              let match = MarkdownClipboardRegex.firstMatch(pattern: #"(?is)<(ul|ol)\b[^>]*>(.*?)</\1>"#, in: result) {
            guardCount += 1
            let source = result as NSString
            let kind = MarkdownClipboardRegex.group(1, from: match, in: source).lowercased()
            let body = MarkdownClipboardRegex.group(2, from: match, in: source)
            let replacement = renderList(kind: kind, html: body)
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: replacement)
            } else {
                break
            }
        }
        return result
    }

    private func renderList(kind: String, html: String) -> String {
        let items = MarkdownClipboardRegex.matches(pattern: #"(?is)<li\b[^>]*>(.*?)</li>"#, in: html)
        guard !items.isEmpty else { return "" }
        var lines: [String] = []
        for (index, item) in items.enumerated() {
            let body = MarkdownClipboardRegex.group(1, from: item.0, in: item.1)
            let markdown = inlineMarkdown(fromHTML: body)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !markdown.isEmpty else { continue }
            let prefix = kind == "ol" ? "\(index + 1). " : "- "
            let itemLines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
            guard let first = itemLines.first else { continue }
            lines.append(prefix + first)
            for continuation in itemLines.dropFirst() {
                lines.append("  " + continuation)
            }
        }
        return "\n\n" + lines.joined(separator: "\n") + "\n\n"
    }

    private func convertParagraphContainers(in text: String) -> String {
        var result = text
        let blockPatterns = [
            #"(?is)<p\b[^>]*>(.*?)</p>"#,
            #"(?is)<div\b[^>]*>(.*?)</div>"#,
            #"(?is)<section\b[^>]*>(.*?)</section>"#,
            #"(?is)<article\b[^>]*>(.*?)</article>"#
        ]
        for pattern in blockPatterns {
            result = MarkdownClipboardRegex.replace(pattern: pattern, in: result) { match, source in
                let content = MarkdownClipboardRegex.group(1, from: match, in: source)
                let markdown = inlineMarkdown(fromHTML: content)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return markdown.isEmpty ? "" : "\n\n\(markdown)\n\n"
            }
        }
        result = result.replacingOccurrences(
            of: #"(?is)<hr\b[^>]*>"#,
            with: "\n\n---\n\n",
            options: .regularExpression
        )
        return result
    }

    private func inlineMarkdown(fromHTML html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = MarkdownClipboardRegex.replace(pattern: #"(?is)<img\b([^>]*)>"#, in: text) { match, source in
            let attrs = MarkdownClipboardRegex.group(1, from: match, in: source)
            guard let src = attribute("src", in: attrs), !src.isEmpty else { return "" }
            let alt = attribute("alt", in: attrs) ?? ""
            return "![\(escapeMarkdownLabel(decodeHTMLEntities(alt)))](\(decodeHTMLEntities(src)))"
        }
        text = MarkdownClipboardRegex.replace(pattern: #"(?is)<a\b([^>]*)>(.*?)</a>"#, in: text) { match, source in
            let attrs = MarkdownClipboardRegex.group(1, from: match, in: source)
            let body = MarkdownClipboardRegex.group(2, from: match, in: source)
            let label = inlineMarkdown(fromHTML: body)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let href = attribute("href", in: attrs), !href.isEmpty else { return label }
            guard !label.isEmpty else { return decodeHTMLEntities(href) }
            return "[\(escapeMarkdownLabel(label))](\(decodeHTMLEntities(href)))"
        }
        text = wrapInlineTag("strong|b", marker: "**", in: text)
        text = wrapInlineTag("em|i", marker: "*", in: text)
        text = MarkdownClipboardRegex.replace(pattern: #"(?is)<code\b[^>]*>(.*?)</code>"#, in: text) { match, source in
            let code = decodeHTMLEntities(stripTags(MarkdownClipboardRegex.group(1, from: match, in: source)))
            let marker = code.contains("`") ? "``" : "`"
            return marker + code + marker
        }
        text = stripTags(text)
        return decodeHTMLEntities(text)
    }

    private func wrapInlineTag(_ tagPattern: String, marker: String, in text: String) -> String {
        MarkdownClipboardRegex.replace(pattern: #"(?is)<(\#(tagPattern))\b[^>]*>(.*?)</\1>"#, in: text) { match, source in
            let body = MarkdownClipboardRegex.group(2, from: match, in: source)
            let content = inlineMarkdown(fromHTML: body)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return content.isEmpty ? "" : marker + content + marker
        }
    }

    private func attribute(_ name: String, in attributes: String) -> String? {
        let escapedName = NSRegularExpression.escapedPattern(for: name)
        let pattern = #"\b\#(escapedName)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let match = MarkdownClipboardRegex.firstMatch(pattern: pattern, in: attributes) else { return nil }
        let source = attributes as NSString
        for index in 1..<match.numberOfRanges {
            let value = MarkdownClipboardRegex.group(index, from: match, in: source)
            if !value.isEmpty { return value }
        }
        return nil
    }

    private func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
    }

    private func escapeMarkdownLabel(_ text: String) -> String {
        text.replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        MarkdownClipboardText.decodeHTMLEntities(text)
    }

    private func normalizeMarkdown(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct MarkdownClipboardHTMLRenderer {
    private let markdown: String

    init(markdown: String) {
        self.markdown = markdown
    }

    func render() -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var index = 0
        var html: [String] = []
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }
            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                let classAttribute = language.isEmpty ? "" : #" class="language-\#(escapeHTMLAttribute(language))""#
                html.append("<pre><code\(classAttribute)>\(escapeHTML(codeLines.joined(separator: "\n")))</code></pre>")
                continue
            }
            if let table = renderTable(startingAt: index, lines: lines) {
                html.append(table.html)
                index = table.nextIndex
                continue
            }
            if let heading = renderHeading(line) {
                html.append(heading)
                index += 1
                continue
            }
            if isHorizontalRule(trimmed) {
                html.append("<hr>")
                index += 1
                continue
            }
            if isUnorderedListLine(trimmed) || isOrderedListLine(trimmed) {
                let ordered = isOrderedListLine(trimmed)
                let renderedList = renderList(startingAt: index, lines: lines, ordered: ordered)
                html.append(renderedList.html)
                index = renderedList.nextIndex
                continue
            }
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    quoteLines.append(String(candidate.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                let quoteHTML = MarkdownClipboardHTMLRenderer(markdown: quoteLines.joined(separator: "\n")).render()
                html.append("<blockquote>\(quoteHTML)</blockquote>")
                continue
            }

            var paragraphLines = [trimmed]
            index += 1
            while index < lines.count {
                let next = lines[index].trimmingCharacters(in: .whitespaces)
                guard !next.isEmpty,
                      renderHeading(next) == nil,
                      !next.hasPrefix("```"),
                      !next.hasPrefix(">"),
                      !isUnorderedListLine(next),
                      !isOrderedListLine(next),
                      !isHorizontalRule(next) else { break }
                paragraphLines.append(next)
                index += 1
            }
            html.append("<p>\(inlineHTML(paragraphLines.joined(separator: " ")))</p>")
        }
        return html.joined(separator: "\n")
    }

    private func renderHeading(_ line: String) -> String? {
        guard let match = MarkdownClipboardRegex.firstMatch(
            pattern: #"^(#{1,6})\s+(.+?)\s*#*$"#,
            in: line,
            options: []
        ) else { return nil }
        let source = line as NSString
        let level = MarkdownClipboardRegex.group(1, from: match, in: source).count
        let body = MarkdownClipboardRegex.group(2, from: match, in: source)
        return "<h\(level)>\(inlineHTML(body))</h\(level)>"
    }

    private func renderTable(startingAt index: Int, lines: [String]) -> (html: String, nextIndex: Int)? {
        guard index + 1 < lines.count else { return nil }
        let header = lines[index].trimmingCharacters(in: .whitespaces)
        let separator = lines[index + 1].trimmingCharacters(in: .whitespaces)
        guard header.contains("|"), isTableSeparator(separator) else { return nil }

        var rows = [tableCells(from: header)]
        var nextIndex = index + 2
        while nextIndex < lines.count {
            let line = lines[nextIndex].trimmingCharacters(in: .whitespaces)
            guard line.contains("|"), !line.isEmpty else { break }
            rows.append(tableCells(from: line))
            nextIndex += 1
        }
        guard let headerCells = rows.first, !headerCells.isEmpty else { return nil }
        let bodyRows = rows.dropFirst()
        let thead = "<thead><tr>" + headerCells.map { "<th>\(inlineHTML($0))</th>" }.joined() + "</tr></thead>"
        let tbody = bodyRows.isEmpty ? "" : "<tbody>" + bodyRows.map { row in
            "<tr>" + row.map { "<td>\(inlineHTML($0))</td>" }.joined() + "</tr>"
        }.joined() + "</tbody>"
        return ("<table>\(thead)\(tbody)</table>", nextIndex)
    }

    private func tableCells(from line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    private func isTableSeparator(_ line: String) -> Bool {
        let cells = tableCells(from: line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            MarkdownClipboardRegex.firstMatch(pattern: #"^:?-{3,}:?$"#, in: cell, options: []) != nil
        }
    }

    private func renderList(startingAt index: Int, lines: [String], ordered: Bool) -> (html: String, nextIndex: Int) {
        var items: [String] = []
        var nextIndex = index
        while nextIndex < lines.count {
            let line = lines[nextIndex].trimmingCharacters(in: .whitespaces)
            let pattern = ordered ? #"^\d+[.)]\s+(.+)$"# : #"^[-*+]\s+(.+)$"#
            guard let match = MarkdownClipboardRegex.firstMatch(pattern: pattern, in: line, options: []) else { break }
            let content = MarkdownClipboardRegex.group(1, from: match, in: line as NSString)
            items.append("<li>\(inlineHTML(content))</li>")
            nextIndex += 1
        }
        let tag = ordered ? "ol" : "ul"
        return ("<\(tag)>" + items.joined() + "</\(tag)>", nextIndex)
    }

    private func isUnorderedListLine(_ line: String) -> Bool {
        MarkdownClipboardRegex.firstMatch(pattern: #"^[-*+]\s+\S"#, in: line, options: []) != nil
    }

    private func isOrderedListLine(_ line: String) -> Bool {
        MarkdownClipboardRegex.firstMatch(pattern: #"^\d+[.)]\s+\S"#, in: line, options: []) != nil
    }

    private func isHorizontalRule(_ line: String) -> Bool {
        MarkdownClipboardRegex.firstMatch(pattern: #"^([-*_])(?:\s*\1){2,}\s*$"#, in: line, options: []) != nil
    }

    private func inlineHTML(_ text: String) -> String {
        var result = escapeHTML(text)
        result = MarkdownClipboardRegex.replace(pattern: #"`([^`\n]+)`"#, in: result, options: []) { match, source in
            "<code>\(MarkdownClipboardRegex.group(1, from: match, in: source))</code>"
        }
        result = MarkdownClipboardRegex.replace(pattern: #"\!\[([^\]\n]*)\]\(([^)\s]+)\)"#, in: result, options: []) { match, source in
            let alt = MarkdownClipboardRegex.group(1, from: match, in: source)
            let src = MarkdownClipboardText.decodeHTMLEntities(MarkdownClipboardRegex.group(2, from: match, in: source))
            return #"<img src="\#(escapeHTMLAttribute(src))" alt="\#(escapeHTMLAttribute(alt))">"#
        }
        result = MarkdownClipboardRegex.replace(pattern: #"\[([^\]\n]+)\]\(([^)\s]+)\)"#, in: result, options: []) { match, source in
            let label = MarkdownClipboardRegex.group(1, from: match, in: source)
            let href = MarkdownClipboardText.decodeHTMLEntities(MarkdownClipboardRegex.group(2, from: match, in: source))
            return #"<a href="\#(escapeHTMLAttribute(href))">\#(label)</a>"#
        }
        result = MarkdownClipboardRegex.replace(pattern: #"\*\*([^*\n]+)\*\*|__([^_\n]+)__"#, in: result, options: []) { match, source in
            let first = MarkdownClipboardRegex.group(1, from: match, in: source)
            let second = MarkdownClipboardRegex.group(2, from: match, in: source)
            return "<strong>\(first.isEmpty ? second : first)</strong>"
        }
        result = MarkdownClipboardRegex.replace(pattern: #"(?<!\*)\*([^*\n]+)\*(?!\*)|(?<!_)_([^_\n]+)_(?!_)"#, in: result, options: []) { match, source in
            let first = MarkdownClipboardRegex.group(1, from: match, in: source)
            let second = MarkdownClipboardRegex.group(2, from: match, in: source)
            return "<em>\(first.isEmpty ? second : first)</em>"
        }
        return result
    }

    private func escapeHTML(_ text: String) -> String {
        MarkdownClipboardText.escapeHTML(text)
    }

    private func escapeHTMLAttribute(_ text: String) -> String {
        MarkdownClipboardText.escapeHTMLAttribute(text)
    }
}

private struct MarkdownVisiblePlainTextRenderer {
    private let markdown: String

    init(markdown: String) {
        self.markdown = markdown
    }

    func render() -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var rendered: [String] = []
        var index = 0
        var inFence = false
        var skippingFrontMatter = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---"

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if skippingFrontMatter {
                index += 1
                if index > 1, trimmed == "---" || trimmed == "..." {
                    skippingFrontMatter = false
                }
                continue
            }

            if trimmed.hasPrefix("```") {
                inFence.toggle()
                index += 1
                continue
            }

            if inFence {
                rendered.append(line)
                index += 1
                continue
            }

            if isTableSeparator(trimmed) {
                index += 1
                continue
            }

            if trimmed.isEmpty {
                if rendered.last?.isEmpty == false {
                    rendered.append("")
                }
                index += 1
                continue
            }

            rendered.append(visibleLine(from: line))
            index += 1
        }

        return rendered.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func visibleLine(from line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        text = replacing(pattern: #"^#{1,6}\s+"#, in: text, with: "")
        text = replacing(pattern: #"^>\s?"#, in: text, with: "")
        text = replacing(pattern: #"^[-*+]\s+\[[ xX]\]\s+"#, in: text, with: "")
        text = replacing(pattern: #"^[-*+]\s+"#, in: text, with: "")
        text = replacing(pattern: #"^\d+[.)]\s+"#, in: text, with: "")
        if text.contains("|") {
            text = tableText(from: text)
        }
        return visibleInline(text)
    }

    private func tableText(from line: String) -> String {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\t")
    }

    private func visibleInline(_ input: String) -> String {
        var text = input
        text = MarkdownClipboardRegex.replace(pattern: #"\!\[([^\]\n]*)\]\([^)]+\)"#, in: text, options: []) { match, source in
            MarkdownClipboardRegex.group(1, from: match, in: source)
        }
        text = MarkdownClipboardRegex.replace(pattern: #"\[([^\]\n]+)\]\([^)]+\)"#, in: text, options: []) { match, source in
            MarkdownClipboardRegex.group(1, from: match, in: source)
        }
        text = MarkdownClipboardRegex.replace(pattern: #"`([^`\n]+)`"#, in: text, options: []) { match, source in
            MarkdownClipboardRegex.group(1, from: match, in: source)
        }
        text = MarkdownClipboardRegex.replace(pattern: #"\*\*([^*\n]+)\*\*|__([^_\n]+)__"#, in: text, options: []) { match, source in
            let first = MarkdownClipboardRegex.group(1, from: match, in: source)
            let second = MarkdownClipboardRegex.group(2, from: match, in: source)
            return first.isEmpty ? second : first
        }
        text = MarkdownClipboardRegex.replace(pattern: #"(?<!\*)\*([^*\n]+)\*(?!\*)|(?<!_)_([^_\n]+)_(?!_)"#, in: text, options: []) { match, source in
            let first = MarkdownClipboardRegex.group(1, from: match, in: source)
            let second = MarkdownClipboardRegex.group(2, from: match, in: source)
            return first.isEmpty ? second : first
        }
        text = text.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
        return MarkdownClipboardText.decodeHTMLEntities(text)
    }

    private func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("|") else { return false }
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        let cells = trimmed.split(separator: "|", omittingEmptySubsequences: false)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            MarkdownClipboardRegex.firstMatch(
                pattern: #"^:?-{3,}:?$"#,
                in: String(cell).trimmingCharacters(in: .whitespaces),
                options: []
            ) != nil
        }
    }

    private func replacing(pattern: String, in text: String, with replacement: String) -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
}

private enum MarkdownClipboardText {
    static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        let named: [String: String] = [
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&#39;": "'",
            "&apos;": "'",
            "&nbsp;": " "
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        result = MarkdownClipboardRegex.replace(pattern: #"&#x([0-9A-Fa-f]+);"#, in: result) { match, source in
            scalarString(from: MarkdownClipboardRegex.group(1, from: match, in: source), radix: 16)
        }
        result = MarkdownClipboardRegex.replace(pattern: #"&#([0-9]+);"#, in: result) { match, source in
            scalarString(from: MarkdownClipboardRegex.group(1, from: match, in: source), radix: 10)
        }
        return result
    }

    static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func escapeHTMLAttribute(_ text: String) -> String {
        escapeHTML(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func scalarString(from value: String, radix: Int) -> String {
        guard let codePoint = UInt32(value, radix: radix),
              let scalar = UnicodeScalar(codePoint) else {
            return ""
        }
        return String(Character(scalar))
    }
}
