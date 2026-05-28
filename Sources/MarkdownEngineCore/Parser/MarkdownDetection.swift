//
//  MarkdownDetection.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Helper checks for questions like "is the cursor inside code or LaTeX?"
// and "which Markdown part is currently active?".
import Foundation

public enum MarkdownDetection {

    // MARK: - Active Token Indices

    public static func computeActiveTokenIndices(
        selectionRange: NSRange,
        tokens: [MarkdownToken],
        in text: NSString
    ) -> Set<Int> {
        var indices: Set<Int> = []
        let caretLocation = selectionRange.location
        for (index, token) in tokens.enumerated() {
            let start = token.range.location
            let end = NSMaxRange(token.range)
            if selectionRange.length > 0 && (token.kind == .inlineLatex || token.kind == .blockLatex) && NSIntersectionRange(selectionRange, token.range).length > 0 {
                indices.insert(index)
                continue
            }
            if caretLocation >= start && caretLocation < end {
                indices.insert(index)
                continue
            }
            if caretLocation == end {
                let lastIndex = end - 1
                if lastIndex >= start && lastIndex < text.length {
                    let lastChar = text.substring(with: NSRange(location: lastIndex, length: 1))
                    if lastChar != "\n" {
                        indices.insert(index)
                    }
                }
            }
        }
        return indices
    }

