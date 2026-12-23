//
//  MarkdownTypingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral text edits for Markdown typing shortcuts.
//

import Foundation

public struct MarkdownTextEdit: Sendable, Equatable {
    public let range: NSRange
    public let replacement: String
    public let selectedRange: NSRange

    public init(range: NSRange, replacement: String, selectedRange: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selectedRange = selectedRange
    }
}

public enum MarkdownTypingRules {
    public static func edit(
        for text: String,
        affectedRange: NSRange,
        replacement: String,
        configuration: MarkdownCoreConfiguration = .default,
        horizontalRuleFillColumnCount: Int? = nil,
        markup: MarkdownMarkupNode? = nil
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard affectedRange.location <= nsText.length else { return nil }

        let safeRange = NSRange(
            location: min(affectedRange.location, nsText.length),
            length: min(affectedRange.length, max(0, nsText.length - min(affectedRange.location, nsText.length)))
        )
        let insertionLocation = safeRange.location
        func insertionIsInCodeBlock() -> Bool {
            guard text.contains("`") || text.contains("~") else { return false }
            let tree = markup ?? MarkdownParsedDocument.parse(text, configuration: configuration).markup
            return MarkdownDetection.isInsideCodeBlock(location: insertionLocation, markup: tree)
                || isInsideUnclosedCodeFence(in: nsText, location: insertionLocation)
        }

        if replacement == "\t",
           let templateEdit = MarkdownTemplateExpansionRules.edit(for: text, selectedRange: safeRange) {
            return templateEdit
        }

        if replacement == "\t",
           configuration.editingMode == .wysiwyg,
           let tableEdit = MarkdownTableEditingRules.nextCellEdit(for: text, selectedRange: safeRange) {
            return tableEdit
        }

        if replacement.isEmpty,
           configuration.editingMode == .wysiwyg,
           let tableEdit = MarkdownTableEditingRules.deleteEmptyRowEdit(for: text, selectedRange: safeRange) {
            return tableEdit
        }

        if let blockBoundaryEdit = blockBoundaryEdit(
            in: nsText,
            affectedRange: safeRange,
            replacement: replacement,
            matches: {
                if case .latexBlock = $0 { return true }
                if case .imageEmbed = $0 { return true }
                if case .mermaidBlock = $0 { return true }
                return false
            },
            markup: markup
        ) {
            return blockBoundaryEdit
        }

        // A backslash makes the next character literal: `\[`, `\(` and `\{` are not
        // pairs to close.
        if isEscapedInsertion(in: nsText, location: insertionLocation) {
            switch replacement {
            case "[", "(", "{":
                return nil
            default:
                break
            }
        }

        if replacement == ">" && safeRange.length == 0 && !insertionIsInCodeBlock() {
            return arrowReplacementEdit(in: nsText, insertionLocation: insertionLocation)
        }

        if replacement == "[" {
            return bracketEdit(
                in: nsText,
                affectedRange: safeRange,
                insertionLocation: insertionLocation,
                autoClosePairsEnabled: configuration.lists.autoClosePairsEnabled
            )
        }

        if replacement == "(" || replacement == "{" {
            guard configuration.lists.autoClosePairsEnabled else { return nil }
            let close = replacement == "(" ? ")" : "}"
            return autoPairEdit(open: replacement, close: close, affectedRange: safeRange)
        }

        if replacement == "\t" && !insertionIsInCodeBlock() {
            return listIndentEdit(
                in: nsText,
                affectedRange: safeRange,
                insertionLocation: insertionLocation,
                configuration: configuration
            )
        }

        // A space after a lone "-", "+", "*" or "N." at the line start is left as typed:
        // that text already is the Markdown marker. Rewriting it to "\t• " / "\tN. "
        // would turn the line into an indented code block for every other Markdown reader.

        if replacement == "\n" {
            let isInCodeBlock = insertionIsInCodeBlock()
            if !isInCodeBlock,
               let tableHeaderEdit = MarkdownTableEditingRules.completeTableHeaderEdit(
                for: text,
                selectedRange: safeRange
            ) {
                return tableHeaderEdit
            }
            if configuration.editingMode == .wysiwyg,
               let tableCellBreakEdit = MarkdownTableEditingRules.insertCellSoftBreakEdit(
                for: text,
                selectedRange: safeRange
               ) {
                return tableCellBreakEdit
            }
            if configuration.editingMode == .wysiwyg,
               let tableEdit = MarkdownTableEditingRules.insertRowBelowEdit(for: text, selectedRange: safeRange) {
                return tableEdit
            }
            return newlineEdit(
                in: nsText,
                affectedRange: safeRange,
                insertionLocation: insertionLocation,
                isInCodeBlock: isInCodeBlock,
                configuration: configuration,
                horizontalRuleFillColumnCount: horizontalRuleFillColumnCount
            )
        }

        return nil
    }

