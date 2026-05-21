//
//  EditorRenderPipeline.swift
//  MarkdownEngineCore
//
//  Platform-neutral render planning for the model-first editor path.
//

import Foundation

public enum EditorRenderLayerKind: String, Sendable, Equatable {
    case text
    case attributes
    case overlay
    case layout
}

public struct EditorRenderLayer: Sendable, Equatable {
    public let id: String
    public let kind: EditorRenderLayerKind
    public let storageRange: NSRange?
    public let displayRange: NSRange?
    public let styles: [MarkdownStyleValue]
    public let metadata: [String: String]

    public init(
        id: String,
        kind: EditorRenderLayerKind,
        storageRange: NSRange? = nil,
        displayRange: NSRange? = nil,
        styles: [MarkdownStyleValue] = [],
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.storageRange = storageRange
        self.displayRange = displayRange
        self.styles = styles
        self.metadata = metadata
    }
}

public struct EditorRenderContext: Sendable {
    public let sourceText: String
    public let displayText: String
    public let displayState: MarkdownDisplayState
    public let document: MarkdownParsedDocument
    public let activeTokenIndices: Set<Int>
    public let scopedStorageRanges: [NSRange]?
    public let invalidation: EditorRenderInvalidation

    public init(
        sourceText: String,
        displayText: String,
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>,
        scopedStorageRanges: [NSRange]?,
        invalidation: EditorRenderInvalidation
    ) {
        self.sourceText = sourceText
        self.displayText = displayText
        self.displayState = displayState
        self.document = document
        self.activeTokenIndices = activeTokenIndices
        self.scopedStorageRanges = scopedStorageRanges
        self.invalidation = invalidation
    }
}

public protocol EditorRenderExtension: Sendable {
    func renderLayers(for context: EditorRenderContext) -> [EditorRenderLayer]
}

public struct EditorRenderPlan: Sendable, Equatable {
    public let sourceText: String
    public let displayText: String
    public let displayState: MarkdownDisplayState
    public let document: MarkdownParsedDocument
    public let activeTokenIndices: Set<Int>
    public let scopedStorageRanges: [NSRange]?
    public let styledRanges: [StyledRangePlan]
    public let renderLayers: [EditorRenderLayer]
    public let invalidation: EditorRenderInvalidation

    public init(
        sourceText: String,
        displayText: String,
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>,
        scopedStorageRanges: [NSRange]?,
        styledRanges: [StyledRangePlan],
        renderLayers: [EditorRenderLayer] = [],
        invalidation: EditorRenderInvalidation = .full
    ) {
        self.sourceText = sourceText
        self.displayText = displayText
        self.displayState = displayState
        self.document = document
        self.activeTokenIndices = activeTokenIndices
        self.scopedStorageRanges = scopedStorageRanges
        self.styledRanges = styledRanges
        self.renderLayers = renderLayers
        self.invalidation = invalidation
    }

    public var usesProjectedDisplay: Bool {
        sourceText != displayText || displayState.mode == .wysiwyg
    }

    public func displayApplicationRanges(fallbackFullRange: NSRange? = nil) -> [NSRange] {
        if let scopedStorageRanges, !scopedStorageRanges.isEmpty {
            let displayRanges = scopedStorageRanges.flatMap {
                displayState.displayRanges(intersectingStorageRange: $0)
            }
            return Self.normalized(displayRanges)
        }

        switch invalidation {
        case .none:
            return []
        case .full:
            return fallbackFullRange.map { [$0] }
                ?? [NSRange(location: 0, length: (displayText as NSString).length)]
        case .storageRanges(let storageRanges):
            return Self.normalized(storageRanges.flatMap {
                displayState.displayRanges(intersectingStorageRange: $0)
            })
        case .displayRanges(let displayRanges):
            return Self.normalized(displayRanges)
        }
    }

    private static func normalized(_ ranges: [NSRange]) -> [NSRange] {
        let sorted = ranges
            .filter { $0.location != NSNotFound && $0.length > 0 }
            .sorted { lhs, rhs in
                lhs.location == rhs.location ? lhs.length < rhs.length : lhs.location < rhs.location
            }
        guard !sorted.isEmpty else { return [] }

        var result: [NSRange] = []
        for range in sorted {
            guard let last = result.last else {
                result.append(range)
                continue
            }
            if range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSRange(
                    location: last.location,
                    length: max(NSMaxRange(last), NSMaxRange(range)) - last.location
                )
            } else {
                result.append(range)
            }
        }
        return result
    }
}

public enum EditorRenderPipeline {
    public static func makePlan(
        state: EditorState,
        scopedStorageRanges: [NSRange]? = nil,
        invalidation: EditorRenderInvalidation = .full,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil,
        renderExtensions: [any EditorRenderExtension] = []
    ) -> EditorRenderPlan {
        makePlan(
            displayState: state.displayState,
            activeTokenIndices: state.activeTokenIndices,
            document: state.parsedDocument,
            scopedStorageRanges: scopedStorageRanges,
            invalidation: invalidation,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter,
            renderExtensions: renderExtensions
        )
    }

