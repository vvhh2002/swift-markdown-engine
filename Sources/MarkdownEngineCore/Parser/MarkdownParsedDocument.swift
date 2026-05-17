//
//  MarkdownParsedDocument.swift
//  MarkdownEngineCore
//
//  Shared parser result backed by the platform-neutral markup tree.
//

import Foundation

public struct MarkdownParsedDocument: Sendable, Equatable {
    public let text: String
    public let tokens: [MarkdownToken]
    public let markup: MarkdownMarkupNode
    public let model: MarkdownDocumentModel

    public init(
        text: String,
        tokens: [MarkdownToken],
        markup: MarkdownMarkupNode,
        model: MarkdownDocumentModel? = nil
    ) {
        self.text = text
        self.tokens = tokens
        self.markup = markup
        self.model = model ?? MarkdownDocumentModel.build(from: text, markup: markup)
    }

    public static func parse(_ text: String) -> MarkdownParsedDocument {
        let markup = MarkdownMarkupParser.parse(text)
        return MarkdownParsedDocument(
            text: text,
            tokens: MarkdownTokenCompatibility.tokens(from: markup),
            markup: markup,
            model: MarkdownDocumentModel.build(from: text, markup: markup)
        )
    }

    public static func parse(_ text: String, tokens precomputedTokens: [MarkdownToken]) -> MarkdownParsedDocument {
        parse(text)
    }

    public func activeNodeIDs(forTokenIndices tokenIndices: Set<Int>) -> Set<MarkdownMarkupNodeID> {
        guard !tokenIndices.isEmpty else { return [] }
        return Set(markup.descendants(includingSelf: true).compactMap { node in
            guard let tokenIndex = node.tokenIndex,
                  tokenIndices.contains(tokenIndex) else {
                return nil
            }
            return node.markupID
        })
    }
}