    public static func backtabEdit(
        for text: String,
        selectedRange: NSRange,
        configuration: MarkdownCoreConfiguration = .default
    ) -> MarkdownTextEdit? {
        guard configuration.lists.helpersEnabled else { return nil }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }

        if configuration.editingMode == .wysiwyg,
           let tableEdit = MarkdownTableEditingRules.previousCellEdit(for: text, selectedRange: selectedRange) {
            return tableEdit
        }

        let caretLocation = min(selectedRange.location, nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: caretLocation, length: 0))
        let line = nsText.substring(with: lineRange)
        let fullLineRange = NSRange(location: 0, length: (line as NSString).length)

        let pattern = #"^([\t ]*)((\d+)\.|[-+*•◦▪])\s"#
        let regex = try? NSRegularExpression(pattern: pattern)
        if let match = regex?.firstMatch(in: line, range: fullLineRange) {
            let whitespaceRange = match.range(at: 1)
            let whitespace = (line as NSString).substring(with: whitespaceRange)
            guard MarkdownListRules.indentLevel(from: whitespace) > 1 else { return nil }
            guard whitespaceRange.length > 0 else { return nil }

            let removeLength: Int
            if whitespace.hasPrefix("\t") {
                removeLength = 1
            } else {
                var count = 0
                for character in whitespace {
                    if character == " ", count < 2 {
                        count += 1
                    } else {
                        break
                    }
                }
                removeLength = count == 0 ? min(2, whitespaceRange.length) : count
            }

            let removalRange = NSRange(
                location: lineRange.location + whitespaceRange.location,
                length: removeLength
            )
            return MarkdownTextEdit(
                range: removalRange,
                replacement: "",
                selectedRange: NSRange(location: max(0, caretLocation - removeLength), length: 0)
            )
        }

        if line.hasPrefix("\t") {
            return MarkdownTextEdit(
                range: NSRange(location: lineRange.location, length: 1),
                replacement: "",
                selectedRange: NSRange(location: max(0, caretLocation - 1), length: 0)
            )
        }

        return nil
    }

    /// Backspace with the caret at the start of a list item's text. In WYSIWYG the
    /// marker is not something the user can point at, so it must never be edited
    /// character by character: a nested item outdents one level, a top-level item
    /// drops its marker and becomes a plain paragraph.
    public static func listItemStartBackspaceEdit(
        for text: String,
        selectedRange: NSRange,
        configuration: MarkdownCoreConfiguration = .default
    ) -> MarkdownTextEdit? {
        guard configuration.lists.helpersEnabled,
              selectedRange.length == 0,
              selectedRange.location != NSNotFound,
              selectedRange.location <= (text as NSString).length,
              !MarkdownDetection.isInsideCodeBlock(location: selectedRange.location, in: text) else {
            return nil
        }

        let nsText = text as NSString
        let lineRange = nsText.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let lineText = nsText.substring(with: lineRange)
        guard let match = MarkdownListRules.listRegex.firstMatch(
            in: lineText,
            range: NSRange(location: 0, length: (lineText as NSString).length)
        ) else {
            return nil
        }
        let contentStart = lineRange.location + NSMaxRange(match.range)
        guard contentStart == selectedRange.location else { return nil }

        let leadingWhitespaceLength = match.range(at: 1).location
        let leadingWhitespace = (lineText as NSString).substring(
            with: NSRange(location: 0, length: leadingWhitespaceLength)
        )
        let outdent = outdentLength(of: leadingWhitespace)
        if outdent > 0 {
            return MarkdownTextEdit(
                range: NSRange(location: lineRange.location, length: outdent),
                replacement: "",
                selectedRange: NSRange(location: contentStart - outdent, length: 0)
            )
        }
        return MarkdownTextEdit(
            range: NSRange(location: lineRange.location, length: NSMaxRange(match.range)),
            replacement: "",
            selectedRange: NSRange(location: lineRange.location, length: 0)
        )
    }

    /// One indentation level is one tab or up to two spaces, as in `MarkdownListRules.indentLevel`.
    private static func outdentLength(of leadingWhitespace: String) -> Int {
        if leadingWhitespace.hasPrefix("\t") { return 1 }
        return min(2, leadingWhitespace.filter { $0 == " " }.count)
    }

    /// Keeps typed text from gluing onto the edge of a block-level latex, image
    /// embed or mermaid atom. This is the one rule inside `edit` that reacts to the
    /// caret position rather than to the typed character, so callers that skip
    /// `edit` for plain characters still need it. Pass the markup of an already
    /// parsed document to avoid parsing the text a second time.
    public static func blockBoundaryEdit(
        for text: String,
        affectedRange: NSRange,
        replacement: String,
        markup: MarkdownMarkupNode? = nil
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard affectedRange.location <= nsText.length else { return nil }
        let safeRange = NSRange(
            location: min(affectedRange.location, nsText.length),
            length: min(affectedRange.length, max(0, nsText.length - min(affectedRange.location, nsText.length)))
        )
        return blockBoundaryEdit(
            in: nsText,
            affectedRange: safeRange,
            replacement: replacement,
            matches: {
                if case .latexBlock = $0 { return true }
                if case .imageEmbed = $0 { return true }
                if case .mermaidBlock = $0 { return true }
                return false
            },
            markup: markup
        )
    }

    private static func blockBoundaryEdit(
        in text: NSString,
        affectedRange: NSRange,
        replacement: String,
        matches: (MarkdownMarkupKind) -> Bool,
        markup: MarkdownMarkupNode? = nil
    ) -> MarkdownTextEdit? {
        guard !replacement.isEmpty, replacement != "\n" else { return nil }
        let nodes = (markup ?? MarkdownParsedDocument.parse(text as String).markup)
            .descendants(includingSelf: true)
            .filter { matches($0.kind) }

        for node in nodes {
            let tokenEnd = NSMaxRange(node.range)

            if affectedRange.location == tokenEnd {
                if tokenEnd < text.length,
                   text.substring(with: NSRange(location: tokenEnd, length: 1)) == "\n" {
                    return MarkdownTextEdit(
                        range: NSRange(location: tokenEnd + 1, length: 0),
                        replacement: replacement,
                        selectedRange: NSRange(location: tokenEnd + 1 + (replacement as NSString).length, length: 0)
                    )
                }

                let insertion = "\n\(replacement)"
                return MarkdownTextEdit(
                    range: affectedRange,
                    replacement: insertion,
                    selectedRange: NSRange(location: affectedRange.location + (insertion as NSString).length, length: 0)
                )
            }

            if affectedRange.location == node.range.location {
                if node.range.location > 0,
                   text.substring(with: NSRange(location: node.range.location - 1, length: 1)) == "\n" {
                    return MarkdownTextEdit(
                        range: NSRange(location: node.range.location - 1, length: 0),
                        replacement: replacement,
                        selectedRange: NSRange(location: node.range.location - 1 + (replacement as NSString).length, length: 0)
                    )
                }

                let insertion = "\(replacement)\n"
                return MarkdownTextEdit(
                    range: affectedRange,
                    replacement: insertion,
                    selectedRange: NSRange(location: affectedRange.location + (replacement as NSString).length, length: 0)
                )
            }
        }

        return nil
    }

    private static func isInsideUnclosedCodeFence(in text: NSString, location: Int) -> Bool {
        let clampedLocation = min(max(location, 0), text.length)
        let prefix = text.substring(to: clampedLocation)
        var activeFence: String?

        for line in prefix.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 3 else { continue }
            let marker: String?
            if trimmed.hasPrefix("```") {
                marker = "```"
            } else if trimmed.hasPrefix("~~~") {
                marker = "~~~"
            } else {
                marker = nil
            }
            guard let marker else { continue }

            if activeFence == nil {
                activeFence = marker
            } else if activeFence == marker {
                activeFence = nil
            }
        }

        return activeFence != nil
    }

    /// Whether the character at `location` is escaped by the backslash before it.
    /// A backslash that is itself escaped (`\\[`) escapes nothing.
    private static func isEscapedInsertion(in text: NSString, location: Int) -> Bool {
        guard location > 0, location <= text.length else { return false }
        var backslashes = 0
        var index = location - 1
        while index >= 0, text.character(at: index) == 0x5C /* backslash */ {
            backslashes += 1
            index -= 1
        }
        return backslashes % 2 == 1
    }

    private static func arrowReplacementEdit(in text: NSString, insertionLocation: Int) -> MarkdownTextEdit? {
        guard insertionLocation > 0 else { return nil }
        let previousCharRange = NSRange(location: insertionLocation - 1, length: 1)
        guard text.substring(with: previousCharRange) == "-" else { return nil }
        // `\-` is a literal hyphen, not half of an arrow.
        guard !isEscapedInsertion(in: text, location: insertionLocation - 1) else { return nil }
        return MarkdownTextEdit(
            range: previousCharRange,
            replacement: "→",
            selectedRange: NSRange(location: insertionLocation, length: 0)
        )
    }

    private static func bracketEdit(
        in text: NSString,
        affectedRange: NSRange,
        insertionLocation: Int,
        autoClosePairsEnabled: Bool
    ) -> MarkdownTextEdit? {
        if insertionLocation > 0 {
            let previousRange = NSRange(location: insertionLocation - 1, length: 1)
            if text.substring(with: previousRange) == "[" {
                let hasAutoCloseBracket = insertionLocation < text.length
                    && text.substring(with: NSRange(location: insertionLocation, length: 1)) == "]"
                let range = hasAutoCloseBracket
                    ? NSRange(location: insertionLocation - 1, length: 2)
                    : affectedRange
                return MarkdownTextEdit(
                    range: range,
                    replacement: hasAutoCloseBracket ? "[[]]" : "[]]",
                    selectedRange: NSRange(location: insertionLocation + 1, length: 0)
                )
            }
        }

        guard autoClosePairsEnabled else { return nil }
        return autoPairEdit(open: "[", close: "]", affectedRange: affectedRange)
    }

    private static func autoPairEdit(open: String, close: String, affectedRange: NSRange) -> MarkdownTextEdit {
        MarkdownTextEdit(
            range: affectedRange,
            replacement: "\(open)\(close)",
            selectedRange: NSRange(location: affectedRange.location + open.utf16.count, length: 0)
        )
    }

    private static func listIndentEdit(
        in text: NSString,
        affectedRange: NSRange,
        insertionLocation: Int,
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownTextEdit? {
        guard configuration.lists.helpersEnabled else { return nil }
        let currentLineRange = text.lineRange(for: NSRange(location: min(insertionLocation, text.length), length: 0))
        let currentLine = text.substring(with: currentLineRange)
        let fullLineRange = NSRange(location: 0, length: (currentLine as NSString).length)
        let isListLine = MarkdownListRules.listRegex.firstMatch(in: currentLine, range: fullLineRange) != nil
        let isDashPrefix = MarkdownListRules.dashNoSpaceRegex.firstMatch(in: currentLine, range: fullLineRange) != nil
        guard isListLine || isDashPrefix else { return nil }
        guard listIndentLevel(in: currentLine) < configuration.lists.maximumNestingLevel else { return nil }

        return MarkdownTextEdit(
            range: NSRange(location: currentLineRange.location, length: 0),
            replacement: "\t",
            selectedRange: NSRange(location: insertionLocation + 1, length: 0)
        )
    }

    private static func newlineEdit(
        in nsText: NSString,
        affectedRange: NSRange,
        insertionLocation: Int,
        isInCodeBlock: Bool,
        configuration: MarkdownCoreConfiguration,
        horizontalRuleFillColumnCount: Int?
    ) -> MarkdownTextEdit? {
        let currentLineRange = nsText.lineRange(for: NSRange(location: min(insertionLocation, nsText.length), length: 0))
        let currentLineWithNewline = nsText.substring(with: currentLineRange)
        let currentLine = currentLineWithNewline.trimmingCharacters(in: .whitespacesAndNewlines)

        if currentLine.range(of: #"^-{3,}$"#, options: .regularExpression) != nil,
           let horizontalRuleFillColumnCount {
            let fullLine = String(repeating: "-", count: max(horizontalRuleFillColumnCount, 3))
            return MarkdownTextEdit(
                range: currentLineRange,
                replacement: "\(fullLine)\n",
                selectedRange: NSRange(location: currentLineRange.location + fullLine.utf16.count + 1, length: 0)
            )
        }

        if currentLine.range(of: #"^```\w*$"#, options: .regularExpression) != nil {
            let textBeforeLine = nsText.substring(to: currentLineRange.location)
            let openingCount = textBeforeLine.components(separatedBy: "```").count - 1
            let afterLineStart = currentLineRange.location + currentLineRange.length
            let hasClosingAfter = afterLineStart < nsText.length
                && nsText.substring(from: afterLineStart).contains("```")
            let lineEnd = currentLineRange.location + max(0, currentLineRange.length - 1)
            let cursorAtLineEnd = affectedRange.location >= lineEnd

            if openingCount.isMultiple(of: 2), cursorAtLineEnd, !hasClosingAfter {
                return MarkdownTextEdit(
                    range: affectedRange,
                    replacement: "\n\n```",
                    selectedRange: NSRange(location: insertionLocation + 1, length: 0)
                )
            }
        }

        guard configuration.lists.helpersEnabled && !isInCodeBlock else { return nil }
        if let blockQuoteEdit = MarkdownBlockQuoteRules.continuationEdit(
            in: nsText,
            currentLineRange: currentLineRange,
            affectedRange: affectedRange
        ) {
            return blockQuoteEdit
        }
        return listContinuationEdit(
            in: nsText,
            currentLineRange: currentLineRange,
            affectedRange: affectedRange,
            maximumNestingLevel: configuration.lists.maximumNestingLevel
        )
    }

    private static func listContinuationEdit(
        in text: NSString,
        currentLineRange: NSRange,
        affectedRange: NSRange,
        maximumNestingLevel: Int
    ) -> MarkdownTextEdit? {
        let listLine = text.substring(with: currentLineRange)
        let fullLineRange = NSRange(location: 0, length: (listLine as NSString).length)
        guard let match = MarkdownListRules.listRegex.firstMatch(in: listLine, range: fullLineRange) else {
            return nil
        }

        let contentStart = match.range.location + match.range.length
        let contentLength = max(0, (listLine as NSString).length - contentStart)
        let contentText = (listLine as NSString)
            .substring(with: NSRange(location: contentStart, length: contentLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if contentText.isEmpty {
            let removalLengthRaw = match.range.location + match.range.length
            let lineEnd = currentLineRange.location + currentLineRange.length
            let hasNewline = currentLineRange.length > 0
                && lineEnd <= text.length
                && text.substring(with: NSRange(location: lineEnd - 1, length: 1)) == "\n"
            let maxBodyLength = hasNewline ? currentLineRange.length - 1 : currentLineRange.length
            let removalLength = min(removalLengthRaw, maxBodyLength)
            return MarkdownTextEdit(
                range: NSRange(location: currentLineRange.location, length: removalLength),
                replacement: "",
                selectedRange: NSRange(location: currentLineRange.location, length: 0)
            )
        }

        guard let prefix = MarkdownListRules.listContinuationPrefix(
            for: listLine,
            maximumNestingLevel: maximumNestingLevel
        ) else { return nil }
        let replacement = "\n\(prefix)"
        return MarkdownTextEdit(
            range: affectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: affectedRange.location + replacement.utf16.count, length: 0)
        )
    }

    private static func listIndentLevel(in line: String) -> Int {
        let fullLineRange = NSRange(location: 0, length: (line as NSString).length)
        let whitespaceRange = MarkdownListRules.leadingWhitespaceRegex
            .firstMatch(in: line, range: fullLineRange)?
            .range ?? NSRange(location: 0, length: 0)
        let whitespace = (line as NSString).substring(with: whitespaceRange)
        return MarkdownListRules.indentLevel(from: whitespace)
    }
}