    public static func computeActiveTokenIndices(
        selectionRange: NSRange,
        markup: MarkdownMarkupNode,
        in text: NSString
    ) -> Set<Int> {
        var indices: Set<Int> = []
        let caretLocation = selectionRange.location
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex else { continue }
            let start = node.range.location
            let end = NSMaxRange(node.range)
            if selectionRange.length > 0,
               node.kind.isLatex,
               NSIntersectionRange(selectionRange, node.range).length > 0 {
                indices.insert(tokenIndex)
                continue
            }
            if caretLocation >= start && caretLocation < end {
                indices.insert(tokenIndex)
                continue
            }
            if caretLocation == end {
                let lastIndex = end - 1
                if lastIndex >= start && lastIndex < text.length {
                    let lastChar = text.substring(with: NSRange(location: lastIndex, length: 1))
                    if lastChar != "\n" {
                        indices.insert(tokenIndex)
                    }
                }
            }
        }
        return indices
    }

    public static func computeActiveNodeIDs(
        selectionRange: NSRange,
        markup: MarkdownMarkupNode,
        in text: NSString
    ) -> Set<MarkdownMarkupNodeID> {
        var ids: Set<MarkdownMarkupNodeID> = []
        let caretLocation = selectionRange.location
        for node in markup.descendants(includingSelf: true) {
            let start = node.range.location
            let end = NSMaxRange(node.range)
            if selectionRange.length > 0,
               node.kind.isLatex,
               NSIntersectionRange(selectionRange, node.range).length > 0 {
                ids.insert(node.markupID)
                continue
            }
            if caretLocation >= start && caretLocation < end {
                ids.insert(node.markupID)
                continue
            }
            if caretLocation == end {
                let lastIndex = end - 1
                if lastIndex >= start && lastIndex < text.length {
                    let lastChar = text.substring(with: NSRange(location: lastIndex, length: 1))
                    if lastChar != "\n" {
                        ids.insert(node.markupID)
                    }
                }
            }
        }
        return ids
    }

    // MARK: - Code Block Detection

    /// Convenience API: reuses the shared parsed-document memo when available.
    /// UI hot paths should still pass precomputed markup or token slices.
    public static func isInsideCodeBlock(range: NSRange, in text: String) -> Bool {
        isInsideCodeBlock(range: range, markup: MarkdownParsedDocument.parse(text).markup)
    }

    public static func isInsideCodeBlock(location: Int, in text: String) -> Bool {
        isInsideCodeBlock(range: NSRange(location: location, length: 0), in: text)
    }

    public static func isInsideCodeBlock(range: NSRange, markup: MarkdownMarkupNode) -> Bool {
        markup.descendants(includingSelf: true).contains { node in
            node.kind.suppressesInlineParsing
                && rangeIntersectsOrContainsCaret(range, node.range)
        }
    }

    public static func isInsideCodeBlock(location: Int, markup: MarkdownMarkupNode) -> Bool {
        isInsideCodeBlock(range: NSRange(location: location, length: 0), markup: markup)
    }

    /// Fast: uses pre-parsed tokens
    public static func isInsideCodeBlock(range: NSRange, codeTokens: [MarkdownToken]) -> Bool {
        guard !codeTokens.isEmpty else { return false }
        for token in codeTokens {
            let start = token.range.location
            let end = start + token.range.length
            if range.length == 0 {
                if range.location >= start && range.location <= end { return true }
            } else {
                if range.location < end && range.location + range.length > start { return true }
            }
        }
        return false
    }

    public static func isInsideCodeBlock(location: Int, codeTokens: [MarkdownToken]) -> Bool {
        isInsideCodeBlock(range: NSRange(location: location, length: 0), codeTokens: codeTokens)
    }

    public static func isInsideCodeBlock(range: NSRange, codeNodes: [MarkdownMarkupNode]) -> Bool {
        guard !codeNodes.isEmpty else { return false }
        for node in codeNodes {
            guard node.kind.suppressesInlineParsing else { continue }
            if rangeIntersectsOrContainsCaret(range, node.range) { return true }
        }
        return false
    }

    public static func isInsideCodeBlock(location: Int, codeNodes: [MarkdownMarkupNode]) -> Bool {
        isInsideCodeBlock(range: NSRange(location: location, length: 0), codeNodes: codeNodes)
    }

    // MARK: - LaTeX Detection

    public static func isInsideLatex(location: Int, in text: String) -> Bool {
        isInsideLatex(location: location, markup: MarkdownParsedDocument.parse(text).markup)
    }

    public static func isInsideLatex(location: Int, markup: MarkdownMarkupNode) -> Bool {
        markup.descendants(includingSelf: true).contains { node in
            node.kind.isLatex && location >= node.range.location && location <= NSMaxRange(node.range)
        }
    }

    public static func isInsideLatex(location: Int, latexTokens: [MarkdownToken]) -> Bool {
        guard !latexTokens.isEmpty else { return false }
        for token in latexTokens {
            let start = token.range.location
            let end = start + token.range.length
            if location >= start && location <= end { return true }
        }
        return false
    }

    public static func isInsideLatex(location: Int, latexNodes: [MarkdownMarkupNode]) -> Bool {
        guard !latexNodes.isEmpty else { return false }
        for node in latexNodes where node.kind.isLatex {
            let start = node.range.location
            let end = start + node.range.length
            if location >= start && location <= end { return true }
        }
        return false
    }

    public static func isInsideInlineLatex(range: NSRange, in text: String) -> Bool {
        isInsideInlineLatex(range: range, markup: MarkdownParsedDocument.parse(text).markup)
    }

    public static func isInsideInlineLatex(location: Int, in text: String) -> Bool {
        isInsideInlineLatex(range: NSRange(location: location, length: 0), in: text)
    }

    public static func isInsideInlineLatex(range: NSRange, markup: MarkdownMarkupNode) -> Bool {
        markup.descendants(includingSelf: true).contains { node in
            guard case .latexInline = node.kind else { return false }
            return rangeIntersectsOrContainsCaret(range, node.range)
        }
    }

    public static func isInsideInlineLatex(location: Int, markup: MarkdownMarkupNode) -> Bool {
        isInsideInlineLatex(range: NSRange(location: location, length: 0), markup: markup)
    }

    public static func isInsideInlineLatex(range: NSRange, latexTokens: [MarkdownToken]) -> Bool {
        guard !latexTokens.isEmpty else { return false }
        for token in latexTokens {
            let start = token.range.location
            let end = start + token.range.length
            if range.length == 0 {
                if range.location >= start && range.location <= end { return true }
            } else {
                if range.location < end && range.location + range.length > start { return true }
            }
        }
        return false
    }

    public static func isInsideInlineLatex(location: Int, latexTokens: [MarkdownToken]) -> Bool {
        isInsideInlineLatex(range: NSRange(location: location, length: 0), latexTokens: latexTokens)
    }

    private static func rangeIntersectsOrContainsCaret(_ range: NSRange, _ nodeRange: NSRange) -> Bool {
        let start = nodeRange.location
        let end = NSMaxRange(nodeRange)
        if range.length == 0 {
            return range.location >= start && range.location <= end
        }
        return range.location < end && NSMaxRange(range) > start
    }
}

private extension MarkdownMarkupKind {
    var isLatex: Bool {
        switch self {
        case .latexBlock, .latexInline:
            return true
        default:
            return false
        }
    }

    var suppressesInlineParsing: Bool {
        switch self {
        case .codeBlock, .mermaidBlock, .latexBlock, .inlineCode, .thematicBreak, .htmlBlock,
             .yamlFrontMatter, .tocMarker, .pageBreak:
            return true
        default:
            return false
        }
    }
}
