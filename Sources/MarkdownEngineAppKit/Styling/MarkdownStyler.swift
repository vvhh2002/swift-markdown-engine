//
//  MarkdownStyler.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Applies the Markdown look (bold, links, code, headings, etc.) based on
// the current text and cursor position.
//
// Token-class–specific styling lives in extension files:
//   - MarkdownStyler+TextStyling.swift   (headings, emphasis)
//   - MarkdownStyler+Links.swift         (auto / markdown / wiki links)
//   - MarkdownStyler+Code.swift          (fenced + inline code)
//   - MarkdownStyler+Diagrams.swift      (Mermaid fenced diagrams)
//   - MarkdownStyler+Latex.swift         (block + inline LaTeX)
//   - MarkdownStyler+Images.swift        (image embeds)
//   - MarkdownStyler+TaskCheckboxes.swift
import AppKit
import Foundation
import MarkdownEngineCore

// MARK: - Regexes used only by styling

extension MarkdownStyler {
    static let linkDataDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )
    static let incompleteLinkRegexes: [NSRegularExpression] = [
        "\\[\\]",
        "\\[\\[\\]\\]",
        "\\[[^\\]\\r\\n]*$",
        "\\[[^\\]\\r\\n]+\\](?!\\()",
        "\\[[^\\]\\r\\n]+\\]\\([^)\\r\\n]*$",
        "\\[[^\\]\\r\\n]+\\]\\(\\)"
    ].map { try! NSRegularExpression(pattern: $0) }
    static let taskListRegex: NSRegularExpression = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+*•]|\d+\.)([ \t]+)(\[[ xX]\])(?=[ \t])"#,
        options: [.anchorsMatchLines]
    )
}

// MARK: - Styling Context

extension MarkdownStyler {
    struct StylingContext {
        let text: String
        let nsText: NSString
        let fullRange: NSRange
        // When non-nil, scan-based sub-methods only scan these ranges.
        let scopedRanges: [NSRange]?
        let tokens: [MarkdownToken]
        let codeTokens: [MarkdownToken]
        let activeTokenIndices: Set<Int>
        let performanceDecision: MarkdownStylingPerformanceDecision
        let baseFont: NSFont
        let baseDescriptor: NSFontDescriptor
        let fontName: String
        let caretLocation: Int
        let layoutBridge: LayoutBridge?
        let baseDefaultLineHeight: CGFloat
        let baseParagraphSpacing: CGFloat
        let codeFont: NSFont
        let codeBackgroundColor: NSColor
        let codeParagraphStyle: NSParagraphStyle
        let hiddenMarkerFont: NSFont
        let inlineMarkerFont: NSFont
        let latexMarkerFont: NSFont
        let configuration: MarkdownEditorConfiguration

        var services: MarkdownEditorServices { configuration.services }
    }
}

typealias StyledRange = (range: NSRange, attributes: [NSAttributedString.Key: Any])

extension MarkdownStyler.StylingContext {
    func includesScopedRange(_ range: NSRange) -> Bool {
        guard let scopedRanges, !scopedRanges.isEmpty else { return true }
        return scopedRanges.contains { NSIntersectionRange($0, range).length > 0 }
    }

    func shouldRunSyntaxHighlighting(for token: MarkdownToken) -> Bool {
        let policy = configuration.coreConfiguration.performance
        guard policy.isEnabled else { return true }
        return !performanceDecision.skipsSyntaxHighlighting
            && token.contentRange.length <= policy.maxHighlightedCodeBlockLength
    }
}

// MARK: - Public API

enum MarkdownStyler {

