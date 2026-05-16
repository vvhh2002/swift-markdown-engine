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
import MarkdownEngineCore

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

    /// A coarse fingerprint of the provider's current state. Returning
    /// a different value invalidates the engine's image cache. Embedders
    /// typically combine the IDs of all known images.
    func fingerprint() -> AnyHashable
}

/// Default provider that never returns images.
public struct NoOpEmbeddedImageProvider: EmbeddedImageProvider {
    public init() {}
    public func image(for reference: EmbeddedImageRequest) -> NSImage? { nil }
    public func fingerprint() -> AnyHashable { 0 }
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

/// Default highlighter that produces no highlighting and supplies a
/// basic system monospace font on a transparent background.
public struct PlainTextSyntaxHighlighter: SyntaxHighlighter {
    public init() {}

    public func codeFont(size: CGFloat) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    public func backgroundColor() -> NSColor {
        NSColor.textBackgroundColor.withAlphaComponent(0)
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
}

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

// MARK: - Event Bus

/// Optional notification-name bridge that lets the editor communicate with
/// surrounding UI without hard-coding any names of its own.
///
/// The engine observes the request notifications it is configured with and
/// posts the response notifications when supplied. Embedders that don't
/// need cross-view formatting commands simply leave every name `nil`.
public struct MarkdownEditorBus: Sendable {
    /// Posted by the host UI to request the engine apply bold styling.
    public var applyBoldRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply italic styling.
    public var applyItalicRequest: Notification.Name?
    /// Posted by the host UI to request the engine toggle inline-code styling.
    public var applyInlineCodeRequest: Notification.Name?
    /// Posted by the host UI to request the engine toggle fenced code-block styling.
    /// Optional `userInfo["language"] as? String` sets the fence language when wrapping.
    public var applyCodeBlockRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply or remove Markdown link styling.
    /// Expected `userInfo["url"] as? String` for applying a link, or
    /// `userInfo["link"] == "remove"` / ``MarkdownLinkEditCommand.remove`` for unlinking.
    public var applyLinkRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply or remove wiki-link styling.
    /// Optional `userInfo["displayName"] as? String` and `userInfo["id"] as? String`
    /// customize the storage fragment. `userInfo["wikiLink"] == "remove"` unlinks.
    public var applyWikiLinkRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply a heading command.
    /// Expected `userInfo["heading"]` as either ``MarkdownHeadingEditCommand``,
    /// `Int`, `"body"`, or `"h1"`...`"h6"`. Legacy `userInfo["level"] as? Int`
    /// remains supported.
    public var applyHeadingRequest: Notification.Name?
    /// Posted by the host UI to request a list formatting command.
    /// Expected `userInfo["command"]` as either ``MarkdownListEditCommand``
    /// or the command's raw string value.
    public var applyListRequest: Notification.Name?
    /// Posted by the host UI to toggle the task-list checkbox under the current selection.
    public var applyTaskCheckboxToggleRequest: Notification.Name?
    /// Posted by the host UI to request a table edit command.
    /// Expected `userInfo["command"]` as either ``MarkdownTableEditCommand``
    /// or the command's raw string value.
    public var applyTableEditRequest: Notification.Name?
    /// Posted by the engine after every selection change with bold state.
    /// User info includes `MarkdownBoldSelectionState.notificationUserInfoKey`
    /// as ``MarkdownBoldSelectionState`` plus the legacy `"isBold" as Bool`.
    public var selectionBoldDidChange: Notification.Name?
    /// Posted by the engine after every selection change with italic state.
    /// User info includes `MarkdownItalicSelectionState.notificationUserInfoKey`
    /// as ``MarkdownItalicSelectionState`` plus the legacy `"isItalic" as Bool`.
    public var selectionItalicDidChange: Notification.Name?
    /// Posted by the engine after every selection change with inline-code state.
    /// User info includes `MarkdownInlineCodeSelectionState.notificationUserInfoKey`
    /// as ``MarkdownInlineCodeSelectionState`` plus the legacy `"isInlineCode" as Bool`.
    public var selectionInlineCodeDidChange: Notification.Name?
    /// Posted by the engine after every selection change with fenced code-block state.
    /// User info includes:
    /// - `MarkdownCodeBlockSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownCodeBlockSelectionState``
    /// - `MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey` as `Bool`
    /// - `MarkdownCodeBlockSelectionState.languageUserInfoKey` as `String`
    public var selectionCodeBlockDidChange: Notification.Name?
    /// Posted by the engine after every selection change with Markdown link state.
    /// User info includes:
    /// - `MarkdownLinkSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownLinkSelectionState``
    /// - `MarkdownLinkSelectionState.isLinkUserInfoKey` as `Bool`
    /// - `MarkdownLinkSelectionState.urlUserInfoKey` as `String`
    /// - `MarkdownLinkSelectionState.textUserInfoKey` as `String`
    public var selectionLinkDidChange: Notification.Name?
    /// Posted by the engine after every selection change with wiki-link state.
    /// User info includes:
    /// - `MarkdownWikiLinkSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownWikiLinkSelectionState``
    /// - `MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey` as `Bool`
    /// - `MarkdownWikiLinkSelectionState.displayNameUserInfoKey` as `String`
    /// - `MarkdownWikiLinkSelectionState.idUserInfoKey` as `String`
    public var selectionWikiLinkDidChange: Notification.Name?
    /// Posted by the engine after every selection change with heading state
    /// for the current selection.
    /// User info includes:
    /// - `MarkdownHeadingSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownHeadingSelectionState``
    /// - `MarkdownHeadingSelectionState.isHeadingUserInfoKey` as `Bool`
    /// - `MarkdownHeadingSelectionState.levelUserInfoKey` as `Int`
    public var selectionHeadingDidChange: Notification.Name?
    /// Posted by the engine after every selection change with list state
    /// for the current selection.
    /// User info includes:
    /// - `MarkdownListSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownListSelectionState``
    /// - `MarkdownListSelectionState.isListUserInfoKey` as `Bool`
    /// - `MarkdownListSelectionState.kindUserInfoKey` as `String`
    public var selectionListDidChange: Notification.Name?
    /// Posted by the engine after every selection change with task-checkbox
    /// availability for the current selection.
    /// User info includes:
    /// - `MarkdownTaskCheckboxAvailability.notificationUserInfoKey` as
    ///   ``MarkdownTaskCheckboxAvailability``
    /// - `MarkdownTaskCheckboxAvailability.canToggleUserInfoKey` as `Bool`
    /// - `MarkdownTaskCheckboxAvailability.isCheckedUserInfoKey` as `Bool`
    public var selectionTaskCheckboxAvailabilityDidChange: Notification.Name?
    /// Posted by the engine after every selection change with table-command
    /// availability for the current selection.
    /// User info includes:
    /// - `MarkdownTableEditAvailability.notificationUserInfoKey` as
    ///   ``MarkdownTableEditAvailability``
    /// - `MarkdownTableEditAvailability.availableCommandsUserInfoKey` as `[String]`
    /// - `MarkdownTableEditAvailability.isInTableUserInfoKey` as `Bool`
    /// - `MarkdownTableEditAvailability.currentColumnAlignmentUserInfoKey` as `String`
    public var selectionTableEditAvailabilityDidChange: Notification.Name?
    /// Posted by the host UI to scroll an in-document find match into view
    /// and highlight all matches. Expected `userInfo["range"] as? NSRange`,
    /// `userInfo["currentIndex"] as? Int`, `userInfo["allRanges"] as? [NSRange]`.
    public var findScrollToRange: Notification.Name?
    /// Posted by the host UI to clear all in-document find highlights.
    public var findClearHighlights: Notification.Name?

