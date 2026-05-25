//
//  MarkdownEditorServices.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Protocols and default implementations for engine-side dependencies.
//
//  The Markdown editor engine resolves wiki-links, syntax highlighting,
//  LaTeX rendering, and embedded image lookup through these protocols.
//  Embedders supply the concrete implementations; the engine never
//  reaches into the host app for any of these concerns.
//

import AppKit
import Foundation
@_exported import MarkdownEngineCore

// MARK: - Embedded Images

/// Loads an `NSImage` for an `![[...]]` embed reference.
///
/// The engine parses `![[name|optional-id|optional-width]]` into a
/// reference and asks the provider for an image. The provider decides
/// where the image actually lives (filesystem, remote, asset catalog).
public protocol EmbeddedImageProvider: Sendable {
    /// Returns an image for the given reference, or `nil` if no image
    /// is available.
    func image(for reference: EmbeddedImageRequest) -> NSImage?

    /// Returns an image for a standard Markdown image reference
    /// (`![alt](source)` or `![alt][id]`), or `nil` if unavailable.
    func image(for reference: MarkdownImageRequest) -> NSImage?

    /// A coarse fingerprint of the provider's current state. Returning
    /// a different value invalidates the engine's image cache. Embedders
    /// typically combine the IDs of all known images.
    func fingerprint() -> AnyHashable

    /// Optional notification posted when previously unavailable images may
    /// now be available. The editor observes this to restyle async providers.
    var imageDidChangeNotification: Notification.Name? { get }
}

/// Default provider that never returns images.
public struct NoOpEmbeddedImageProvider: EmbeddedImageProvider {
    public init() {}
    public func image(for reference: EmbeddedImageRequest) -> NSImage? { nil }
    public func image(for reference: MarkdownImageRequest) -> NSImage? { nil }
    public func fingerprint() -> AnyHashable { 0 }
}

public extension EmbeddedImageProvider {
    func image(for reference: MarkdownImageRequest) -> NSImage? { nil }
    var imageDidChangeNotification: Notification.Name? { nil }
}

// MARK: - Syntax Highlighting

/// Provides code-block font, background color, and syntax highlighting.
public protocol SyntaxHighlighter: Sendable {
    /// Monospace font used for fenced code blocks at the requested size.
    func codeFont(size: CGFloat) -> NSFont

    /// Background color used to fill code-block paragraphs. The engine
    /// also uses this color to detect which fragments are code blocks
    /// when drawing custom backgrounds.
    func backgroundColor() -> NSColor

    /// Highlight `code` written in `language`. Return an attributed string
    /// whose attributes carry per-token foreground colors. Return `nil` if
    /// no highlighting is available for this language.
    func highlight(code: String, language: String?) -> NSAttributedString?

    /// Notification name posted when the highlighter's appearance source
    /// changes (light/dark mode flip, theme switch). The engine subscribes
    /// to this notification so it can invalidate cached attributes.
    /// Return `nil` if the highlighter never changes after construction.
    var appearanceDidChangeNotification: Notification.Name? { get }
}

/// Default highlighter that produces no token colors and supplies a
/// basic system monospace font on a native code-block background.
public struct PlainTextSyntaxHighlighter: SyntaxHighlighter {
    public init() {}

    public func codeFont(size: CGFloat) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    public func backgroundColor() -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(calibratedWhite: isDark ? 0.13 : 0.95, alpha: 1.0)
        }
    }

    public func highlight(code: String, language: String?) -> NSAttributedString? {
        nil
    }

    public var appearanceDidChangeNotification: Notification.Name? { nil }
}

// MARK: - LaTeX

/// Renders LaTeX formulas to images for inline display.
public protocol LatexRenderer: Sendable {
    /// Render `latex` at the requested font size, optionally tinted by `theme`.
    /// - Returns: A rendered result, or `nil` if the renderer cannot produce
    ///   an image (unsupported syntax, missing dependency, …).
    func render(latex: String, fontSize: CGFloat, theme: MarkdownEditorTheme) -> LatexRenderResult?
}