    static func styleAttributes(
        text: String,
        fontName: String,
        fontSize: CGFloat,
        layoutBridge: LayoutBridge? = nil,
        caretLocation: Int,
        activeTokenIndices: Set<Int>,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        precomputedTokens: [MarkdownToken]? = nil,
        precomputedDocument: MarkdownParsedDocument? = nil,
        scopedRanges: [NSRange]? = nil,
        displayState: MarkdownDisplayState? = nil,
        configuration: MarkdownEditorConfiguration = .default
    ) -> [StyledRange] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let sourceText = displayState?.storage ?? text
        let parsedDocument = MarkdownDocumentQuery.document(
            text: sourceText,
            tokens: precomputedTokens,
            document: precomputedDocument,
            configuration: configuration.coreConfiguration
        )
        let renderPlan: EditorRenderPlan
        if let displayState {
            let storageScopedRanges = scopedRanges?.map {
                displayState.storageRange(forDisplayRange: $0)
            }
            renderPlan = EditorRenderPipeline.makePlan(
                displayState: displayState,
                activeTokenIndices: activeTokenIndices,
                document: parsedDocument,
                scopedStorageRanges: storageScopedRanges,
                configuration: configuration.coreConfiguration,
                wikiLinkResolver: configuration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: AppKitSyntaxHighlightingServiceAdapter(configuration.services.syntaxHighlighter)
            )
        } else {
            renderPlan = EditorRenderPipeline.makePlan(
                text: text,
                activeTokenIndices: activeTokenIndices,
                document: parsedDocument,
                scopedStorageRanges: scopedRanges,
                configuration: configuration.coreConfiguration,
                wikiLinkResolver: configuration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: AppKitSyntaxHighlightingServiceAdapter(configuration.services.syntaxHighlighter)
            )
        }
        let document = renderPlan.document
        let tokens = document.tokens
        let codeTokens = tokens.filter { $0.kind.suppressesInlineParsing }
        let performanceDecision = MarkdownStylingPerformanceRules.decision(
            for: document,
            policy: configuration.coreConfiguration.performance
        )
        let baseFont = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        let baseDefaultLineHeight = ceil(
            layoutBridge?.defaultLineHeight(for: baseFont)
            ?? (baseFont.ascender - baseFont.descender + baseFont.leading)
        )
        let baseParagraphSpacing = ceil(baseDefaultLineHeight * configuration.paragraph.spacingFactor)

        let codeFontSize = round(fontSize * configuration.codeBlock.fontSizeScale)
        let codeFont = configuration.services.syntaxHighlighter.codeFont(size: codeFontSize)
        let codeBackgroundColor = configuration.services.syntaxHighlighter.backgroundColor()
        let codeLineHeight: CGFloat = layoutBridge?.defaultLineHeight(for: codeFont)
            ?? (codeFont.ascender - codeFont.descender + codeFont.leading)
        let codeParagraphStyle: NSParagraphStyle = {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byCharWrapping
            style.lineSpacing = 0
            let codeBlockSpacing = configuration.codeBlock.paragraphSpacing
            let codeBlockIndent = configuration.codeBlock.horizontalIndent
            style.paragraphSpacingBefore = codeBlockSpacing
            style.paragraphSpacing = codeBlockSpacing
            style.headIndent = codeBlockIndent
            style.firstLineHeadIndent = codeBlockIndent
            style.tailIndent = -codeBlockIndent
            style.minimumLineHeight = ceil(codeLineHeight)
            style.maximumLineHeight = ceil(codeLineHeight)
            return style
        }()

        let hiddenMarkerSize = configuration.markers.hiddenMarkerFontSize
        let ctx = StylingContext(
            text: text,
            nsText: nsText,
            fullRange: fullRange,
            scopedRanges: scopedRanges,
            tokens: tokens,
            codeTokens: codeTokens,
            activeTokenIndices: activeTokenIndices,
            performanceDecision: performanceDecision,
            baseFont: baseFont,
            baseDescriptor: baseFont.fontDescriptor,
            fontName: fontName,
            caretLocation: caretLocation,
            layoutBridge: layoutBridge,
            baseDefaultLineHeight: baseDefaultLineHeight,
            baseParagraphSpacing: baseParagraphSpacing,
            codeFont: codeFont,
            codeBackgroundColor: codeBackgroundColor,
            codeParagraphStyle: codeParagraphStyle,
            hiddenMarkerFont: codeFont,
            inlineMarkerFont: NSFont.systemFont(ofSize: hiddenMarkerSize),
            latexMarkerFont: NSFont(name: fontName, size: hiddenMarkerSize)
                ?? NSFont.systemFont(ofSize: hiddenMarkerSize),
            configuration: configuration
        )

        guard configuration.editingMode != .source else {
            return []
        }

