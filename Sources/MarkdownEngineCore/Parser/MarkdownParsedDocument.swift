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

public struct MarkdownParsedDocumentSnapshot: Sendable, Equatable {
    public let document: MarkdownParsedDocument
    public let tokens: [MarkdownToken]
    public let markup: MarkdownMarkupNode
    public let codeTokens: [MarkdownToken]
    public let latexTokens: [MarkdownToken]
    public let blockLatexTokens: [MarkdownToken]
    public let mermaidTokens: [MarkdownToken]
    public let wikiLinkTokens: [MarkdownToken]
    public let imageEmbedTokens: [MarkdownToken]
    public let markdownImageTokens: [MarkdownToken]

    public init(document: MarkdownParsedDocument) {
        self.document = document
        self.tokens = document.tokens
        self.markup = document.markup

        var codeTokens: [MarkdownToken] = []
        var latexTokens: [MarkdownToken] = []
        var blockLatexTokens: [MarkdownToken] = []
        var mermaidTokens: [MarkdownToken] = []
        var wikiLinkTokens: [MarkdownToken] = []
        var imageEmbedTokens: [MarkdownToken] = []
        var markdownImageTokens: [MarkdownToken] = []

        codeTokens.reserveCapacity(document.tokens.count / 2)
        latexTokens.reserveCapacity(document.tokens.count / 4)
        blockLatexTokens.reserveCapacity(document.tokens.count / 4)
        mermaidTokens.reserveCapacity(document.tokens.count / 8)
        wikiLinkTokens.reserveCapacity(document.tokens.count / 4)

        for token in document.tokens {
            switch token.kind {
            case .codeBlock, .inlineCode:
                codeTokens.append(token)
            case .mermaidBlock:
                codeTokens.append(token)
                mermaidTokens.append(token)
            case .inlineLatex:
                latexTokens.append(token)
            case .blockLatex:
                blockLatexTokens.append(token)
            case .wikiLink:
                wikiLinkTokens.append(token)
            case .imageEmbed:
                imageEmbedTokens.append(token)
            case .image:
                markdownImageTokens.append(token)
            default:
                break
            }
        }

        self.codeTokens = codeTokens
        self.latexTokens = latexTokens
        self.blockLatexTokens = blockLatexTokens
        self.mermaidTokens = mermaidTokens
        self.wikiLinkTokens = wikiLinkTokens
        self.imageEmbedTokens = imageEmbedTokens
        self.markdownImageTokens = markdownImageTokens
    }
}

public enum MarkdownDocumentQuery {
    public static func document(
        text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil
    ) -> MarkdownParsedDocument {
        precomputedDocument
            ?? precomputedTokens.map { MarkdownParsedDocument.parse(text, tokens: $0) }
            ?? MarkdownParsedDocument.parse(text)
    }

    public static func snapshot(
        for document: MarkdownParsedDocument
    ) -> MarkdownParsedDocumentSnapshot {
        MarkdownParsedDocumentSnapshot(document: document)
    }

    public static func snapshot(
        for text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil
    ) -> MarkdownParsedDocumentSnapshot {
        MarkdownParsedDocumentSnapshot(
            document: document(
                text: text,
                tokens: precomputedTokens,
                document: precomputedDocument
            )
        )
    }
}
