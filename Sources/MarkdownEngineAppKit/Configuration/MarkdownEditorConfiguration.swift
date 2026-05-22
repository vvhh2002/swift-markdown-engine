//
//  MarkdownEditorConfiguration.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Centralized configuration for the Markdown editor engine.
//
//  This struct exposes every spacing, sizing, and behavior knob that is
//  shared across the engine. The defaults reproduce the historical
//  Nodes-app behavior, so passing `.default` keeps existing rendering
//  pixel-identical. Embedders that want a different look-and-feel can
//  override individual fields without forking the engine.
//

import AppKit
import Foundation
import MarkdownEngineCore

// MARK: - Top-level Configuration

/// All tunable values for the Markdown editor engine grouped by concern.
///
/// The struct is deliberately flat-with-nested-groups: top level holds
/// orthogonal feature areas (markers, code blocks, lists, …), each group
/// owns the values that belong together. Default values are the production
/// defaults used by the Nodes app and have been chosen empirically.
public struct MarkdownEditorConfiguration: Sendable {

    public var theme: MarkdownEditorTheme
    public var services: MarkdownEditorServices
    public var editingMode: MarkdownEditingMode
    public var markers: MarkerStyle
    public var codeBlock: CodeBlockStyle
    public var blockQuote: BlockQuoteStyle
    public var inlineCode: InlineCodeStyle
    public var lists: ListStyle
    public var headings: HeadingStyle
    public var imageEmbed: ImageEmbedStyle
    public var blockLatex: BlockLatexStyle
    public var inlineLatex: InlineLatexStyle
    public var checkbox: CheckboxStyle
    public var link: LinkStyle
    public var paragraph: ParagraphStyle
    public var overscroll: OverscrollPolicy
    public var dragSelection: DragSelectionPolicy
    public var caretReveal: CaretRevealConfiguration
    public var safeAreaInsets: SafeAreaInsets
    public var scrollers: ScrollersPolicy
    public var textInsets: TextInsets
    public var textLayout: TextLayoutPolicy
    public var performance: StylingPerformancePolicy
    public var syntaxExtensions: MarkdownSyntaxExtensionOptions
    public var sourcePreviews: MarkdownSourcePreviewOptions

    public init(
        theme: MarkdownEditorTheme = .default,
        services: MarkdownEditorServices = .default,
        editingMode: MarkdownEditingMode = .source,
        markers: MarkerStyle = .default,
        codeBlock: CodeBlockStyle = .default,
        blockQuote: BlockQuoteStyle = .default,
        inlineCode: InlineCodeStyle = .default,
        lists: ListStyle = .default,
        headings: HeadingStyle = .default,
        imageEmbed: ImageEmbedStyle = .default,
        blockLatex: BlockLatexStyle = .default,
        inlineLatex: InlineLatexStyle = .default,
        checkbox: CheckboxStyle = .default,
        link: LinkStyle = .default,
        paragraph: ParagraphStyle = .default,
        overscroll: OverscrollPolicy = .default,
        dragSelection: DragSelectionPolicy = .default,
        caretReveal: CaretRevealConfiguration = .default,
        safeAreaInsets: SafeAreaInsets = .default,
        scrollers: ScrollersPolicy = .default,
        textInsets: TextInsets = .default,
        textLayout: TextLayoutPolicy = .default,
        performance: StylingPerformancePolicy = .default,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default,
        sourcePreviews: MarkdownSourcePreviewOptions = .disabled
    ) {
        self.theme = theme
        self.services = services
        self.editingMode = editingMode
        self.markers = markers
        self.codeBlock = codeBlock
        self.blockQuote = blockQuote
        self.inlineCode = inlineCode
        self.lists = lists
        self.headings = headings
        self.imageEmbed = imageEmbed
        self.blockLatex = blockLatex
        self.inlineLatex = inlineLatex
        self.checkbox = checkbox
        self.link = link
        self.paragraph = paragraph
        self.overscroll = overscroll
        self.dragSelection = dragSelection
        self.caretReveal = caretReveal
        self.safeAreaInsets = safeAreaInsets
        self.scrollers = scrollers
        self.textInsets = textInsets
        self.textLayout = textLayout
        self.performance = performance
        self.syntaxExtensions = syntaxExtensions
        self.sourcePreviews = sourcePreviews
    }

    public static let `default` = MarkdownEditorConfiguration()

    public var coreConfiguration: MarkdownCoreConfiguration {
        MarkdownCoreConfiguration(
            editingMode: editingMode,
            markers: markers,
            codeBlock: codeBlock,
            blockQuote: blockQuote,
            inlineCode: inlineCode,
            lists: lists,
            headings: headings,
            imageEmbed: imageEmbed,
            blockLatex: blockLatex,
            inlineLatex: inlineLatex,
            checkbox: checkbox,
            link: link,
            paragraph: paragraph,
            performance: performance,
            overscroll: overscroll,
            dragSelection: dragSelection,
            caretReveal: caretReveal,
            safeAreaInsets: safeAreaInsets,
            scrollers: scrollers,
            textInsets: textInsets,
            textLayout: textLayout,
            syntaxExtensions: syntaxExtensions,
            sourcePreviews: sourcePreviews
        )
    }
}
