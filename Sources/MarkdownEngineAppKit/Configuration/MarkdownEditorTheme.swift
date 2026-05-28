//
//  MarkdownEditorTheme.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Color palette for the Markdown editor engine.
//
//  All user-visible colors used by the engine are routed through this
//  struct. Defaults map to system colors so the editor adapts to light/
//  dark mode automatically. Embedders that want a custom palette (for
//  example, a sepia or high-contrast preset) can replace any subset of
//  the colors without touching engine source files.
//

import AppKit
import Foundation
import MarkdownEngineCore

// MARK: - Theme

/// Color palette consumed by the Markdown editor engine.
///
/// Every color the engine puts on screen is read from this struct, so a
/// single override is enough to retheme the entire editor. The defaults
/// reproduce a system-native macOS look using `NSColor` dynamic system
/// colors, so light/dark-mode switching keeps working without extra code.
public struct MarkdownEditorTheme: Sendable {

    // MARK: Text colors

    /// Foreground color for plain body text and the typing caret.
    public var bodyText: NSColor
    /// Foreground color for de-emphasized text and most syntax markers.
    /// Defaults to `secondaryLabelColor` so it tracks the system style.
    public var mutedText: NSColor
    /// Foreground color for content the engine wants to deemphasize further
    /// than `mutedText` — for example, broken wiki-links.
    public var disabledText: NSColor
    /// Foreground color for heading marker glyphs (`#`, `##`, …).
    public var headingMarker: NSColor

    // MARK: Links

    /// Foreground color for hyperlinks that resolve to an URL.
    public var link: NSColor
    /// Foreground color for incomplete `[text]` patterns (no URL yet).
    public var incompleteLink: NSColor

    // MARK: Element backgrounds / strokes

    public var inlineCodeText: NSColor
    public var inlineCodeBackground: NSColor
    public var codeBlockBackground: NSColor
    public var blockQuoteBackground: NSColor
    public var blockQuoteBar: NSColor
    public var tableBorder: NSColor
    public var tableHeaderBackground: NSColor
    public var tableAlternateRowBackground: NSColor
    public var horizontalRule: NSColor
    public var highlightBackground: NSColor
    /// Uses `NSFontDescriptor.TraitKey.weight`'s -1...1 range.
    public var tableHeaderFontWeight: CGFloat

    // MARK: Find / search highlights

    /// Background color used to highlight all matches when the user is
    /// running an in-document search.
    ///
    /// The default is `.systemYellow` so embedders that don't customize
    /// this still get a sensible result. Apps with their own brand color
    /// (for example, the Nodes app uses its custom yellow) should override
    /// this to match their palette.
    public var findMatchHighlight: NSColor
    /// Background color used to highlight the currently-focused match
    /// during in-document search. Typically a stronger version of
    /// ``findMatchHighlight``.
    public var findCurrentMatchHighlight: NSColor

    // MARK: Canvas

    /// Background color for editor-owned AppKit surfaces such as line-number
    /// gutters. The host SwiftUI view may also paint this color behind the
    /// editor, but AppKit ruler views need an explicit fill to avoid exposing
    /// scroll-view internals.
    public var editorBackground: NSColor

    // MARK: LaTeX rendering

    /// Foreground color used when rendering LaTeX formulas in light mode.
    public var latexLightModeText: NSColor
    /// Foreground color used when rendering LaTeX formulas in dark mode.
    public var latexDarkModeText: NSColor

    // MARK: Strikethrough / decoration

    /// Stroke color used for strikethrough decorations
    /// (e.g. completed task list items, horizontal rules).
    public var strikethroughColor: NSColor

    // MARK: Init

    public init(
        bodyText: NSColor = .labelColor,
        mutedText: NSColor = .secondaryLabelColor,
        disabledText: NSColor = .tertiaryLabelColor,
        headingMarker: NSColor = .gray,
        link: NSColor = .linkColor,
        incompleteLink: NSColor = .systemBlue,
        inlineCodeText: NSColor = .labelColor,
        inlineCodeBackground: NSColor = .controlBackgroundColor,
        codeBlockBackground: NSColor = .controlBackgroundColor,
        blockQuoteBackground: NSColor = .clear,
        blockQuoteBar: NSColor = .secondaryLabelColor,
        tableBorder: NSColor = .separatorColor,
        tableHeaderBackground: NSColor = NSColor.separatorColor.withAlphaComponent(0.10),
        tableAlternateRowBackground: NSColor = .clear,
        horizontalRule: NSColor = .separatorColor,
        highlightBackground: NSColor = NSColor.systemYellow.withAlphaComponent(0.35),
        tableHeaderFontWeight: CGFloat = 0.4,
        findMatchHighlight: NSColor = .systemYellow,
        findCurrentMatchHighlight: NSColor = .systemYellow,
        editorBackground: NSColor = .textBackgroundColor,
        latexLightModeText: NSColor = .black,
        latexDarkModeText: NSColor = .white,
        strikethroughColor: NSColor = .labelColor
    ) {
        self.bodyText = bodyText
        self.mutedText = mutedText
        self.disabledText = disabledText
        self.headingMarker = headingMarker
        self.link = link
        self.incompleteLink = incompleteLink
        self.inlineCodeText = inlineCodeText
        self.inlineCodeBackground = inlineCodeBackground
        self.codeBlockBackground = codeBlockBackground
        self.blockQuoteBackground = blockQuoteBackground
        self.blockQuoteBar = blockQuoteBar
        self.tableBorder = tableBorder
        self.tableHeaderBackground = tableHeaderBackground
        self.tableAlternateRowBackground = tableAlternateRowBackground
        self.horizontalRule = horizontalRule
        self.highlightBackground = highlightBackground
        self.tableHeaderFontWeight = tableHeaderFontWeight
        self.findMatchHighlight = findMatchHighlight
        self.findCurrentMatchHighlight = findCurrentMatchHighlight
        self.editorBackground = editorBackground
        self.latexLightModeText = latexLightModeText
        self.latexDarkModeText = latexDarkModeText
        self.strikethroughColor = strikethroughColor
    }

    /// System-native palette built from `NSColor` dynamic system colors.
    ///
    /// Use this if you want the engine to look like a stock macOS
    /// `NSTextView`. It's also the default when no theme is supplied.
    public static let `default` = MarkdownEditorTheme()
}
