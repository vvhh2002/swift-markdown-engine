//
//  MarkdownSourcePreviewRequest.swift
//  MarkdownEngineCore
//
//  Source-mode preview descriptors for rich Markdown constructs.
//

import Foundation

public enum MarkdownSourcePreviewKind: Sendable, Equatable {
    case markdownImage(MarkdownImageRequest)
    case embeddedImage(EmbeddedImageRequest)
    case htmlMedia(MarkdownHTMLMediaRequest)
    case mermaidDiagram(MermaidDiagramRequest)
    case latexBlock(source: String)
    case latexInline(source: String)
    case table(columns: [MarkdownTableColumn])
    case htmlBlock
    case htmlInline(tagName: String)
}

public struct MarkdownSourcePreviewRequest: Sendable, Equatable {
    public let id: String
    public let kind: MarkdownSourcePreviewKind
    public let sourceRange: NSRange
    public let contentRange: NSRange?
    public let placement: MarkdownSourcePreviewPlacement
    public let label: String
    public let accessibilityLabel: String

    public init(
        id: String,
        kind: MarkdownSourcePreviewKind,
        sourceRange: NSRange,
        contentRange: NSRange? = nil,
        placement: MarkdownSourcePreviewPlacement = .aboveSource,
        label: String = MarkdownSourcePreviewOptions.localizedDefaultLabel,
        accessibilityLabel: String
    ) {
        self.id = id
        self.kind = kind
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.placement = placement
        self.label = label
        self.accessibilityLabel = accessibilityLabel
    }
}
