//
//  MarkdownParsedDocument.swift
//  MarkdownEngineCore
//
//  Shared parser result backed by the platform-neutral markup tree.
//

import Foundation

enum MarkdownParsedDocumentMemo {
    private struct Key: Hashable {
        let text: String
        let syntaxExtensions: MarkdownSyntaxExtensionOptions
    }

    private static let lock = NSLock()
    private static let capacity = 4
    private static var documents: [Key: MarkdownParsedDocument] = [:]
    private static var recency: [Key] = []

    static func store(
        _ parsedDocument: MarkdownParsedDocument,
        syntaxExtensions: MarkdownSyntaxExtensionOptions
    ) {
        let key = Key(text: parsedDocument.text, syntaxExtensions: syntaxExtensions)
        lock.lock()
        documents[key] = parsedDocument
        promote(key)
        trim()
        lock.unlock()
    }

    static func document(
        for sourceText: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions
    ) -> MarkdownParsedDocument? {
        let key = Key(text: sourceText, syntaxExtensions: syntaxExtensions)
        lock.lock()
        defer { lock.unlock() }
        guard let document = documents[key] else {
            return nil
        }
        promote(key)
        return document
    }

    private static func promote(_ key: Key) {
        if let index = recency.firstIndex(of: key) {
            recency.remove(at: index)
        }
        recency.append(key)
    }

    private static func trim() {
        while recency.count > capacity {
            let expired = recency.removeFirst()
            documents[expired] = nil
        }
    }
}

public struct MarkdownParsedDocument: Sendable, Equatable {
    public let text: String
    public let syntaxExtensions: MarkdownSyntaxExtensionOptions
    public let tokens: [MarkdownToken]
    public let markup: MarkdownMarkupNode
    public let model: MarkdownDocumentModel
    public let frontMatter: MarkdownFrontMatter?

    public init(
        text: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default,
        tokens: [MarkdownToken],
        markup: MarkdownMarkupNode,
        model: MarkdownDocumentModel? = nil,
        frontMatter: MarkdownFrontMatter? = nil
    ) {
        self.text = text
        self.syntaxExtensions = syntaxExtensions
        self.tokens = tokens
        self.markup = markup
        self.model = model ?? MarkdownDocumentModel.build(from: text, markup: markup)
        self.frontMatter = frontMatter ?? markup.frontMatter(in: text)
    }

    public func matches(
        text: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions
    ) -> Bool {
        self.text == text && self.syntaxExtensions == syntaxExtensions
    }

    public static func parse(
        _ text: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownParsedDocument {
        if let document = MarkdownParsedDocumentMemo.document(
            for: text,
            syntaxExtensions: syntaxExtensions
        ) {
            return document
        }

        let markup = MarkdownMarkupParser.parse(text, syntaxExtensions: syntaxExtensions)
        let document = MarkdownParsedDocument(
            text: text,
            syntaxExtensions: syntaxExtensions,
            tokens: MarkdownTokenCompatibility.tokens(from: markup),
            markup: markup,
            model: MarkdownDocumentModel.build(from: text, markup: markup)
        )
        MarkdownParsedDocumentMemo.store(document, syntaxExtensions: syntaxExtensions)
        return document
    }

    public static func parse(
        _ text: String,
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownParsedDocument {
        parse(text, syntaxExtensions: configuration.syntaxExtensions)
    }

    public static func parse(
        _ text: String,
        tokens precomputedTokens: [MarkdownToken],
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownParsedDocument {
        if let document = MarkdownParsedDocumentMemo.document(
            for: text,
            syntaxExtensions: syntaxExtensions
        ) {
            return document
        }

        let markup = MarkdownMarkupParser.parse(
            text,
            tokens: precomputedTokens,
            syntaxExtensions: syntaxExtensions
        )
        let document = MarkdownParsedDocument(
            text: text,
            syntaxExtensions: syntaxExtensions,
            tokens: syntaxExtensions == .default ? precomputedTokens : MarkdownTokenCompatibility.tokens(from: markup),
            markup: markup,
            model: MarkdownDocumentModel.build(from: text, markup: markup)
        )
        MarkdownParsedDocumentMemo.store(document, syntaxExtensions: syntaxExtensions)
        return document
    }

    public static func parse(
        _ text: String,
        tokens precomputedTokens: [MarkdownToken],
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownParsedDocument {
        parse(text, tokens: precomputedTokens, syntaxExtensions: configuration.syntaxExtensions)
    }

    public static func sourceIdentityPlaceholder(
        _ text: String,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default,
        model: MarkdownDocumentModel? = nil
    ) -> MarkdownParsedDocument {
        let documentModel = model ?? MarkdownDocumentModel.sourceIdentityPlaceholder(from: text)
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        let sourceRange = documentModel.sourceMap.sourceRange(for: fullRange)
        let markup = MarkdownMarkupNode(
            kind: .document,
            range: fullRange,
            sourceRange: sourceRange
        )
        return MarkdownParsedDocument(
            text: text,
            syntaxExtensions: syntaxExtensions,
            tokens: [],
            markup: markup,
            model: documentModel
        )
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
        document precomputedDocument: MarkdownParsedDocument? = nil,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownParsedDocument {
        if let precomputedDocument,
           precomputedDocument.matches(text: text, syntaxExtensions: syntaxExtensions) {
            return precomputedDocument
        }
        if let precomputedTokens {
            return MarkdownParsedDocument.parse(
                text,
                tokens: precomputedTokens,
                syntaxExtensions: syntaxExtensions
            )
        }
        return MarkdownParsedDocument.parse(text, syntaxExtensions: syntaxExtensions)
    }

    public static func document(
        text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil,
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownParsedDocument {
        self.document(
            text: text,
            tokens: precomputedTokens,
            document: precomputedDocument,
            syntaxExtensions: configuration.syntaxExtensions
        )
    }

    public static func snapshot(
        for document: MarkdownParsedDocument
    ) -> MarkdownParsedDocumentSnapshot {
        MarkdownParsedDocumentSnapshot(document: document)
    }

    public static func snapshot(
        for text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default
    ) -> MarkdownParsedDocumentSnapshot {
        MarkdownParsedDocumentSnapshot(
            document: document(
                text: text,
                tokens: precomputedTokens,
                document: precomputedDocument,
                syntaxExtensions: syntaxExtensions
            )
        )
    }

    public static func snapshot(
        for text: String,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil,
        configuration: MarkdownCoreConfiguration
    ) -> MarkdownParsedDocumentSnapshot {
        snapshot(
            for: text,
            tokens: precomputedTokens,
            document: precomputedDocument,
            syntaxExtensions: configuration.syntaxExtensions
        )
    }
}