        var result: [StyledRange] = []
        let semanticPlan = renderPlan.styledRanges
        var semanticAttributes = MarkdownStyleApplierAppKit.attributes(
            for: semanticPlan,
            baseFont: baseFont,
            fontName: fontName,
            codeFont: codeFont,
            codeBackgroundColor: codeBackgroundColor,
            layoutBridge: layoutBridge,
            configuration: configuration
        )
        if displayState?.mode == .wysiwyg {
            let tableAttributes = renderedTableLayoutAttributes(
                document: document,
                displayState: displayState,
                scopedRanges: scopedRanges,
                baseFont: baseFont,
                fontName: fontName,
                fontSize: fontSize,
                layoutBridge: layoutBridge,
                configuration: configuration
            )
            hideRenderedTableBackingText(in: &semanticAttributes, tableAttributes: tableAttributes)
            result += semanticAttributes
            result += tableAttributes
        } else {
            result += semanticAttributes
        }
        let listsEnabled = configuration.lists.helpersEnabled
        result += MarkdownLists.paragraphAttributes(
            for: text,
            baseFont: baseFont,
            nsText: nsText,
            fullRange: fullRange,
            listsEnabled: listsEnabled,
            defaultLineHeight: baseDefaultLineHeight,
            defaultParagraphSpacing: baseParagraphSpacing,
            configuration: configuration
        )
        if displayState?.mode == .wysiwyg || displayState?.containsSourcePreviews == true {
            return result
        }
        result += styleHeadings(ctx)
        result += styleEmphasis(ctx)
        result += styleAutoLinks(ctx)
        result += styleWikiLinks(ctx, wikiLinkIDProvider: wikiLinkIDProvider)
        result += styleImageEmbeds(ctx)
        result += styleMarkdownLinks(ctx)
        result += styleMermaidDiagrams(ctx)
        result += styleCodeBlocks(ctx)
        result += styleInlineCode(ctx)
        result += styleBlockLatex(ctx)
        result += styleInlineLatex(ctx)
        result += styleIncompleteLinkBrackets(ctx)
        result += styleTaskCheckboxes(ctx)
        result += shrinkInactiveMarkers(ctx)
        return result
    }
}

// MARK: - Shared helpers used by multiple styling extensions

extension MarkdownStyler {

    /// A rendered table draws its cells itself; the text storage only holds the
    /// table's backing layout, which has to stay invisible. Inline styles applied
    /// inside a row would show through again, an inline code span's text colour and
    /// tint in particular. And a row that hidden markers split into several pieces
    /// gave each later piece a row key of its own, so the row no longer read as one.
    static func hideRenderedTableBackingText(
        in semanticAttributes: inout [StyledRange],
        tableAttributes: [StyledRange]
    ) {
        let renderedRows = tableAttributes.compactMap { styled -> (range: NSRange, key: Int)? in
            guard styled.attributes[.markdownTableCellColumn] == nil,
                  let key = styled.attributes[.markdownTableRowKey] as? Int else {
                return nil
            }
            return (styled.range, key)
        }
        guard !renderedRows.isEmpty else { return }

        semanticAttributes = semanticAttributes.map { styled in
            guard let row = renderedRows.first(where: { row in
                row.range.location <= styled.range.location
                    && NSMaxRange(styled.range) <= NSMaxRange(row.range)
            }) else {
                return styled
            }
            var attributes = styled.attributes
            attributes.removeValue(forKey: .backgroundColor)
            attributes[.foregroundColor] = NSColor.clear
            attributes[.markdownTableRowKey] = row.key
            return (styled.range, attributes)
        }
    }

