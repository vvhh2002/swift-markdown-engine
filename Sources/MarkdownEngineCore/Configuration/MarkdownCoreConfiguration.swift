//
//  MarkdownCoreConfiguration.swift
//  MarkdownEngineCore
//
//  Platform-neutral editor configuration values.
//

import CoreGraphics
import Foundation

/// Platform-neutral configuration consumed by core parsing, planning, and
/// editing rules. Platform targets wrap this with their own themes and
/// renderer services.
public struct MarkdownCoreConfiguration: Sendable {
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
    public var performance: StylingPerformancePolicy
    public var overscroll: OverscrollPolicy
    public var dragSelection: DragSelectionPolicy
    public var caretReveal: CaretRevealConfiguration
    public var safeAreaInsets: SafeAreaInsets
    public var scrollers: ScrollersPolicy
    public var textInsets: TextInsets
    public var textLayout: TextLayoutPolicy
    public var syntaxExtensions: MarkdownSyntaxExtensionOptions
    public var sourcePreviews: MarkdownSourcePreviewOptions

    public init(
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
        performance: StylingPerformancePolicy = .default,
        overscroll: OverscrollPolicy = .default,
        dragSelection: DragSelectionPolicy = .default,
        caretReveal: CaretRevealConfiguration = .default,
        safeAreaInsets: SafeAreaInsets = .default,
        scrollers: ScrollersPolicy = .default,
        textInsets: TextInsets = .default,
        textLayout: TextLayoutPolicy = .default,
        syntaxExtensions: MarkdownSyntaxExtensionOptions = .default,
        sourcePreviews: MarkdownSourcePreviewOptions = .disabled
    ) {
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
        self.performance = performance
        self.overscroll = overscroll
        self.dragSelection = dragSelection
        self.caretReveal = caretReveal
        self.safeAreaInsets = safeAreaInsets
        self.scrollers = scrollers
        self.textInsets = textInsets
        self.textLayout = textLayout
        self.syntaxExtensions = syntaxExtensions
        self.sourcePreviews = sourcePreviews
    }

    public static let `default` = MarkdownCoreConfiguration()
}

public enum MarkdownSourcePreviewPlacement: Sendable, Equatable, Hashable {
    case aboveSource
    case belowSource
}

public struct MarkdownSourcePreviewOptions: Sendable, Equatable, Hashable {
    /// Host-app Localizable.strings key used when no explicit preview label is provided.
    public static let defaultLabelLocalizationKey = "MarkdownSourcePreview.Label"
    /// English fallback for hosts that do not provide a localized preview label.
    public static let defaultLabelFallback = "Preview"

    public var isEnabled: Bool
    public var images: Bool
    public var diagrams: Bool
    public var tables: Bool
    public var html: Bool
    public var latex: Bool
    public var placement: MarkdownSourcePreviewPlacement
    public var label: String

    /// Default label resolved from Bundle.main so apps can localize the tab title
    /// without having to override every MarkdownSourcePreviewOptions instance.
    public static var localizedDefaultLabel: String {
        Bundle.main.localizedString(
            forKey: defaultLabelLocalizationKey,
            value: defaultLabelFallback,
            table: nil
        )
    }

    public init(
        isEnabled: Bool = false,
        images: Bool = true,
        diagrams: Bool = true,
        tables: Bool = true,
        html: Bool = true,
        latex: Bool = true,
        placement: MarkdownSourcePreviewPlacement = .aboveSource,
        label: String = MarkdownSourcePreviewOptions.localizedDefaultLabel
    ) {
        self.isEnabled = isEnabled
        self.images = images
        self.diagrams = diagrams
        self.tables = tables
        self.html = html
        self.latex = latex
        self.placement = placement
        self.label = label
    }

    public static var disabled: MarkdownSourcePreviewOptions {
        MarkdownSourcePreviewOptions(isEnabled: false)
    }

    public static var all: MarkdownSourcePreviewOptions {
        MarkdownSourcePreviewOptions(isEnabled: true)
    }
}

public struct MarkdownSyntaxExtensionOptions: Sendable, Equatable, Hashable {
    public var highlight: Bool
    public var subscriptText: Bool
    public var superscriptText: Bool
    public var emojiShortcodes: Bool
    public var rawHtmlStyling: Bool

