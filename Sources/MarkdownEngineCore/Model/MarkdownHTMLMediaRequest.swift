//
//  MarkdownHTMLMediaRequest.swift
//  MarkdownEngineCore
//
//  Safe, non-executing metadata for raw HTML media tags.
//

import Foundation

public enum MarkdownHTMLMediaKind: String, Sendable, Equatable, CaseIterable {
    case audio
    case video
    case iframe
}

public struct MarkdownHTMLMediaRequest: Sendable, Equatable {
    public let kind: MarkdownHTMLMediaKind
    public let source: String
    public let title: String?

    public init(kind: MarkdownHTMLMediaKind, source: String, title: String? = nil) {
        self.kind = kind
        self.source = source
        self.title = title
    }
}

public struct MarkdownHTMLMediaRenderRequest: Sendable, Equatable {
    public let media: MarkdownHTMLMediaRequest

    public init(media: MarkdownHTMLMediaRequest) {
        self.media = media
    }
}
