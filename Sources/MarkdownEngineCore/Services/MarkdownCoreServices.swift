//
//  MarkdownCoreServices.swift
//  MarkdownEngineCore
//
//  Platform-neutral service boundaries used by parser and styling-plan code.
//

import Foundation

// MARK: - Wiki Links

/// Resolves a wiki-link's display name to a stable storage identifier.
///
/// The core stores wiki-links as `[[Name|<id>]]` and displays them as
/// `[[Name]]`. The resolver maps a display name and document range to an
/// embedder-owned identifier.
public protocol WikiLinkResolver: Sendable {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution?
}

/// The result of resolving a wiki-link.
public struct WikiLinkResolution: Sendable, Equatable {
    public let id: String
    public let exists: Bool

    public init(id: String, exists: Bool) {
        self.id = id
        self.exists = exists
    }
}

/// Default resolver that never resolves anything.
public struct NoOpWikiLinkResolver: WikiLinkResolver {
    public init() {}
    public func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? { nil }
}

// MARK: - Syntax Highlighting

/// Platform-neutral syntax highlighting. The core returns token kinds and
/// ranges only; platform targets map token kinds to colors and fonts.
public protocol SyntaxHighlightingService: Sendable {
    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan]
}

public struct SyntaxHighlightSpan: Sendable, Equatable {
    public let range: NSRange
    public let tokenKind: String

    public init(range: NSRange, tokenKind: String) {
        self.range = range
        self.tokenKind = tokenKind
    }
}

/// Default syntax highlighter that emits no spans.
public struct NoOpSyntaxHighlightingService: SyntaxHighlightingService {
    public init() {}
    public func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] { [] }
}