    public static func makePlan(
        text: String,
        activeTokenIndices: Set<Int> = [],
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil,
        scopedStorageRanges: [NSRange]? = nil,
        invalidation: EditorRenderInvalidation = .full,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil,
        renderExtensions: [any EditorRenderExtension] = []
    ) -> EditorRenderPlan {
        let document = precomputedDocument
            ?? precomputedTokens.map { MarkdownParsedDocument.parse(text, tokens: $0, configuration: configuration) }
            ?? MarkdownParsedDocument.parse(text, configuration: configuration)
        let displayState = identityDisplayState(
            text: text,
            document: document,
            activeTokenIndices: activeTokenIndices
        )
        let styledRanges = MarkdownStylePlanner.makePlan(
            document: document,
            activeTokenIndices: activeTokenIndices,
            scopedRanges: scopedStorageRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
        let renderLayers = makeRenderLayers(
            sourceText: text,
            displayText: text,
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokenIndices,
            scopedStorageRanges: scopedStorageRanges,
            invalidation: invalidation,
            renderExtensions: renderExtensions
        )
        return EditorRenderPlan(
            sourceText: text,
            displayText: text,
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokenIndices,
            scopedStorageRanges: scopedStorageRanges,
            styledRanges: styledRanges,
            renderLayers: renderLayers,
            invalidation: invalidation
        )
    }

    public static func makePlan(
        displayState: MarkdownDisplayState,
        activeTokenIndices: Set<Int>? = nil,
        tokens precomputedTokens: [MarkdownToken]? = nil,
        document precomputedDocument: MarkdownParsedDocument? = nil,
        scopedStorageRanges: [NSRange]? = nil,
        invalidation: EditorRenderInvalidation = .full,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil,
        renderExtensions: [any EditorRenderExtension] = []
    ) -> EditorRenderPlan {
        let sourceText = displayState.storage
        let document = precomputedDocument
            ?? precomputedTokens.map { MarkdownParsedDocument.parse(sourceText, tokens: $0, configuration: configuration) }
            ?? MarkdownParsedDocument.parse(sourceText, configuration: configuration)
        let activeTokens = activeTokenIndices ?? displayState.activeTokenIndices
        let styledRanges = MarkdownStylePlanner.makePlan(
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokens,
            scopedRanges: scopedStorageRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
        let renderLayers = makeRenderLayers(
            sourceText: sourceText,
            displayText: displayState.display,
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokens,
            scopedStorageRanges: scopedStorageRanges,
            invalidation: invalidation,
            renderExtensions: renderExtensions
        )
        return EditorRenderPlan(
            sourceText: sourceText,
            displayText: displayState.display,
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokens,
            scopedStorageRanges: scopedStorageRanges,
            styledRanges: styledRanges,
            renderLayers: renderLayers,
            invalidation: invalidation
        )
    }

    private static func makeRenderLayers(
        sourceText: String,
        displayText: String,
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>,
        scopedStorageRanges: [NSRange]?,
        invalidation: EditorRenderInvalidation,
        renderExtensions: [any EditorRenderExtension]
    ) -> [EditorRenderLayer] {
        guard !renderExtensions.isEmpty else { return [] }
        let context = EditorRenderContext(
            sourceText: sourceText,
            displayText: displayText,
            displayState: displayState,
            document: document,
            activeTokenIndices: activeTokenIndices,
            scopedStorageRanges: scopedStorageRanges,
            invalidation: invalidation
        )
        return renderExtensions.flatMap { $0.renderLayers(for: context) }
    }

    private static func identityDisplayState(
        text: String,
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>
    ) -> MarkdownDisplayState {
        let length = (text as NSString).length
        let segments: [MarkdownDisplaySegment]
        if length > 0 {
            let range = NSRange(location: 0, length: length)
            segments = [
                MarkdownDisplaySegment(
                    displayRange: range,
                    storageRange: range,
                    kind: .text
                )
            ]
        } else {
            segments = []
        }
        return MarkdownDisplayState(
            mode: .source,
            storage: text,
            display: text,
            segments: segments,
            activeTokenIndices: activeTokenIndices,
            documentModel: document.model
        )
    }
}

public extension EditorSession {
    func makeRenderPlan(
        scopedStorageRanges: [NSRange]? = nil,
        invalidation: EditorRenderInvalidation = .full,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil,
        renderExtensions: [any EditorRenderExtension] = []
    ) -> EditorRenderPlan {
        EditorRenderPipeline.makePlan(
            state: state,
            scopedStorageRanges: scopedStorageRanges,
            invalidation: invalidation,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter,
            renderExtensions: renderExtensions
        )
    }
}
