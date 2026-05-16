//
//  MarkdownParsedDocument.swift
//  MarkdownEngineCore
//
//  Shared parser result for code that needs both source tokens and the
//  platform-neutral markup tree.
//

import Foundation

public struct MarkdownParsedDocument: Sendable, Equatable {
    public let text: String
    public let tokens: [MarkdownToken]
    public let markup: MarkdownMarkupNode

    public init(text: String, tokens: [MarkdownToken], markup: MarkdownMarkupNode) {
        self.text = text
        self.tokens = tokens
        self.markup = markup
    }

    public static func parse(_ text: String) -> MarkdownParsedDocument {
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        return parse(text, tokens: tokens)
    }

    public static func parse(_ text: String, tokens precomputedTokens: [MarkdownToken]) -> MarkdownParsedDocument {
        MarkdownParsedDocument(
            text: text,
            tokens: precomputedTokens,
            markup: MarkdownMarkupParser.parse(text, tokens: precomputedTokens)
        )
    }
}