/// Output of a LaTeX render call.
public struct LatexRenderResult: Sendable {
    public let image: NSImage
    public let size: CGSize
    /// Distance from the image's bottom edge to its visual baseline.
    /// Used to align inline math with the surrounding text.
    public let baselineOffset: CGFloat

    public init(image: NSImage, size: CGSize, baselineOffset: CGFloat) {
        self.image = image
        self.size = size
        self.baselineOffset = baselineOffset
    }
}

/// Default renderer that ignores LaTeX entirely. The engine falls back to
/// rendering the source text when this is in use.
public struct NoOpLatexRenderer: LatexRenderer {
    public init() {}
    public func render(latex: String, fontSize: CGFloat, theme: MarkdownEditorTheme) -> LatexRenderResult? { nil }
}

// MARK: - Mermaid Diagrams

/// Renders Mermaid fenced blocks to images for inline editor display.
public protocol MermaidDiagramRenderer: Sendable {
    func render(diagram: MermaidDiagramRequest, theme: MarkdownEditorTheme) -> MermaidRenderResult?
    func fingerprint() -> AnyHashable
    var renderDidChangeNotification: Notification.Name? { get }
}

public typealias MarkdownDiagramRenderer = MermaidDiagramRenderer

/// Output of a Mermaid render call.
public struct MermaidRenderResult: Sendable {
    public let image: NSImage
    public let size: CGSize

    public init(image: NSImage, size: CGSize) {
        self.image = image
        self.size = size
    }
}

/// Default renderer that leaves Mermaid source visible.
public struct NoOpMermaidDiagramRenderer: MermaidDiagramRenderer {
    public init() {}
    public func render(diagram: MermaidDiagramRequest, theme: MarkdownEditorTheme) -> MermaidRenderResult? { nil }
}

public extension MermaidDiagramRenderer {
    func fingerprint() -> AnyHashable { 0 }
    var renderDidChangeNotification: Notification.Name? { nil }
}

// MARK: - Services Container

/// Bundles every external service the engine needs.
///
/// Held by ``MarkdownEditorConfiguration/services``. The engine reads its
/// dependencies exclusively from this container; embedders inject the
/// implementations they want.
public struct MarkdownEditorServices: Sendable {
    public var wikiLinks: any WikiLinkResolver
    public var images: any EmbeddedImageProvider
    public var syntaxHighlighter: any SyntaxHighlighter
    public var latex: any LatexRenderer
    public var bus: MarkdownEditorBus
    public var diagrams: any MermaidDiagramRenderer
    public var completions: any MarkdownCompletionProvider
    public var emoji: any EmojiShortcodeResolver
    public var imagePaths: any MarkdownImagePathResolver

    public init(
        wikiLinks: any WikiLinkResolver = NoOpWikiLinkResolver(),
        images: any EmbeddedImageProvider = NoOpEmbeddedImageProvider(),
        syntaxHighlighter: any SyntaxHighlighter = PlainTextSyntaxHighlighter(),
        latex: any LatexRenderer = NoOpLatexRenderer(),
        bus: MarkdownEditorBus = .default,
        diagrams: any MermaidDiagramRenderer = NoOpMermaidDiagramRenderer(),
        completions: any MarkdownCompletionProvider = NoOpMarkdownCompletionProvider(),
        emoji: any EmojiShortcodeResolver = NoOpEmojiShortcodeResolver(),
        imagePaths: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver()
    ) {
        self.wikiLinks = wikiLinks
        self.images = images
        self.syntaxHighlighter = syntaxHighlighter
        self.latex = latex
        self.bus = bus
        self.diagrams = diagrams
        self.completions = completions
        self.emoji = emoji
        self.imagePaths = imagePaths
    }

    public static let `default` = MarkdownEditorServices()
}