    public init(
        highlight: Bool = true,
        subscriptText: Bool = true,
        superscriptText: Bool = true,
        emojiShortcodes: Bool = true,
        rawHtmlStyling: Bool = true
    ) {
        self.highlight = highlight
        self.subscriptText = subscriptText
        self.superscriptText = superscriptText
        self.emojiShortcodes = emojiShortcodes
        self.rawHtmlStyling = rawHtmlStyling
    }

    public static let `default` = MarkdownSyntaxExtensionOptions()
    public static let disabled = MarkdownSyntaxExtensionOptions(
        highlight: false,
        subscriptText: false,
        superscriptText: false,
        emojiShortcodes: false,
        rawHtmlStyling: false
    )
}

// MARK: - Text layout

public enum MarkdownLineWrappingMode: Sendable, Equatable {
    case wrap
    case noWrap
}

public struct TextLayoutPolicy: Sendable, Equatable {
    public var lineWrapping: MarkdownLineWrappingMode
    public var showsLineNumbers: Bool
    public var lineNumberGutterWidth: CGFloat

    public init(
        lineWrapping: MarkdownLineWrappingMode = .wrap,
        showsLineNumbers: Bool = false,
        lineNumberGutterWidth: CGFloat = 44
    ) {
        self.lineWrapping = lineWrapping
        self.showsLineNumbers = showsLineNumbers
        self.lineNumberGutterWidth = lineNumberGutterWidth
    }

    public static let `default` = TextLayoutPolicy()
    public static let lineNumbers = TextLayoutPolicy(showsLineNumbers: true)
    public static let noWrap = TextLayoutPolicy(lineWrapping: .noWrap)
}

// MARK: - Scroll bars

/// Scroll bar visibility. Default: vertical only, autohide on.
public struct ScrollersPolicy: Sendable {
    public var hasVerticalScroller: Bool
    public var hasHorizontalScroller: Bool
    public var autohidesScrollers: Bool

    public init(
        hasVerticalScroller: Bool = true,
        hasHorizontalScroller: Bool = false,
        autohidesScrollers: Bool = true
    ) {
        self.hasVerticalScroller = hasVerticalScroller
        self.hasHorizontalScroller = hasHorizontalScroller
        self.autohidesScrollers = autohidesScrollers
    }

    public static let `default` = ScrollersPolicy()
    public static let hidden = ScrollersPolicy(hasVerticalScroller: false, hasHorizontalScroller: false)
    public static let vertical = ScrollersPolicy(hasVerticalScroller: true, hasHorizontalScroller: false)
    public static let both = ScrollersPolicy(hasVerticalScroller: true, hasHorizontalScroller: true)
    public static let alwaysVisible = ScrollersPolicy(hasVerticalScroller: true, autohidesScrollers: false)
}

// MARK: - Text insets

/// Margins inside the text view. Platform adapters map this to the native
/// text container inset API.
public struct TextInsets: Sendable {
    public var horizontal: CGFloat
    public var vertical: CGFloat

    public init(horizontal: CGFloat = 0, vertical: CGFloat = 0) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    public static let `default` = TextInsets()
}

// MARK: - Caret reveal

/// Platform-neutral selection reveal strategies. Platform adapters translate
/// these into native scroll view movements.
public enum MarkdownCaretRevealPolicy: Sendable, Equatable {
    /// Do not scroll. Used for direct mouse/touch placement when the user
    /// already chose a visible point.
    case none

    /// Keep the caret inside a comfortable edge band using the smallest
    /// possible scroll delta.
    case minimal(edgePaddingLines: Int)

    /// Place the caret near the configured jump anchor, usually the center of
    /// the visible editor.
    case center

    /// Keep nearby visible carets stable, but center far-away jumps.
    case centerIfFarAway(edgePaddingLines: Int)
}

public struct CaretRevealConfiguration: Sendable, Equatable {
    /// Line-count component of the safe edge band used by minimal reveal.
    public var edgePaddingLines: Int

    /// Lower bound for the safe edge band, as a fraction of the visible height.
    public var minimumEdgePaddingFraction: CGFloat

    /// Upper bound for the safe edge band, as a fraction of the visible height.
    public var maximumEdgePaddingFraction: CGFloat

    /// If the caret is farther than this fraction of the viewport from the
    /// visible center, `centerIfFarAway` behaves like `center`.
    public var centerIfFarAwayViewportFraction: CGFloat

    /// Vertical anchor for jump-style reveals. `0.5` is centered; smaller
    /// values place the caret slightly higher.
    public var jumpAnchorFraction: CGFloat