    static func renderedTableLayoutAttributes(
        document: MarkdownParsedDocument,
        displayState: MarkdownDisplayState?,
        scopedRanges: [NSRange]? = nil,
        baseFont: NSFont,
        fontName: String,
        fontSize: CGFloat,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> [StyledRange] {
        RenderedTableLayoutManager(runtimeSettings: .appKitCurrent).styleAttributes(
            document: document,
            displayState: displayState,
            scopedRanges: scopedRanges,
            baseFont: baseFont,
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            configuration: configuration
        )
    }

    static func renderedTableRowHeightAttributes(
        text nsText: NSString,
        plans: [StyledRangePlan],
        displayState: MarkdownDisplayState?,
        baseFont: NSFont,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> [StyledRange] {
        guard displayState?.mode != .wysiwyg else {
            return []
        }
        let planRanges = plans.compactMap { plan -> (range: NSRange, columns: [MarkdownTableColumn])? in
            guard isTableRowPlan(plan),
                  plan.range.location != NSNotFound,
                  plan.range.length > 0,
                  NSMaxRange(plan.range) <= nsText.length else {
                return nil
            }
            return (plan.range, tableColumns(containing: plan.range, in: plans))
        }
        let fallbackRanges = displayState == nil
            ? legacyNonWysiwygTabDelimitedRenderedTableRowRanges(in: nsText).map { (range: $0, columns: [MarkdownTableColumn]()) }
            : []

        return (planRanges + fallbackRanges).compactMap { row -> StyledRange? in
            let plan = (range: row.range, columns: row.columns)
            let rowText = nsText.substring(with: plan.range)
            guard rowText.contains("\t"),
                  !rowText.contains("\n"),
                  !rowText.contains("\r") else {
                return nil
            }
            let cells = renderedTableCells(in: rowText)
            guard !cells.isEmpty else { return nil }

            let lineCount = renderedTableVisualLineCount(
                for: cells,
                baseFont: baseFont,
                layoutBridge: layoutBridge
            )
            guard lineCount > 1 else { return nil }

            let paragraph = MarkdownStyleApplierAppKit.tableParagraphStyle(
                baseFont: baseFont,
                layoutBridge: layoutBridge,
                configuration: configuration,
                columns: plan.columns
            ).mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            let singleLineHeight = max(paragraph.minimumLineHeight, ceil(baseFont.ascender - baseFont.descender + baseFont.leading) + 4)
            let rowHeight = ceil(singleLineHeight * CGFloat(lineCount))
            paragraph.minimumLineHeight = rowHeight
            paragraph.maximumLineHeight = rowHeight
            paragraph.paragraphSpacing = 0
            return (plan.range, [
                .paragraphStyle: paragraph,
                .foregroundColor: NSColor.clear,
                .spellingState: 0
            ])
        }
    }

    private static func legacyNonWysiwygTabDelimitedRenderedTableRowRanges(in nsText: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var location = 0
        while location < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let line = nsText.substring(with: lineRange)
            let trimmedLine = line.trimmingCharacters(in: .newlines)
            if trimmedLine.hasPrefix("\t"),
               trimmedLine.dropFirst().contains("\t") {
                ranges.append(NSRange(location: lineRange.location, length: (trimmedLine as NSString).length))
            }
            location = NSMaxRange(lineRange)
            if lineRange.length == 0 {
                location += 1
            }
        }
        return ranges
    }

    private static func isTableRowPlan(_ plan: StyledRangePlan) -> Bool {
        plan.styles.contains { style in
            if case .table(let role) = style {
                switch role {
                case .headerRow, .bodyRow:
                    return true
                case .table, .columnLayout, .delimiterRow, .headerCell, .bodyCell:
                    return false
                }
            }
            return false
        }
    }

    private static func tableColumns(
        containing rowRange: NSRange,
        in plans: [StyledRangePlan]
    ) -> [MarkdownTableColumn] {
        plans.first { plan in
            plan.range.location <= rowRange.location &&
                NSMaxRange(plan.range) >= NSMaxRange(rowRange) &&
                plan.styles.contains { style in
                    if case .table(.columnLayout) = style { return true }
                    return false
                }
        }?.styles.compactMap { style -> [MarkdownTableColumn]? in
            if case .table(.columnLayout(let columns)) = style { return columns }
            return nil
        }.first ?? []
    }

    private static func renderedTableCells(in rowText: String) -> [String] {
        var parts = rowText
            .split(separator: "\t", omittingEmptySubsequences: false)
            .map(String.init)
        if parts.first == "" {
            parts.removeFirst()
        }
        while parts.last == "" {
            parts.removeLast()
        }
        return parts
    }

    private static func renderedTableVisualLineCount(
        for cells: [String],
        baseFont: NSFont,
        layoutBridge: LayoutBridge?
    ) -> Int {
        let tabInterval = max(128, ceil(baseFont.pointSize * 10))
        let tableWidth = layoutBridge?.tableLayoutWidth ?? (tabInterval * CGFloat(max(1, cells.count)))
        let columnWidth = max(48, min(tabInterval, tableWidth / CGFloat(max(1, cells.count))) - 24)
        let sample = (String(repeating: "m", count: 12) as NSString).size(withAttributes: [.font: baseFont]).width / 12
        let characterWidth = max(4, sample)
        let characterLimit = max(8, Int(floor(columnWidth / characterWidth)))

        return cells.map { cell in
            let logicalLines = cell.components(separatedBy: .newlines)
            return logicalLines.reduce(0) { partial, line in
                let length = max(1, (line as NSString).length)
                return partial + max(1, Int(ceil(Double(length) / Double(characterLimit))))
            }
        }.max() ?? 1
    }

    static func appendSecondaryMarkers(
        for token: MarkdownToken,
        to attrs: inout [StyledRange],
        theme: MarkdownEditorTheme
    ) {
        token.markerRanges.forEach {
            attrs.append(($0, [.foregroundColor: theme.mutedText]))
        }
    }

    enum RenderedStandaloneBlockMode {
        case collapsedSource(markerTexts: [String])
        case visibleSource(imageGap: CGFloat)
    }

    static func appendRenderedStandaloneBlock(
        for token: MarkdownToken,
        rawContent: String,
        image: NSImage,
        imageBounds: CGRect,
        paragraphSpacingBefore: CGFloat,
        paragraphSpacing: CGFloat,
        alignment: NSTextAlignment,
        mode: RenderedStandaloneBlockMode,
        ctx: StylingContext,
        attrs: inout [StyledRange]
    ) -> Bool {
        guard let paraRange = token.standaloneParagraphRange(in: ctx.nsText) else { return false }

        let para = NSMutableParagraphStyle()
        let baseLineHeight = layoutBridgeDefaultLineHeight(for: ctx.baseFont, using: ctx.layoutBridge)
        para.paragraphSpacingBefore = max(para.paragraphSpacingBefore, paragraphSpacingBefore)
        para.alignment = alignment

        switch mode {
        case .collapsedSource(let markerTexts):
            let neededHeight = max(para.minimumLineHeight, imageBounds.height, baseLineHeight)
            para.minimumLineHeight = neededHeight
            para.maximumLineHeight = max(para.maximumLineHeight, neededHeight)
            para.paragraphSpacing = max(para.paragraphSpacing, paragraphSpacing)

            let collapsedPara = NSMutableParagraphStyle()
            collapsedPara.maximumLineHeight = 1
            collapsedPara.paragraphSpacing = 0
            collapsedPara.paragraphSpacingBefore = 0

            let leadingWhitespaceUnits = rawContent.utf16.prefix { codeUnit in
                guard let scalar = UnicodeScalar(UInt32(codeUnit)) else { return false }
                return CharacterSet.whitespacesAndNewlines.contains(scalar)
            }.count
            let contentEnd = NSMaxRange(token.contentRange)
            let anchorLocation = min(token.contentRange.location + leadingWhitespaceUnits, contentEnd - 1)

            var paragraphAttributes: [StyledRange] = []
            ctx.nsText.enumerateSubstrings(in: paraRange, options: .byParagraphs) { _, _, enclosingRange, _ in
                if NSLocationInRange(anchorLocation, enclosingRange) {
                    paragraphAttributes.append((enclosingRange, [.paragraphStyle: para]))
                } else {
                    paragraphAttributes.append((enclosingRange, [.paragraphStyle: collapsedPara]))
                }
            }
            attrs.append(contentsOf: paragraphAttributes)

            if leadingWhitespaceUnits > 0 {
                let leadingRange = NSRange(location: token.contentRange.location, length: leadingWhitespaceUnits)
                let leadingText = ctx.nsText.substring(with: leadingRange)
                attrs.append((leadingRange, [
                    .foregroundColor: NSColor.clear,
                    .font: ctx.latexMarkerFont,
                    .kern: -HeadingHelpers.textWidth(leadingText, font: ctx.latexMarkerFont)
                ]))
            }

            let anchorRange = NSRange(location: anchorLocation, length: 1)
            let anchorChar = ctx.nsText.substring(with: anchorRange)
            attrs.append((anchorRange, [
                .latexImage: image,
                .latexBounds: NSValue(rect: imageBounds),
                .latexIsBlock: true,
                .foregroundColor: NSColor.clear,
                .font: ctx.latexMarkerFont,
                .kern: imageBounds.width - HeadingHelpers.textWidth(anchorChar, font: ctx.latexMarkerFont)
            ]))

            let trailingStart = anchorLocation + 1
            let trailingLength = contentEnd - trailingStart
            if trailingLength > 0 {
                let trailingRange = NSRange(location: trailingStart, length: trailingLength)
                let trailingText = ctx.nsText.substring(with: trailingRange)
                attrs.append((trailingRange, [
                    .foregroundColor: NSColor.clear,
                    .font: ctx.latexMarkerFont,
                    .kern: -HeadingHelpers.textWidth(trailingText, font: ctx.latexMarkerFont)
                ]))
            }

            for (index, markerRange) in token.markerRanges.enumerated() {
                let markerText = markerTexts.indices.contains(index)
                    ? markerTexts[index]
                    : ctx.nsText.substring(with: markerRange)
                attrs.append((markerRange, [
                    .foregroundColor: NSColor.clear,
                    .font: ctx.latexMarkerFont,
                    .kern: -HeadingHelpers.textWidth(markerText, font: ctx.latexMarkerFont)
                ]))
            }

            // Hide whitespace between paragraph start and token start
            // (e.g. a space before "![[") so it doesn't affect line layout.
            let preTokenLength = token.range.location - paraRange.location
            if preTokenLength > 0 {
                let preTokenRange = NSRange(location: paraRange.location, length: preTokenLength)
                let preTokenText = ctx.nsText.substring(with: preTokenRange)
                attrs.append((preTokenRange, [
                    .foregroundColor: NSColor.clear,
                    .font: ctx.latexMarkerFont,
                    .kern: -HeadingHelpers.textWidth(preTokenText, font: ctx.latexMarkerFont)
                ]))
            }

        case .visibleSource(let imageGap):
            para.minimumLineHeight = max(para.minimumLineHeight, baseLineHeight)
            para.maximumLineHeight = max(para.maximumLineHeight, baseLineHeight)
            para.paragraphSpacing = max(para.paragraphSpacing, imageBounds.height + imageGap + paragraphSpacing)

            attrs.append((paraRange, [.paragraphStyle: para]))
            attrs.append((token.range, [
                .latexImage: image,
                .latexBounds: NSValue(rect: imageBounds),
                .latexIsBlock: true,
                .latexBlockOffsetY: baseLineHeight + imageGap
            ]))
            appendSecondaryMarkers(for: token, to: &attrs, theme: ctx.configuration.theme)
        }

        return true
    }
}

// MARK: - Whole-document & inline-only styling kept inline (small helpers)

extension MarkdownStyler {

