//
//  MarkdownStyleApplierAppKit.swift
//  MarkdownEngineAppKit
//
//  Converts core semantic style plans into AppKit text attributes.
//

import AppKit
import Foundation
import MarkdownEngineCore

public typealias AppKitTheme = MarkdownEditorTheme

public enum MarkdownStyleApplierAppKit {
    private static let sourcePreviewContentTopPadding: CGFloat = 18

    public static func attributes(
        for plans: [StyledRangePlan],
        baseFont: NSFont,
        fontName: String,
        codeFont: NSFont,
        codeBackgroundColor: NSColor,
        configuration: MarkdownEditorConfiguration
    ) -> [(range: NSRange, attributes: [NSAttributedString.Key: Any])] {
        attributes(
            for: plans,
            baseFont: baseFont,
            fontName: fontName,
            codeFont: codeFont,
            codeBackgroundColor: codeBackgroundColor,
            layoutBridge: nil,
            configuration: configuration
        )
    }

    static func attributes(
        for plans: [StyledRangePlan],
        baseFont: NSFont,
        fontName: String,
        codeFont: NSFont,
        codeBackgroundColor: NSColor,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> [StyledRange] {
        plans.flatMap { plan -> [StyledRange] in
            let attrs = attributes(
                for: plan.styles,
                range: plan.range,
                baseFont: baseFont,
                fontName: fontName,
                codeFont: codeFont,
                codeBackgroundColor: codeBackgroundColor,
                layoutBridge: layoutBridge,
                configuration: configuration
            )
            if let attachment = imageAttachmentAttributes(
                for: plan.styles,
                range: plan.range,
                baseFont: baseFont,
                configuration: configuration
            ) {
                var firstAttributes = attrs
                firstAttributes.merge(attachment) { _, new in new }
                let firstRange = NSRange(location: plan.range.location, length: 1)
                guard plan.range.length > 1,
                      !containsSourcePreviewAttachment(plan.styles) else {
                    return firstAttributes.isEmpty ? [] : [(firstRange, firstAttributes)]
                }
                let hiddenRange = NSRange(location: plan.range.location + 1, length: plan.range.length - 1)
                return [
                    (firstRange, firstAttributes),
                    (hiddenRange, [
                        .foregroundColor: NSColor.clear,
                        .font: NSFont.systemFont(ofSize: 0.1)
                    ])
                ]
            }
            return attrs.isEmpty ? [] : [(plan.range, attrs)]
        }
    }

    private static func attributes(
        for styles: [MarkdownStyleValue],
        range: NSRange,
        baseFont: NSFont,
        fontName: String,
        codeFont: NSFont,
        codeBackgroundColor: NSColor,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [:]

        for style in styles {
            switch style {
            case .bodyText:
                attrs[.foregroundColor] = configuration.theme.bodyText
            case .mutedText:
                attrs[.foregroundColor] = configuration.theme.mutedText
            case .disabledText:
                attrs[.foregroundColor] = configuration.theme.disabledText
            case .headingMarker:
                attrs[.foregroundColor] = configuration.theme.headingMarker
            case .link(let url):
                if let url {
                    attrs[.link] = url
                    attrs[.foregroundColor] = configuration.theme.link
                    if MarkdownStylePlanner.isFootnoteLink(url) {
                        // A footnote marker reads as a raised label, not as an underlined
                        // link glued to the word before it.
                        attrs[.font] = baseFont.withSize(max(1, baseFont.pointSize * 0.82))
                        attrs[.baselineOffset] = baseFont.pointSize * 0.34
                    } else {
                        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                }
            case .wikiLink(let id, let exists, let active):
                if let id {
                    attrs[.wikiLinkID] = id
                }
                if !active {
                    if exists {
                        attrs[.link] = id ?? true
                    } else {
                        attrs[.foregroundColor] = configuration.theme.disabledText
                    }
                }
            case .codeBlockBackground:
                if !styles.containsCodeBlockParagraph {
                    attrs[.backgroundColor] = configuration.theme.inlineCodeBackground
                    attrs[.foregroundColor] = configuration.theme.inlineCodeText
                }
            case .sourcePreviewContainer:
                attrs[.markdownSourcePreviewContainer] = true
            case .sourcePreviewContent:
                applySourcePreviewContentIndent(to: &attrs)
            case .font(let role):
                attrs[.font] = font(
                    for: role,
                    baseFont: baseFont,
                    fontName: fontName,
                    codeFont: codeFont,
                    configuration: configuration
                )
                if role == .hiddenMarker {
                    attrs[.foregroundColor] = NSColor.clear
                }
            case .paragraph(let role):
                attrs[.paragraphStyle] = paragraphStyle(
                    for: role,
                    baseFont: baseFont,
                    codeFont: codeFont,
                    layoutBridge: layoutBridge,
                    configuration: configuration
                )
                if role == .codeBlock {
                    attrs[.markdownCodeBlock] = true
                }
                if case .blockQuote(let level) = role {
                    attrs[.blockQuoteLevel] = max(level, 1)
                    attrs[.blockQuoteBarColor] = configuration.theme.blockQuoteBar
                    attrs[.blockQuoteBackgroundColor] = configuration.theme.blockQuoteBackground
                }
                if case .callout(_, let level) = role {
                    attrs[.blockQuoteLevel] = max(level, 1)
                    attrs[.blockQuoteBarColor] = configuration.theme.blockQuoteBar
                    attrs[.blockQuoteBackgroundColor] = configuration.theme.blockQuoteBackground
                }
            case .imageAttachment(let role):
                if case .taskCheckbox(let checked) = role {
                    attrs[.taskCheckbox] = checked
                    attrs[.foregroundColor] = NSColor.clear
                    attrs[.spellingState] = 0
                    // The drawn box is wider than the single display glyph it replaces
                    // and would sit flush against the label. Reserve the same breathing
                    // room the source-mode styling gives task items. Revealed source
                    // keeps its literal "[ ]" text, which is already wide enough.
                    if range.length == 1 {
                        attrs[.kern] = HeadingHelpers.checkboxExtraSpacing(
                            font: baseFont,
                            configuration: configuration.checkbox
                        )
                    }
                }
                if case .sourcePreviewLabel(let label) = role {
                    attrs[.markdownSourcePreviewLabel] = label
                    attrs[.font] = NSFont.systemFont(ofSize: 0.1)
                    attrs[.foregroundColor] = NSColor.clear
                    attrs[.backgroundColor] = NSColor.clear
                    attrs[.paragraphStyle] = sourcePreviewLabelParagraphStyle(baseFont: baseFont)
                    attrs[.spellingState] = 0
                }
            case .table(let role):
                attrs[.markdownTable] = true
                attrs[.markdownTableBorderColor] = configuration.theme.tableBorder
                attrs[.markdownTableHeaderBackgroundColor] = configuration.theme.tableHeaderBackground
                attrs[.markdownTableAlternateRowBackgroundColor] = configuration.theme.tableAlternateRowBackground
                switch role {
                case .table:
                    attrs[.paragraphStyle] = tableParagraphStyle(
                        baseFont: baseFont,
                        layoutBridge: layoutBridge,
                        configuration: configuration
                    )
                case .columnLayout(let columns):
                    attrs[.paragraphStyle] = tableParagraphStyle(
                        baseFont: baseFont,
                        layoutBridge: layoutBridge,
                        configuration: configuration,
                        columns: columns
                    )
                case .headerRow:
                    attrs[.markdownTableRowKey] = range.location
                    attrs[.markdownTableHeader] = true
                    if configuration.editingMode != .wysiwyg {
                        attrs[.backgroundColor] = configuration.theme.tableHeaderBackground
                    }
                    attrs[.font] = tableHeaderFont(baseFont: baseFont, configuration: configuration)
                case .headerCell(let column, let alignment):
                    attrs[.markdownTableCellColumn] = column
                    attrs[.markdownTableCellAlignment] = alignment.rawValue
                    attrs[.markdownTableHeader] = true
                    if configuration.editingMode != .wysiwyg {
                        attrs[.backgroundColor] = configuration.theme.tableHeaderBackground
                    }
                    attrs[.font] = tableHeaderFont(baseFont: baseFont, configuration: configuration)
                case .delimiterRow:
                    attrs[.foregroundColor] = configuration.theme.mutedText
                    attrs[.font] = codeFont
                case .bodyRow(let row):
                    attrs[.markdownTableRowIndex] = row
                    attrs[.markdownTableRowKey] = range.location
                case .bodyCell(let row, let column, let alignment):
                    attrs[.markdownTableRowIndex] = row
                    attrs[.markdownTableCellColumn] = column
                    attrs[.markdownTableCellAlignment] = alignment.rawValue
                }
            case .horizontalRule:
                attrs[.horizontalRule] = true
                attrs[.horizontalRuleColor] = configuration.theme.horizontalRule
                attrs[.foregroundColor] = NSColor.clear
                attrs[.paragraphStyle] = horizontalRuleParagraphStyle(
                    baseFont: baseFont,
                    layoutBridge: layoutBridge,
                    configuration: configuration
                )
            case .strikethrough:
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = configuration.theme.strikethroughColor
            case .underline:
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            case .highlight:
                attrs[.backgroundColor] = configuration.theme.highlightBackground
            case .abbreviation:
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
            case .subscriptText:
                attrs[.baselineOffset] = -baseFont.pointSize * 0.22
                attrs[.font] = baseFont.withSize(max(1, baseFont.pointSize * 0.82))
            case .superscriptText:
                attrs[.baselineOffset] = baseFont.pointSize * 0.34
                attrs[.font] = baseFont.withSize(max(1, baseFont.pointSize * 0.82))
            case .spellingSuppressed:
                attrs[.spellingState] = 0
            case .syntaxToken(let kind):
                if let color = AppKitSyntaxHighlightingServiceAdapter.color(from: kind) {
                    attrs[.foregroundColor] = color
                }
            }
        }

        return attrs
    }

    private static func imageAttachmentAttributes(
        for styles: [MarkdownStyleValue],
        range: NSRange,
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> [NSAttributedString.Key: Any]? {
        guard range.length > 0 else { return nil }

        for style in styles {
            guard case .imageAttachment(let role) = style else { continue }
            switch role {
            case .taskCheckbox, .sourcePreviewLabel:
                continue
            case .latexInline(let source):
                guard !source.isEmpty,
                      let result = configuration.services.latex.render(
                        latex: source,
                        fontSize: baseFont.pointSize,
                        theme: configuration.theme
                      ) else {
                    continue
                }
                return attachmentAttributes(
                    image: result.image,
                    bounds: CGRect(
                        x: 0,
                        y: result.baselineOffset,
                        width: result.size.width,
                        height: result.size.height
                    )
                )
            case .latexBlock(let source):
                guard !source.isEmpty,
                      let result = configuration.services.latex.render(
                        latex: source,
                        fontSize: baseFont.pointSize,
                        theme: configuration.theme
                      ) else {
                    continue
                }
                return attachmentAttributes(
                    image: result.image,
                    bounds: CGRect(
                        x: 0,
                        y: result.baselineOffset,
                        width: result.size.width,
                        height: result.size.height
                    )
                )
            case .htmlMedia(let request):
                return attachmentAttributes(
                    image: htmlMediaCardImage(request: request, baseFont: baseFont, configuration: configuration),
                    bounds: CGRect(origin: .zero, size: htmlMediaCardSize(baseFont: baseFont, configuration: configuration))
                )
            case .tableOfContents(let request):
                let image = tableOfContentsCardImage(request: request, baseFont: baseFont, configuration: configuration)
                return attachmentAttributes(image: image, bounds: CGRect(origin: .zero, size: image.size))
            case .pageBreak:
                let image = pageBreakImage(baseFont: baseFont, configuration: configuration)
                return attachmentAttributes(image: image, bounds: CGRect(origin: .zero, size: image.size))
            case .sourcePreview(let request):
                guard let attributes = sourcePreviewAttachmentAttributes(
                    for: request,
                    baseFont: baseFont,
                    configuration: configuration
                ) else {
                    continue
                }
                return attributes
            case .embeddedImage(let reference):
                guard range.length == 1,
                      let image = configuration.services.images.image(for: reference) else {
                    continue
                }
                return attachmentAttributes(
                    image: image,
                    requestedWidth: reference.requestedWidth,
                    baseFont: baseFont,
                    configuration: configuration
                )
            case .markdownImage(let request):
                guard let image = configuration.services.images.image(for: request) else { continue }
                return attachmentAttributes(
                    image: image,
                    requestedWidth: nil,
                    baseFont: baseFont,
                    configuration: configuration
                )
            case .mermaidDiagram(let request):
                guard let result = configuration.services.diagrams.render(
                    diagram: request,
                    theme: configuration.theme
                ) else {
                    continue
                }
                return attachmentAttributes(image: result.image, bounds: CGRect(origin: .zero, size: result.size))
            }
        }

        return nil
    }

    private static func sourcePreviewAttachmentAttributes(
        for request: MarkdownSourcePreviewRequest,
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> [NSAttributedString.Key: Any]? {
        switch request.kind {
        case .markdownImage(let imageRequest):
            guard let image = configuration.services.images.image(for: imageRequest) else { return nil }
            return attachmentAttributes(
                image: image,
                requestedWidth: nil,
                baseFont: baseFont,
                configuration: configuration
            )
        case .embeddedImage(let reference):
            guard let image = configuration.services.images.image(for: reference) else { return nil }
            return attachmentAttributes(
                image: image,
                requestedWidth: reference.requestedWidth,
                baseFont: baseFont,
                configuration: configuration
            )
        case .mermaidDiagram(let diagram):
            guard let result = configuration.services.diagrams.render(
                diagram: diagram,
                theme: configuration.theme
            ) else {
                return nil
            }
            return attachmentAttributes(image: result.image, bounds: CGRect(origin: .zero, size: result.size))
        case .latexBlock(let source), .latexInline(let source):
            guard !source.isEmpty,
                  let result = configuration.services.latex.render(
                    latex: source,
                    fontSize: baseFont.pointSize,
                    theme: configuration.theme
                  ) else {
                return nil
            }
            return attachmentAttributes(
                image: result.image,
                bounds: CGRect(
                    x: 0,
                    y: result.baselineOffset,
                    width: result.size.width,
                    height: result.size.height
                )
            )
        case .htmlMedia(let request):
            return attachmentAttributes(
                image: htmlMediaCardImage(request: request, baseFont: baseFont, configuration: configuration),
                bounds: CGRect(origin: .zero, size: htmlMediaCardSize(baseFont: baseFont, configuration: configuration))
            )
        case .table, .htmlBlock, .htmlInline:
            return nil
        }
    }

    private static func containsSourcePreviewAttachment(_ styles: [MarkdownStyleValue]) -> Bool {
        styles.contains { style in
            if case .imageAttachment(let role) = style,
               case .sourcePreview = role {
                return true
            }
            return false
        }
    }

    private static func attachmentAttributes(
        image: NSImage,
        requestedWidth: CGFloat?,
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> [NSAttributedString.Key: Any]? {
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return nil }

        let targetWidth: CGFloat
        if let requestedWidth, requestedWidth > 0 {
            targetWidth = max(configuration.imageEmbed.minimumWidth, requestedWidth)
        } else {
            targetWidth = min(originalSize.width, configuration.imageEmbed.fallbackMaxWidth)
        }
        let scale = targetWidth / originalSize.width
        return attachmentAttributes(
            image: image,
            bounds: CGRect(x: 0, y: baseFont.descender, width: originalSize.width * scale, height: originalSize.height * scale)
        )
    }

    private static func attachmentAttributes(
        image: NSImage,
        bounds: CGRect
    ) -> [NSAttributedString.Key: Any] {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = bounds
        return [
            .attachment: attachment,
            .foregroundColor: NSColor.clear
        ]
    }

    private static func htmlMediaCardSize(
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> CGSize {
        CGSize(
            width: min(max(configuration.imageEmbed.fallbackMaxWidth, 360), 560),
            height: max(76, ceil(baseFont.pointSize * 4.7))
        )
    }

    private static func htmlMediaCardImage(
        request: MarkdownHTMLMediaRequest,
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSImage {
        let size = htmlMediaCardSize(baseFont: baseFont, configuration: configuration)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let bounds = CGRect(origin: .zero, size: size)
        let background = configuration.theme.codeBlockBackground.withAlphaComponent(0.78)
        let border = configuration.theme.tableBorder.withAlphaComponent(0.85)
        background.setFill()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        path.fill()
        border.setStroke()
        path.lineWidth = 1
        path.stroke()

        let titleText = request.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = "\(request.kind.rawValue.uppercased())  \((titleText?.isEmpty == false ? titleText : nil) ?? "Media")"
        let source = request.source
        draw(
            title,
            in: CGRect(x: 18, y: size.height - 32, width: size.width - 36, height: 20),
            font: NSFont.systemFont(ofSize: max(12, baseFont.pointSize * 0.82), weight: .semibold),
            color: configuration.theme.bodyText
        )
        draw(
            source,
            in: CGRect(x: 18, y: size.height - 58, width: size.width - 36, height: 20),
            font: NSFont.monospacedSystemFont(ofSize: max(11, baseFont.pointSize * 0.75), weight: .regular),
            color: configuration.theme.mutedText
        )
        return image
    }

    private static func tableOfContentsCardImage(
        request: MarkdownTOCRequest,
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSImage {
        let visibleItems = Array(request.items.prefix(9))
        let rowHeight = max(18, ceil(baseFont.pointSize * 1.18))
        let size = CGSize(width: min(max(configuration.imageEmbed.fallbackMaxWidth, 360), 560), height: 54 + CGFloat(max(visibleItems.count, 1)) * rowHeight)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let bounds = CGRect(origin: .zero, size: size)
        configuration.theme.blockQuoteBackground.withAlphaComponent(0.9).setFill()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        path.fill()
        configuration.theme.tableBorder.withAlphaComponent(0.85).setStroke()
        path.lineWidth = 1
        path.stroke()

        draw(
            "Table of Contents",
            in: CGRect(x: 18, y: size.height - 34, width: size.width - 36, height: 22),
            font: NSFont.systemFont(ofSize: max(13, baseFont.pointSize * 0.9), weight: .semibold),
            color: configuration.theme.bodyText
        )
        if visibleItems.isEmpty {
            draw(
                "No headings",
                in: CGRect(x: 18, y: size.height - 58, width: size.width - 36, height: 18),
                font: NSFont.systemFont(ofSize: max(11, baseFont.pointSize * 0.78)),
                color: configuration.theme.mutedText
            )
        } else {
            for (index, item) in visibleItems.enumerated() {
                let indent = CGFloat(max(0, item.level - 1)) * 14
                draw(
                    item.title,
                    in: CGRect(
                        x: 18 + indent,
                        y: size.height - 58 - CGFloat(index) * rowHeight,
                        width: size.width - 36 - indent,
                        height: rowHeight
                    ),
                    font: NSFont.systemFont(ofSize: max(11, baseFont.pointSize * 0.78)),
                    color: configuration.theme.link
                )
            }
        }
        return image
    }

    private static func pageBreakImage(
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSImage {
        let size = CGSize(width: min(max(configuration.imageEmbed.fallbackMaxWidth, 360), 560), height: 34)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let y = size.height / 2
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 16, y: y))
        path.line(to: CGPoint(x: size.width - 16, y: y))
        path.lineWidth = 1
        path.setLineDash([6, 4], count: 2, phase: 0)
        configuration.theme.horizontalRule.setStroke()
        path.stroke()
        draw(
            "Page Break",
            in: CGRect(x: (size.width - 92) / 2, y: y - 10, width: 92, height: 20),
            font: NSFont.systemFont(ofSize: max(10, baseFont.pointSize * 0.72), weight: .medium),
            color: configuration.theme.mutedText,
            background: configuration.theme.codeBlockBackground
        )
        return image
    }

    private static func draw(
        _ text: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        background: NSColor? = nil
    ) {
        if let background {
            background.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: -6, dy: -1), xRadius: 5, yRadius: 5).fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
    }

    private static func font(
        for role: FontRole,
        baseFont: NSFont,
        fontName: String,
        codeFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSFont {
        switch role {
        case .body:
            return baseFont
        case .heading(let level):
            let size = baseFont.pointSize * configuration.headings.fontMultiplier(for: level)
            let headingBase = NSFont(name: fontName, size: size) ?? NSFont.systemFont(ofSize: size)
            return NSFontManager.shared.convert(headingBase, toHaveTrait: .boldFontMask)
        case .bold:
            return baseFont.withSymbolicTraits(.bold) ?? NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        case .italic:
            return baseFont.withSymbolicTraits(.italic) ?? NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
        case .boldItalic:
            return baseFont.withSymbolicTraits([.bold, .italic])
                ?? NSFontManager.shared.convert(baseFont, toHaveTrait: [.boldFontMask, .italicFontMask])
        case .code:
            return codeFont
        case .marker:
            return NSFont.systemFont(ofSize: configuration.markers.hiddenMarkerFontSize)
        case .hiddenMarker:
            return NSFont.systemFont(ofSize: configuration.markers.hiddenMarkerFontSize)
        }
    }

    private static func tableHeaderFont(
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSFont {
        let weight = min(max(configuration.theme.tableHeaderFontWeight, -1), 1)
        let descriptor = baseFont.fontDescriptor.addingAttributes([
            .traits: [NSFontDescriptor.TraitKey.weight: weight]
        ])
        return NSFont(descriptor: descriptor, size: baseFont.pointSize)
            ?? (weight <= 0
                ? baseFont
                : NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask))
    }

    private static func paragraphStyle(
        for role: ParagraphRole,
        baseFont: NSFont,
        codeFont: NSFont,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let baseLineHeight = ceil(
            layoutBridge?.defaultLineHeight(for: baseFont)
            ?? (baseFont.ascender - baseFont.descender + baseFont.leading)
        )

        switch role {
        case .body:
            let lineHeight = configuration.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.paragraph.spacingFactor)
        case .heading(let level):
            let headingFont = font(
                for: .heading(level: level),
                baseFont: baseFont,
                fontName: baseFont.fontName,
                codeFont: codeFont,
                configuration: configuration
            )
            let headingBaseLineHeight = ceil(
                layoutBridge?.defaultLineHeight(for: headingFont)
                ?? (headingFont.ascender - headingFont.descender + headingFont.leading)
            )
            let headingLineHeight = configuration.paragraph.resolvedLineHeight(
                baseLineHeight: headingBaseLineHeight,
                extraSpacing: 1
            )
            style.minimumLineHeight = headingLineHeight
            style.maximumLineHeight = headingLineHeight
            style.paragraphSpacingBefore = headingFont.pointSize * configuration.headings.topSpacingEm(for: level)
            style.paragraphSpacing = ceil(baseLineHeight * configuration.paragraph.spacingFactor)
        case .codeBlock:
            let codeBaseLineHeight = ceil(
                layoutBridge?.defaultLineHeight(for: codeFont)
                ?? (codeFont.ascender - codeFont.descender + codeFont.leading)
            )
            let lineHeight = configuration.paragraph.resolvedLineHeight(
                baseLineHeight: codeBaseLineHeight,
                extraSpacing: 0
            )
            style.lineBreakMode = .byCharWrapping
            style.paragraphSpacingBefore = configuration.codeBlock.paragraphSpacing
            style.paragraphSpacing = configuration.codeBlock.paragraphSpacing
            style.headIndent = configuration.codeBlock.horizontalIndent
            style.firstLineHeadIndent = configuration.codeBlock.horizontalIndent
            style.tailIndent = -configuration.codeBlock.horizontalIndent
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
        case .blockQuote(let level), .callout(_, let level):
            let indent = CGFloat(max(level, 1)) * configuration.blockQuote.indentPerLevel
            let lineHeight = configuration.paragraph.resolvedLineHeight(
                baseLineHeight: baseLineHeight,
                extraSpacing: configuration.blockQuote.extraLineHeight
            )
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.paragraph.spacingFactor)
            style.headIndent = indent
            style.firstLineHeadIndent = indent
            style.tailIndent = -indent
        case .list(let indentLevel, _):
            let lineHeight = configuration.paragraph.resolvedLineHeight(
                baseLineHeight: baseLineHeight,
                extraSpacing: configuration.lists.extraLineHeight
            )
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.paragraph.spacingFactor)
            let targetFirstLineIndent = CGFloat(indentLevel) * configuration.lists.indentPerLevel
            let visibleWYSIWYGIndentWidth = configuration.editingMode == .wysiwyg
                ? listLeadingWhitespaceWidth(indentLevel: indentLevel, baseFont: baseFont)
                : 0
            style.firstLineHeadIndent = max(0, targetFirstLineIndent - visibleWYSIWYGIndentWidth)
            style.headIndent = CGFloat(indentLevel + 1) * configuration.lists.indentPerLevel
            style.defaultTabInterval = configuration.lists.indentPerLevel
        case .imageBlock:
            let lineHeight = configuration.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacingBefore = configuration.imageEmbed.paragraphSpacing
            style.paragraphSpacing = configuration.imageEmbed.paragraphSpacing
            style.alignment = .center
        }

        if role.usesThemeParagraphAlignment {
            style.alignment = configuration.paragraph.alignment.appKitTextAlignment
        }

        return style
    }

    private static func listLeadingWhitespaceWidth(indentLevel: Int, baseFont: NSFont) -> CGFloat {
        guard indentLevel > 0 else { return 0 }
        let visibleIndent = String(repeating: "  ", count: indentLevel) as NSString
        return visibleIndent.size(withAttributes: [.font: baseFont]).width
    }

    private static func applySourcePreviewContentIndent(to attrs: inout [NSAttributedString.Key: Any]) {
        let style = (attrs[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle
            ?? NSMutableParagraphStyle()
        let indent: CGFloat = 24
        style.firstLineHeadIndent += indent
        style.headIndent += indent
        attrs[.paragraphStyle] = style
    }

    private static func sourcePreviewLabelParagraphStyle(baseFont: NSFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let lineHeight = max(ceil(baseFont.ascender - baseFont.descender + baseFont.leading), 30)
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.paragraphSpacing = sourcePreviewContentTopPadding
        return style
    }

    private static func horizontalRuleParagraphStyle(
        baseFont: NSFont,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let baseLineHeight = ceil(
            layoutBridge?.defaultLineHeight(for: baseFont)
            ?? (baseFont.ascender - baseFont.descender + baseFont.leading)
        )
        let lineHeight = configuration.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.paragraphSpacingBefore = ceil(baseLineHeight * 0.35)
        style.paragraphSpacing = ceil(baseLineHeight * configuration.paragraph.spacingFactor)
        return style
    }

    static func tableParagraphStyle(
        baseFont: NSFont,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration,
        columns: [MarkdownTableColumn] = []
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let baseLineHeight = ceil(baseFont.ascender - baseFont.descender + baseFont.leading)
        let lineHeight = configuration.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
        let tabInterval = max(128, ceil(baseFont.pointSize * 10))
        let tableWidth = layoutBridge?.tableLayoutWidth
        style.minimumLineHeight = lineHeight + 4
        style.maximumLineHeight = lineHeight + 4
        style.paragraphSpacing = 0
        style.lineBreakMode = .byCharWrapping
        style.defaultTabInterval = tabInterval
        let alignmentByColumn = Dictionary(uniqueKeysWithValues: columns.map { ($0.index, $0.alignment) })
        let actualColumnCount = (columns.map(\.index).max() ?? -1) + 1
        let tabStopCount = max(12, actualColumnCount)
        style.tabStops = (0..<tabStopCount).map { column in
            let alignment = alignmentByColumn[column] ?? .none
            return NSTextTab(
                textAlignment: textAlignment(for: alignment),
                location: tableTabLocation(
                    column: column,
                    alignment: alignment,
                    tabInterval: tabInterval,
                    actualColumnCount: actualColumnCount,
                    tableWidth: tableWidth
                )
            )
        }
        return style
    }

    private static func textAlignment(for tableAlignment: MarkdownTableAlignment) -> NSTextAlignment {
        switch tableAlignment {
        case .right:
            return .right
        case .center:
            return .center
        case .none, .left:
            return .left
        }
    }

    private static func tableTabLocation(
        column: Int,
        alignment: MarkdownTableAlignment,
        tabInterval: CGFloat,
        actualColumnCount: Int,
        tableWidth: CGFloat?
    ) -> CGFloat {
        let left = CGFloat(column) * tabInterval + 6
        let fixedRight = CGFloat(column + 1) * tabInterval - 18
        let isTrailingActualColumn = actualColumnCount > 0 && column == actualColumnCount - 1
        let right = isTrailingActualColumn
            ? max(fixedRight, (tableWidth ?? fixedRight) - 18)
            : fixedRight
        switch alignment {
        case .right:
            return right
        case .center:
            return (left + right) / 2
        case .none, .left:
            return left
        }
    }
}

private extension Array where Element == MarkdownStyleValue {
    var containsCodeBlockParagraph: Bool {
        contains {
            if case .paragraph(.codeBlock) = $0 {
                return true
            }
            return false
        }
    }
}

private extension ParagraphRole {
    var usesThemeParagraphAlignment: Bool {
        switch self {
        case .body, .heading, .blockQuote, .callout, .list:
            return true
        case .codeBlock, .imageBlock:
            return false
        }
    }
}

private extension MarkdownParagraphAlignment {
    var appKitTextAlignment: NSTextAlignment {
        switch self {
        case .natural:
            return .natural
        case .left:
            return .left
        case .center:
            return .center
        case .right:
            return .right
        case .justified:
            return .justified
        }
    }
}

private extension NSFont {
    func withSymbolicTraits(_ traits: NSFontDescriptor.SymbolicTraits) -> NSFont? {
        NSFont(descriptor: fontDescriptor.withSymbolicTraits(traits), size: pointSize)
    }
}