    public init(
        edgePaddingLines: Int = 3,
        minimumEdgePaddingFraction: CGFloat = 0.15,
        maximumEdgePaddingFraction: CGFloat = 0.25,
        centerIfFarAwayViewportFraction: CGFloat = 0.45,
        jumpAnchorFraction: CGFloat = 0.5
    ) {
        self.edgePaddingLines = edgePaddingLines
        self.minimumEdgePaddingFraction = minimumEdgePaddingFraction
        self.maximumEdgePaddingFraction = maximumEdgePaddingFraction
        self.centerIfFarAwayViewportFraction = centerIfFarAwayViewportFraction
        self.jumpAnchorFraction = jumpAnchorFraction
    }

    public static let `default` = CaretRevealConfiguration()

    public var minimalPolicy: MarkdownCaretRevealPolicy {
        .minimal(edgePaddingLines: edgePaddingLines)
    }

    public var centerIfFarAwayPolicy: MarkdownCaretRevealPolicy {
        .centerIfFarAway(edgePaddingLines: edgePaddingLines)
    }
}

public enum CaretRevealPlanner {
    public static func clampedRange(_ range: NSRange, documentLength: Int) -> NSRange {
        guard range.location != NSNotFound else {
            return NSRange(location: 0, length: 0)
        }
        let location = min(max(range.location, 0), documentLength)
        let length = min(max(range.length, 0), max(0, documentLength - location))
        return NSRange(location: location, length: length)
    }

    public static func queryRange(for range: NSRange, documentLength: Int) -> NSRange {
        guard documentLength > 0 else {
            return NSRange(location: 0, length: 0)
        }
        if range.length > 0 {
            return range
        }
        let caretLocation = min(max(range.location, 0), documentLength)
        let queryLocation = caretLocation < documentLength ? caretLocation : max(0, documentLength - 1)
        return NSRange(location: queryLocation, length: 1)
    }

    public static func targetY(
        for policy: MarkdownCaretRevealPolicy,
        caretRect: CGRect,
        currentY: CGFloat,
        visibleHeight: CGFloat,
        lineHeight: CGFloat,
        configuration: CaretRevealConfiguration
    ) -> CGFloat? {
        switch policy {
        case .none:
            return nil
        case .center:
            return centeredRevealTargetY(
                caretRect: caretRect,
                visibleHeight: visibleHeight,
                configuration: configuration
            )
        case .minimal(let edgePaddingLines):
            return minimalRevealTargetY(
                caretRect: caretRect,
                currentY: currentY,
                visibleHeight: visibleHeight,
                lineHeight: lineHeight,
                edgePaddingLines: edgePaddingLines,
                configuration: configuration
            )
        case .centerIfFarAway(let edgePaddingLines):
            let visibleTop = currentY
            let visibleBottom = currentY + visibleHeight
            let visibleMidY = currentY + (visibleHeight / 2)
            let farAway = caretRect.maxY < visibleTop
                || caretRect.minY > visibleBottom
                || abs(caretRect.midY - visibleMidY) > visibleHeight * configuration.centerIfFarAwayViewportFraction
            if farAway {
                return centeredRevealTargetY(
                    caretRect: caretRect,
                    visibleHeight: visibleHeight,
                    configuration: configuration
                )
            }
            return minimalRevealTargetY(
                caretRect: caretRect,
                currentY: currentY,
                visibleHeight: visibleHeight,
                lineHeight: lineHeight,
                edgePaddingLines: edgePaddingLines,
                configuration: configuration
            )
        }
    }

    public static func edgePadding(
        visibleHeight: CGFloat,
        lineHeight: CGFloat,
        edgePaddingLines: Int,
        configuration: CaretRevealConfiguration
    ) -> CGFloat {
        let linePadding = max(0, lineHeight * CGFloat(max(edgePaddingLines, 0)))
        let minimumFraction = min(max(configuration.minimumEdgePaddingFraction, 0), 0.9)
        let maximumFraction = min(max(configuration.maximumEdgePaddingFraction, minimumFraction), 0.9)
        let minimumPadding = visibleHeight * minimumFraction
        let maximumPadding = visibleHeight * maximumFraction
        let halfViewportLimit = max(0, (visibleHeight / 2) - 1)
        return min(max(linePadding, minimumPadding), maximumPadding, halfViewportLimit)
    }