    // MARK: Incomplete Link Brackets

    static func styleIncompleteLinkBrackets(_ ctx: StylingContext) -> [StyledRange] {
        var attrs: [StyledRange] = []
        for regex in MarkdownStyler.incompleteLinkRegexes {
            for match in regex.matches(in: ctx.text, options: [], range: ctx.fullRange) {
                let matchRange = match.range
                if MarkdownDetection.isInsideCodeBlock(range: matchRange, codeTokens: ctx.codeTokens) { continue }
                let substring = ctx.nsText.substring(with: matchRange)
                for (i, char) in substring.enumerated() {
                    let location = matchRange.location + i
                    if char == "[" || char == "]" || char == "(" || char == ")" {
                        let markerRange = NSRange(location: location, length: 1)
                        attrs.append((markerRange, [.foregroundColor: ctx.configuration.theme.mutedText]))
                    } else {
                        let contentRange = NSRange(location: location, length: 1)
                        attrs.append((contentRange, [.foregroundColor: ctx.configuration.theme.incompleteLink.withAlphaComponent(ctx.configuration.link.incompleteLinkAlpha)]))
                    }
                }
            }
        }
        return attrs
    }

    // MARK: Shrink / Hide Inactive Markers

    static func shrinkInactiveMarkers(_ ctx: StylingContext) -> [StyledRange] {
        var attrs: [StyledRange] = []
        for (i, token) in ctx.tokens.enumerated() where !ctx.activeTokenIndices.contains(i) {
            if token.kind.isFencedCodeBlock || token.kind == .inlineCode || token.kind == .inlineLatex || token.kind == .image || token.kind == .imageEmbed {
                continue
            }
            if token.kind == .table || token.kind == .listItem || token.kind == .taskListItem || token.kind == .footnoteDefinition || token.kind == .footnoteReference {
                continue
            }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: ctx.codeTokens) {
                continue
            }
            let smallSize = ctx.configuration.markers.hiddenMarkerFontSize
            let smallFont = NSFont(name: ctx.fontName, size: smallSize) ?? NSFont.systemFont(ofSize: smallSize)
            if token.kind == .link && token.markerRanges.count >= 4 {
                let openParen = token.markerRanges[2]
                let closeParen = token.markerRanges[3]
                let hideRange = NSRange(
                    location: openParen.location,
                    length: (closeParen.location + closeParen.length) - openParen.location
                )
                attrs.append((hideRange, [
                    .font: smallFont,
                    .foregroundColor: NSColor.clear
                ]))
            }
            for m in token.markerRanges {
                attrs.append((m, [
                    .font: smallFont,
                    .kern: -smallFont.pointSize
                ]))
            }
        }
        return attrs
    }
}