    public init(
        applyBoldRequest: Notification.Name? = nil,
        applyItalicRequest: Notification.Name? = nil,
        applyInlineCodeRequest: Notification.Name? = nil,
        applyCodeBlockRequest: Notification.Name? = nil,
        applyLinkRequest: Notification.Name? = nil,
        applyWikiLinkRequest: Notification.Name? = nil,
        applyHeadingRequest: Notification.Name? = nil,
        applyListRequest: Notification.Name? = nil,
        applyTaskCheckboxToggleRequest: Notification.Name? = nil,
        applyTableEditRequest: Notification.Name? = nil,
        selectionBoldDidChange: Notification.Name? = nil,
        selectionItalicDidChange: Notification.Name? = nil,
        selectionInlineCodeDidChange: Notification.Name? = nil,
        selectionCodeBlockDidChange: Notification.Name? = nil,
        selectionLinkDidChange: Notification.Name? = nil,
        selectionWikiLinkDidChange: Notification.Name? = nil,
        selectionHeadingDidChange: Notification.Name? = nil,
        selectionListDidChange: Notification.Name? = nil,
        selectionTaskCheckboxAvailabilityDidChange: Notification.Name? = nil,
        selectionTableEditAvailabilityDidChange: Notification.Name? = nil,
        findScrollToRange: Notification.Name? = nil,
        findClearHighlights: Notification.Name? = nil
    ) {
        self.applyBoldRequest = applyBoldRequest
        self.applyItalicRequest = applyItalicRequest
        self.applyInlineCodeRequest = applyInlineCodeRequest
        self.applyCodeBlockRequest = applyCodeBlockRequest
        self.applyLinkRequest = applyLinkRequest
        self.applyWikiLinkRequest = applyWikiLinkRequest
        self.applyHeadingRequest = applyHeadingRequest
        self.applyListRequest = applyListRequest
        self.applyTaskCheckboxToggleRequest = applyTaskCheckboxToggleRequest
        self.applyTableEditRequest = applyTableEditRequest
        self.selectionBoldDidChange = selectionBoldDidChange
        self.selectionItalicDidChange = selectionItalicDidChange
        self.selectionInlineCodeDidChange = selectionInlineCodeDidChange
        self.selectionCodeBlockDidChange = selectionCodeBlockDidChange
        self.selectionLinkDidChange = selectionLinkDidChange
        self.selectionWikiLinkDidChange = selectionWikiLinkDidChange
        self.selectionHeadingDidChange = selectionHeadingDidChange
        self.selectionListDidChange = selectionListDidChange
        self.selectionTaskCheckboxAvailabilityDidChange = selectionTaskCheckboxAvailabilityDidChange
        self.selectionTableEditAvailabilityDidChange = selectionTableEditAvailabilityDidChange
        self.findScrollToRange = findScrollToRange
        self.findClearHighlights = findClearHighlights
    }

    public static let `default` = MarkdownEditorBus()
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

    public init(
        wikiLinks: any WikiLinkResolver = NoOpWikiLinkResolver(),
        images: any EmbeddedImageProvider = NoOpEmbeddedImageProvider(),
        syntaxHighlighter: any SyntaxHighlighter = PlainTextSyntaxHighlighter(),
        latex: any LatexRenderer = NoOpLatexRenderer(),
        bus: MarkdownEditorBus = .default,
        diagrams: any MermaidDiagramRenderer = NoOpMermaidDiagramRenderer()
    ) {
        self.wikiLinks = wikiLinks
        self.images = images
        self.syntaxHighlighter = syntaxHighlighter
        self.latex = latex
        self.bus = bus
        self.diagrams = diagrams
    }

    public static let `default` = MarkdownEditorServices()
}