    public static func debugName(for policy: MarkdownCaretRevealPolicy) -> String {
        switch policy {
        case .none:
            return "none"
        case .minimal:
            return "minimal"
        case .center:
            return "center"
        case .centerIfFarAway:
            return "centerIfFarAway"
        }
    }

    private static func centeredRevealTargetY(
        caretRect: CGRect,
        visibleHeight: CGFloat,
        configuration: CaretRevealConfiguration
    ) -> CGFloat {
        let anchor = min(max(configuration.jumpAnchorFraction, 0.05), 0.95)
        return caretRect.midY - (visibleHeight * anchor)
    }

    private static func minimalRevealTargetY(
        caretRect: CGRect,
        currentY: CGFloat,
        visibleHeight: CGFloat,
        lineHeight: CGFloat,
        edgePaddingLines: Int,
        configuration: CaretRevealConfiguration
    ) -> CGFloat? {
        let padding = edgePadding(
            visibleHeight: visibleHeight,
            lineHeight: lineHeight,
            edgePaddingLines: edgePaddingLines,
            configuration: configuration
        )
        let safeTop = currentY + padding
        let safeBottom = currentY + visibleHeight - padding
        if caretRect.minY < safeTop {
            return caretRect.minY - padding
        }
        if caretRect.maxY > safeBottom {
            return caretRect.maxY + padding - visibleHeight
        }
        return nil
    }
}

// MARK: - Marker visibility

public struct MarkerStyle: Sendable {
    public var hiddenMarkerFontSize: CGFloat
    public var inlineCodeMarkerAlpha: CGFloat
    public var findMatchHighlightAlpha: CGFloat

    public init(
        hiddenMarkerFontSize: CGFloat = 0.1,
        inlineCodeMarkerAlpha: CGFloat = 0.5,
        findMatchHighlightAlpha: CGFloat = 0.65
    ) {
        self.hiddenMarkerFontSize = hiddenMarkerFontSize
        self.inlineCodeMarkerAlpha = inlineCodeMarkerAlpha
        self.findMatchHighlightAlpha = findMatchHighlightAlpha
    }

    public static let `default` = MarkerStyle()
}

// MARK: - Code blocks

public struct CodeBlockStyle: Sendable {
    public var fontSizeScale: CGFloat
    public var paragraphSpacing: CGFloat
    public var horizontalIndent: CGFloat
    public var continuousBackground: Bool

    public init(
        fontSizeScale: CGFloat = 0.85,
        paragraphSpacing: CGFloat = 2.0,
        horizontalIndent: CGFloat = 12.0,
        continuousBackground: Bool = true
    ) {
        self.fontSizeScale = fontSizeScale
        self.paragraphSpacing = paragraphSpacing
        self.horizontalIndent = horizontalIndent
        self.continuousBackground = continuousBackground
    }

    public static let `default` = CodeBlockStyle()
}

// MARK: - Blockquotes

public struct BlockQuoteStyle: Sendable {
    public var indentPerLevel: CGFloat
    public var extraLineHeight: CGFloat

    public init(indentPerLevel: CGFloat = 18.0, extraLineHeight: CGFloat = 2.0) {
        self.indentPerLevel = indentPerLevel
        self.extraLineHeight = extraLineHeight
    }

    public static let `default` = BlockQuoteStyle()
}

// MARK: - Inline code

public struct InlineCodeStyle: Sendable {
    public var fontSizeScale: CGFloat

    public init(fontSizeScale: CGFloat = 0.85) {
        self.fontSizeScale = fontSizeScale
    }

    public static let `default` = InlineCodeStyle()
}

// MARK: - Lists

public struct ListStyle: Sendable {
    public var helpersEnabled: Bool
    public var autoClosePairsEnabled: Bool
    public var indentPerLevel: CGFloat
    public var maximumNestingLevel: Int
    public var extraLineHeight: CGFloat

    public init(
        helpersEnabled: Bool = true,
        autoClosePairsEnabled: Bool = true,
        indentPerLevel: CGFloat = 27.5,
        maximumNestingLevel: Int = 3,
        extraLineHeight: CGFloat = 2
    ) {
        self.helpersEnabled = helpersEnabled
        self.autoClosePairsEnabled = autoClosePairsEnabled
        self.indentPerLevel = indentPerLevel
        self.maximumNestingLevel = maximumNestingLevel
        self.extraLineHeight = extraLineHeight
    }

    public static let `default` = ListStyle()
}

// MARK: - Headings

public struct HeadingStyle: Sendable {
    public var fontMultipliers: [CGFloat]
    public var topSpacingEm: [CGFloat]

    public init(
        fontMultipliers: [CGFloat] = [2.0, 1.5, 1.17, 1.0, 0.83, 0.67],
        topSpacingEm: [CGFloat] = [0.35, 0.30, 0.25, 0.20, 0.15, 0.10]
    ) {
        self.fontMultipliers = fontMultipliers
        self.topSpacingEm = topSpacingEm
    }

    public func fontMultiplier(for level: Int) -> CGFloat {
        let index = max(1, min(level, fontMultipliers.count)) - 1
        return fontMultipliers[index]
    }

    public func topSpacingEm(for level: Int) -> CGFloat {
        let index = max(1, min(level, topSpacingEm.count)) - 1
        return topSpacingEm[index]
    }

    public static let `default` = HeadingStyle()
}

// MARK: - Image embeds

public struct ImageEmbedStyle: Sendable {
    public var minimumWidth: CGFloat
    public var fallbackMaxWidth: CGFloat
    public var unreasonableMaxWidth: CGFloat
    public var paragraphSpacing: CGFloat
    public var imageGap: CGFloat

    public init(
        minimumWidth: CGFloat = 50,
        fallbackMaxWidth: CGFloat = 650,
        unreasonableMaxWidth: CGFloat = 1_000_000,
        paragraphSpacing: CGFloat = 8,
        imageGap: CGFloat = 8
    ) {
        self.minimumWidth = minimumWidth
        self.fallbackMaxWidth = fallbackMaxWidth
        self.unreasonableMaxWidth = unreasonableMaxWidth
        self.paragraphSpacing = paragraphSpacing
        self.imageGap = imageGap
    }

    public static let `default` = ImageEmbedStyle()
}

// MARK: - LaTeX

public struct BlockLatexStyle: Sendable {
    public var paragraphSpacingBefore: CGFloat
    public var paragraphSpacing: CGFloat
    public var singleLetterPaddingBottom: CGFloat

    public init(
        paragraphSpacingBefore: CGFloat = 16,
        paragraphSpacing: CGFloat = 20,
        singleLetterPaddingBottom: CGFloat = 1.0
    ) {
        self.paragraphSpacingBefore = paragraphSpacingBefore
        self.paragraphSpacing = paragraphSpacing
        self.singleLetterPaddingBottom = singleLetterPaddingBottom
    }

    public static let `default` = BlockLatexStyle()
}

public struct InlineLatexStyle: Sendable {
    public var placeholder: Void

    public init() { self.placeholder = () }

    public static let `default` = InlineLatexStyle()
}

// MARK: - Task checkboxes

public struct CheckboxStyle: Sendable {
    public var minimumExtraSpacing: CGFloat
    public var extraSpacingPerFontPointFraction: CGFloat
    public var sizeFromFontHeightFactor: CGFloat
    public var sizeFromMarkerWidthFactor: CGFloat
    public var iconInsetFraction: CGFloat

    public init(
        minimumExtraSpacing: CGFloat = 2.0,
        extraSpacingPerFontPointFraction: CGFloat = 0.18,
        sizeFromFontHeightFactor: CGFloat = 1.2,
        sizeFromMarkerWidthFactor: CGFloat = 1.2,
        iconInsetFraction: CGFloat = 0.01
    ) {
        self.minimumExtraSpacing = minimumExtraSpacing
        self.extraSpacingPerFontPointFraction = extraSpacingPerFontPointFraction
        self.sizeFromFontHeightFactor = sizeFromFontHeightFactor
        self.sizeFromMarkerWidthFactor = sizeFromMarkerWidthFactor
        self.iconInsetFraction = iconInsetFraction
    }

    public static let `default` = CheckboxStyle()
}

// MARK: - Links

public struct LinkStyle: Sendable {
    public var activeLinkAlpha: CGFloat
    public var incompleteLinkAlpha: CGFloat

    public init(activeLinkAlpha: CGFloat = 0.55, incompleteLinkAlpha: CGFloat = 0.7) {
        self.activeLinkAlpha = activeLinkAlpha
        self.incompleteLinkAlpha = incompleteLinkAlpha
    }

    public static let `default` = LinkStyle()
}

// MARK: - Paragraphs

public enum MarkdownParagraphAlignment: String, Sendable, Equatable, Hashable {
    case natural
    case left
    case center
    case right
    case justified
}

public struct ParagraphStyle: Sendable {
    public var spacingFactor: CGFloat
    public var lineHeightExtraSpacing: CGFloat
    public var lineHeightMultiplier: CGFloat
    public var alignment: MarkdownParagraphAlignment

    public init(
        spacingFactor: CGFloat = 0.3,
        lineHeightExtraSpacing: CGFloat = 2,
        lineHeightMultiplier: CGFloat = 1,
        alignment: MarkdownParagraphAlignment = .natural
    ) {
        self.spacingFactor = spacingFactor
        self.lineHeightExtraSpacing = lineHeightExtraSpacing
        self.lineHeightMultiplier = lineHeightMultiplier
        self.alignment = alignment
    }

    public static let `default` = ParagraphStyle()

    public func resolvedLineHeight(
        baseLineHeight: CGFloat,
        extraSpacing: CGFloat? = nil
    ) -> CGFloat {
        let multiplier = max(lineHeightMultiplier, 0.1)
        return ceil(baseLineHeight * multiplier) + (extraSpacing ?? lineHeightExtraSpacing)
    }
}

// MARK: - Styling performance

public struct StylingPerformancePolicy: Sendable {
    public var isEnabled: Bool
    public var simplifiedStylingLineThreshold: Int
    public var skipSyntaxHighlightingLineThreshold: Int
    public var skipSyntaxHighlightingCodeBlockCount: Int
    public var maxHighlightedCodeBlockLength: Int

    public init(
        isEnabled: Bool = true,
        simplifiedStylingLineThreshold: Int = 2_000,
        skipSyntaxHighlightingLineThreshold: Int = 5_000,
        skipSyntaxHighlightingCodeBlockCount: Int = 20,
        maxHighlightedCodeBlockLength: Int = 3_000
    ) {
        self.isEnabled = isEnabled
        self.simplifiedStylingLineThreshold = simplifiedStylingLineThreshold
        self.skipSyntaxHighlightingLineThreshold = skipSyntaxHighlightingLineThreshold
        self.skipSyntaxHighlightingCodeBlockCount = skipSyntaxHighlightingCodeBlockCount
        self.maxHighlightedCodeBlockLength = maxHighlightedCodeBlockLength
    }

    public static let `default` = StylingPerformancePolicy()
    public static let disabled = StylingPerformancePolicy(isEnabled: false)
}

// MARK: - Bottom overscroll

public struct OverscrollPolicy: Sendable {
    public var percent: CGFloat
    public var maxPoints: CGFloat
    public var minPoints: CGFloat
    public var activationStartFraction: CGFloat
    public var activationRangeFraction: CGFloat

    public init(
        percent: CGFloat = 0.5,
        maxPoints: CGFloat = 450,
        minPoints: CGFloat = 40,
        activationStartFraction: CGFloat = 0.15,
        activationRangeFraction: CGFloat = 0.85
    ) {
        self.percent = percent
        self.maxPoints = maxPoints
        self.minPoints = minPoints
        self.activationStartFraction = activationStartFraction
        self.activationRangeFraction = activationRangeFraction
    }

    public static let `default` = OverscrollPolicy()
}

// MARK: - Drag selection

public struct DragSelectionPolicy: Sendable {
    public var movementThreshold: CGFloat
    public var edgeTriggerDistance: CGFloat
    public var scrollStepPerTick: CGFloat
    public var ticksPerSecond: Double

    public init(
        movementThreshold: CGFloat = 5.0,
        edgeTriggerDistance: CGFloat = 5.0,
        scrollStepPerTick: CGFloat = 12.0,
        ticksPerSecond: Double = 60.0
    ) {
        self.movementThreshold = movementThreshold
        self.edgeTriggerDistance = edgeTriggerDistance
        self.scrollStepPerTick = scrollStepPerTick
        self.ticksPerSecond = ticksPerSecond
    }

    public static let `default` = DragSelectionPolicy()
}

// MARK: - Safe-area insets

public struct SafeAreaInsets: Sendable {
    public var top: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat
    public var bottom: CGFloat

    public init(
        top: CGFloat = 0,
        leading: CGFloat = 0,
        trailing: CGFloat = 0,
        bottom: CGFloat = 0
    ) {
        self.top = top
        self.leading = leading
        self.trailing = trailing
        self.bottom = bottom
    }

    public static let `default` = SafeAreaInsets()
}
