#if canImport(UIKit)
import UIKit
import MarkdownEngineCore

public enum MarkdownStyleApplierUIKit {
    public static func apply(
        plans: [StyledRangePlan],
        to attributedString: NSMutableAttributedString,
        baseFont: UIFont,
        codeFont: UIFont,
        configuration: MarkdownEditorConfiguration,
        tableLayoutWidth: CGFloat? = nil
    ) {
        for plan in plans {
            let attrs = attributes(
                for: plan.styles,
                range: plan.range,
                baseFont: baseFont,
                codeFont: codeFont,
                configuration: configuration,
                tableLayoutWidth: tableLayoutWidth
            )
            if !attrs.isEmpty {
                attributedString.addAttributes(attrs, range: plan.range)
            }
            applyAttachmentIfNeeded(
                styles: plan.styles,
                range: plan.range,
                to: attributedString,
                baseFont: baseFont,
                configuration: configuration
            )
        }
    }

    /// - parameter range: Display range of the plan the styles belong to. Table
    ///   row styles tag their row by this location; callers that only inspect
    ///   style attributes may omit it.
    public static func attributes(
        for styles: [MarkdownStyleValue],
        range: NSRange = NSRange(location: NSNotFound, length: 0),
        baseFont: UIFont,
        codeFont: UIFont,
        configuration: MarkdownEditorConfiguration,
        tableLayoutWidth: CGFloat? = nil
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
                        // Keep in sync with the AppKit applier: footnote markers are
                        // raised labels rather than underlined links.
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
                    if exists, let id, let url = UIKitMarkdownLink.wikiLinkURL(id: id) {
                        attrs[.link] = url
                        attrs[.foregroundColor] = configuration.theme.link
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
                attrs[.font] = font(for: role, baseFont: baseFont, codeFont: codeFont, configuration: configuration)
                if role == .hiddenMarker {
                    attrs[.foregroundColor] = UIColor.clear
                }
            case .paragraph(let role):
                attrs[.paragraphStyle] = paragraphStyle(for: role, baseFont: baseFont, codeFont: codeFont, configuration: configuration)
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
                }
                if case .sourcePreviewLabel(let label) = role {
                    attrs[.markdownSourcePreviewLabel] = label
                    attrs[.font] = UIFont.systemFont(ofSize: 0.1)
                    attrs[.foregroundColor] = UIColor.clear
                    attrs[.backgroundColor] = UIColor.clear
                    attrs[.paragraphStyle] = sourcePreviewLabelParagraphStyle(baseFont: baseFont)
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
                        configuration: configuration,
                        tableLayoutWidth: tableLayoutWidth
                    )
                case .columnLayout(let columns):
                    attrs[.paragraphStyle] = tableParagraphStyle(
                        baseFont: baseFont,
                        configuration: configuration,
                        tableLayoutWidth: tableLayoutWidth,
                        columns: columns
                    )
                case .headerRow:
                    attrs[.markdownTableRowKey] = range.location
                    attrs[.markdownTableHeader] = true
                    attrs[.backgroundColor] = configuration.theme.tableHeaderBackground
                    attrs[.font] = tableHeaderFont(baseFont: baseFont, configuration: configuration)
                case .headerCell(let column, let alignment):
                    attrs[.markdownTableCellColumn] = column
                    attrs[.markdownTableCellAlignment] = alignment.rawValue
                    attrs[.markdownTableHeader] = true
                    attrs[.backgroundColor] = configuration.theme.tableHeaderBackground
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
                attrs[.foregroundColor] = UIColor.clear
                attrs[.paragraphStyle] = horizontalRuleParagraphStyle(
                    baseFont: baseFont,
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
                break
            case .syntaxToken(let kind):
                if let color = configuration.theme.syntaxTokenColors[kind] {
                    attrs[.foregroundColor] = color
                } else if let color = decodedSyntaxTokenColor(from: kind) {
                    attrs[.foregroundColor] = color
                }
            }
        }

        return attrs
    }

    private static func decodedSyntaxTokenColor(from kind: String) -> UIColor? {
        let prefix = "highlighter.rgba."
        guard kind.hasPrefix(prefix) else { return nil }
        let hex = String(kind.dropFirst(prefix.count))
        guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((value >> 24) & 0xFF) / 255.0,
            green: CGFloat((value >> 16) & 0xFF) / 255.0,
            blue: CGFloat((value >> 8) & 0xFF) / 255.0,
            alpha: CGFloat(value & 0xFF) / 255.0
        )
    }

    private static func applyAttachmentIfNeeded(
        styles: [MarkdownStyleValue],
        range: NSRange,
        to attributedString: NSMutableAttributedString,
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) {
        guard range.length > 0,
              range.location >= 0,
              range.location + range.length <= attributedString.length else { return }

        for style in styles {
            guard case .imageAttachment(let role) = style else { continue }
            switch role {
            case .taskCheckbox, .sourcePreviewLabel:
                continue
            case .htmlMedia(let request):
                let image = htmlMediaCardImage(request: request, baseFont: baseFont, configuration: configuration)
                applyImageAttachment(
                    image,
                    bounds: CGRect(origin: .zero, size: image.size),
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    paragraphSpacing: configuration.core.imageEmbed.paragraphSpacing,
                    hidesRemainingCharacters: true
                )
            case .tableOfContents(let request):
                let image = tableOfContentsCardImage(request: request, baseFont: baseFont, configuration: configuration)
                applyImageAttachment(
                    image,
                    bounds: CGRect(origin: .zero, size: image.size),
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    paragraphSpacing: configuration.core.imageEmbed.paragraphSpacing,
                    hidesRemainingCharacters: true
                )
            case .pageBreak:
                let image = pageBreakImage(baseFont: baseFont, configuration: configuration)
                applyImageAttachment(
                    image,
                    bounds: CGRect(origin: .zero, size: image.size),
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    paragraphSpacing: configuration.core.imageEmbed.paragraphSpacing,
                    hidesRemainingCharacters: true
                )
            case .sourcePreview(let request):
                applySourcePreviewAttachmentIfNeeded(
                    request,
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    configuration: configuration
                )
            case .embeddedImage(let reference):
                guard let image = configuration.services.images.image(for: reference) else { continue }
                applyImageAttachment(
                    image,
                    requestedWidth: reference.requestedWidth,
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    configuration: configuration,
                    hidesRemainingCharacters: true
                )
            case .markdownImage(let request):
                guard let image = configuration.services.images.image(for: request) else { continue }
                applyImageAttachment(
                    image,
                    requestedWidth: nil,
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    configuration: configuration,
                    hidesRemainingCharacters: true
                )
            case .mermaidDiagram(let request):
                guard let result = configuration.services.diagrams.render(
                    diagram: request,
                    theme: configuration.theme
                ) else { continue }
                applyImageAttachment(
                    result.image,
                    bounds: CGRect(origin: .zero, size: result.size),
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    paragraphSpacing: configuration.core.codeBlock.paragraphSpacing,
                    hidesRemainingCharacters: true
                )
            case .latexInline(let latex), .latexBlock(let latex):
                let isBlock: Bool
                if case .latexBlock = role {
                    isBlock = true
                } else {
                    isBlock = false
                }
                guard !latex.isEmpty,
                      let result = configuration.services.latex.render(
                        latex: latex,
                        fontSize: baseFont.pointSize,
                        theme: configuration.theme
                      ) else { continue }
                applyImageAttachment(
                    result.image,
                    bounds: CGRect(
                        x: 0,
                        y: result.baselineOffset,
                        width: result.size.width,
                        height: result.size.height
                    ),
                    range: range,
                    to: attributedString,
                    baseFont: baseFont,
                    paragraphSpacing: isBlock ? configuration.core.blockLatex.paragraphSpacing : nil,
                    hidesRemainingCharacters: true
                )
            }
        }
    }

    private static func applySourcePreviewAttachmentIfNeeded(
        _ request: MarkdownSourcePreviewRequest,
        range: NSRange,
        to attributedString: NSMutableAttributedString,
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) {
        switch request.kind {
        case .markdownImage(let imageRequest):
            guard let image = configuration.services.images.image(for: imageRequest) else { return }
            applyImageAttachment(
                image,
                requestedWidth: nil,
                range: range,
                to: attributedString,
                baseFont: baseFont,
                configuration: configuration,
                hidesRemainingCharacters: false
            )
        case .embeddedImage(let reference):
            guard let image = configuration.services.images.image(for: reference) else { return }
            applyImageAttachment(
                image,
                requestedWidth: reference.requestedWidth,
                range: range,
                to: attributedString,
                baseFont: baseFont,
                configuration: configuration,
                hidesRemainingCharacters: false
            )
        case .mermaidDiagram(let diagram):
            guard let result = configuration.services.diagrams.render(
                diagram: diagram,
                theme: configuration.theme
            ) else { return }
            applyImageAttachment(
                result.image,
                bounds: CGRect(origin: .zero, size: result.size),
                range: range,
                to: attributedString,
                baseFont: baseFont,
                paragraphSpacing: configuration.core.codeBlock.paragraphSpacing,
                hidesRemainingCharacters: false
            )
        case .latexBlock(let source), .latexInline(let source):
            guard !source.isEmpty,
                  let result = configuration.services.latex.render(
                    latex: source,
                    fontSize: baseFont.pointSize,
                    theme: configuration.theme
                  ) else { return }
            applyImageAttachment(
                result.image,
                bounds: CGRect(
                    x: 0,
                    y: result.baselineOffset,
                    width: result.size.width,
                    height: result.size.height
                ),
                range: range,
                to: attributedString,
                baseFont: baseFont,
                paragraphSpacing: nil,
                hidesRemainingCharacters: false
            )
        case .htmlMedia(let request):
            let image = htmlMediaCardImage(request: request, baseFont: baseFont, configuration: configuration)
            applyImageAttachment(
                image,
                bounds: CGRect(origin: .zero, size: image.size),
                range: range,
                to: attributedString,
                baseFont: baseFont,
                paragraphSpacing: configuration.core.imageEmbed.paragraphSpacing,
                hidesRemainingCharacters: false
            )
        case .table, .htmlBlock, .htmlInline:
            return
        }
    }

    private static func applyImageAttachment(
        _ image: UIImage,
        requestedWidth: CGFloat?,
        range: NSRange,
        to attributedString: NSMutableAttributedString,
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration,
        hidesRemainingCharacters: Bool
    ) {
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return }

        let targetWidth: CGFloat
        if let requestedWidth, requestedWidth > 0 {
            targetWidth = max(configuration.core.imageEmbed.minimumWidth, requestedWidth)
        } else {
            targetWidth = min(originalSize.width, configuration.core.imageEmbed.fallbackMaxWidth)
        }
        let scale = targetWidth / originalSize.width
        let bounds = CGRect(x: 0, y: 0, width: originalSize.width * scale, height: originalSize.height * scale)
        applyImageAttachment(
            image,
            bounds: bounds,
            range: range,
            to: attributedString,
            baseFont: baseFont,
            paragraphSpacing: configuration.core.imageEmbed.paragraphSpacing,
            hidesRemainingCharacters: hidesRemainingCharacters
        )
    }

    private static func applyImageAttachment(
        _ image: UIImage,
        bounds: CGRect,
        range: NSRange,
        to attributedString: NSMutableAttributedString,
        baseFont: UIFont,
        paragraphSpacing: CGFloat?,
        hidesRemainingCharacters: Bool
    ) {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = bounds

        let firstCharacterRange = NSRange(location: range.location, length: 1)
        attributedString.addAttributes([
            .attachment: attachment,
            .foregroundColor: UIColor.clear
        ], range: firstCharacterRange)

        if hidesRemainingCharacters, range.length > 1 {
            attributedString.addAttributes([
                .foregroundColor: UIColor.clear,
                .font: UIFont.systemFont(ofSize: 0.1)
            ], range: NSRange(location: range.location + 1, length: range.length - 1))
        }

        if let paragraphSpacing {
            let style = (attributedString.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?
                .mutableCopy() as? NSMutableParagraphStyle
                ?? NSMutableParagraphStyle()
            style.minimumLineHeight = max(ceil(baseFont.lineHeight), bounds.height)
            style.maximumLineHeight = max(ceil(baseFont.lineHeight), bounds.height)
            style.paragraphSpacingBefore = paragraphSpacing
            style.paragraphSpacing = paragraphSpacing
            attributedString.addAttribute(.paragraphStyle, value: style, range: range)
        }
    }

    private static func htmlMediaCardImage(
        request: MarkdownHTMLMediaRequest,
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> UIImage {
        let size = cardSize(baseFont: baseFont, configuration: configuration, rowCount: 2)
        return renderCard(size: size, configuration: configuration) { context, size in
            let titleText = request.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            draw(
                "\(request.kind.rawValue.uppercased())  \((titleText?.isEmpty == false ? titleText : nil) ?? "Media")",
                in: CGRect(x: 18, y: 14, width: size.width - 36, height: 22),
                font: UIFont.systemFont(ofSize: max(12, baseFont.pointSize * 0.82), weight: .semibold),
                color: configuration.theme.bodyText
            )
            draw(
                request.source,
                in: CGRect(x: 18, y: 42, width: size.width - 36, height: 20),
                font: UIFont.monospacedSystemFont(ofSize: max(11, baseFont.pointSize * 0.75), weight: .regular),
                color: configuration.theme.mutedText
            )
        }
    }

    private static func tableOfContentsCardImage(
        request: MarkdownTOCRequest,
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> UIImage {
        let items = Array(request.items.prefix(9))
        let size = cardSize(baseFont: baseFont, configuration: configuration, rowCount: max(items.count, 1) + 1)
        return renderCard(size: size, configuration: configuration) { _, size in
            draw(
                "Table of Contents",
                in: CGRect(x: 18, y: 14, width: size.width - 36, height: 22),
                font: UIFont.systemFont(ofSize: max(13, baseFont.pointSize * 0.9), weight: .semibold),
                color: configuration.theme.bodyText
            )
            if items.isEmpty {
                draw(
                    "No headings",
                    in: CGRect(x: 18, y: 42, width: size.width - 36, height: 20),
                    font: UIFont.systemFont(ofSize: max(11, baseFont.pointSize * 0.78)),
                    color: configuration.theme.mutedText
                )
            } else {
                let rowHeight = max(18, ceil(baseFont.pointSize * 1.18))
                for (index, item) in items.enumerated() {
                    let indent = CGFloat(max(0, item.level - 1)) * 14
                    draw(
                        item.title,
                        in: CGRect(
                            x: 18 + indent,
                            y: 42 + CGFloat(index) * rowHeight,
                            width: size.width - 36 - indent,
                            height: rowHeight
                        ),
                        font: UIFont.systemFont(ofSize: max(11, baseFont.pointSize * 0.78)),
                        color: configuration.theme.link
                    )
                }
            }
        }
    }

    private static func pageBreakImage(
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> UIImage {
        let size = CGSize(width: min(max(configuration.core.imageEmbed.fallbackMaxWidth, 360), 560), height: 34)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            cg.setStrokeColor(configuration.theme.horizontalRule.cgColor)
            cg.setLineWidth(1)
            cg.setLineDash(phase: 0, lengths: [6, 4])
            let y = size.height / 2
            cg.move(to: CGPoint(x: 16, y: y))
            cg.addLine(to: CGPoint(x: size.width - 16, y: y))
            cg.strokePath()
            let labelRect = CGRect(x: (size.width - 92) / 2, y: y - 10, width: 92, height: 20)
            UIBezierPath(roundedRect: labelRect.insetBy(dx: -6, dy: -1), cornerRadius: 5).addClip()
            configuration.theme.codeBlockBackground.setFill()
            UIRectFill(labelRect.insetBy(dx: -6, dy: -1))
            draw(
                "Page Break",
                in: labelRect,
                font: UIFont.systemFont(ofSize: max(10, baseFont.pointSize * 0.72), weight: .medium),
                color: configuration.theme.mutedText,
                alignment: .center
            )
        }
    }

    private static func cardSize(
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration,
        rowCount: Int
    ) -> CGSize {
        let rowHeight = max(18, ceil(baseFont.pointSize * 1.18))
        return CGSize(
            width: min(max(configuration.core.imageEmbed.fallbackMaxWidth, 360), 560),
            height: max(76, 36 + CGFloat(rowCount) * rowHeight)
        )
    }

    private static func renderCard(
        size: CGSize,
        configuration: MarkdownEditorConfiguration,
        drawContent: (UIGraphicsImageRendererContext, CGSize) -> Void
    ) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 8)
            configuration.theme.codeBlockBackground.withAlphaComponent(0.78).setFill()
            path.fill()
            configuration.theme.tableBorder.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1
            path.stroke()
            drawContent(context, size)
        }
    }

    private static func draw(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        alignment: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = alignment
        (text as NSString).draw(in: rect, withAttributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
    }

    private static func font(
        for role: FontRole,
        baseFont: UIFont,
        codeFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> UIFont {
        switch role {
        case .body:
            return baseFont
        case .heading(let level):
            let size = baseFont.pointSize * configuration.core.headings.fontMultiplier(for: level)
            let descriptor = baseFont.fontDescriptor.withSymbolicTraits(.traitBold) ?? baseFont.fontDescriptor
            return UIFont(descriptor: descriptor, size: size)
        case .bold:
            return baseFont.withSymbolicTraits(.traitBold)
        case .italic:
            return baseFont.withSymbolicTraits(.traitItalic)
        case .boldItalic:
            return baseFont.withSymbolicTraits([.traitBold, .traitItalic])
        case .code:
            return codeFont
        case .marker:
            return UIFont.systemFont(ofSize: configuration.core.markers.hiddenMarkerFontSize)
        case .hiddenMarker:
            return UIFont.systemFont(ofSize: configuration.core.markers.hiddenMarkerFontSize)
        }
    }

    private static func tableHeaderFont(
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> UIFont {
        let weight = min(max(configuration.theme.tableHeaderFontWeight, -1), 1)
        let descriptor = baseFont.fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        let weighted = UIFont(descriptor: descriptor, size: baseFont.pointSize)
        return weight <= 0 ? weighted : weighted.withSymbolicTraits(.traitBold)
    }

    private static func paragraphStyle(
        for role: ParagraphRole,
        baseFont: UIFont,
        codeFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let baseLineHeight = ceil(baseFont.lineHeight)

        switch role {
        case .body:
            let lineHeight = configuration.core.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.core.paragraph.spacingFactor)
        case .heading(let level):
            let headingFont = font(for: .heading(level: level), baseFont: baseFont, codeFont: codeFont, configuration: configuration)
            let headingLineHeight = configuration.core.paragraph.resolvedLineHeight(
                baseLineHeight: ceil(headingFont.lineHeight),
                extraSpacing: 1
            )
            style.minimumLineHeight = headingLineHeight
            style.maximumLineHeight = headingLineHeight
            style.paragraphSpacingBefore = headingFont.pointSize * configuration.core.headings.topSpacingEm(for: level)
            style.paragraphSpacing = ceil(baseLineHeight * configuration.core.paragraph.spacingFactor)
        case .codeBlock:
            let lineHeight = configuration.core.paragraph.resolvedLineHeight(
                baseLineHeight: ceil(codeFont.lineHeight),
                extraSpacing: 0
            )
            style.lineBreakMode = .byCharWrapping
            style.paragraphSpacingBefore = configuration.core.codeBlock.paragraphSpacing
            style.paragraphSpacing = configuration.core.codeBlock.paragraphSpacing
            style.headIndent = configuration.core.codeBlock.horizontalIndent
            style.firstLineHeadIndent = configuration.core.codeBlock.horizontalIndent
            style.tailIndent = -configuration.core.codeBlock.horizontalIndent
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
        case .blockQuote(let level), .callout(_, let level):
            let indent = CGFloat(max(level, 1)) * configuration.core.blockQuote.indentPerLevel
            let lineHeight = configuration.core.paragraph.resolvedLineHeight(
                baseLineHeight: baseLineHeight,
                extraSpacing: configuration.core.blockQuote.extraLineHeight
            )
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.core.paragraph.spacingFactor)
            style.headIndent = indent
            style.firstLineHeadIndent = indent
            style.tailIndent = -indent
        case .list(let indentLevel, _):
            let lineHeight = configuration.core.paragraph.resolvedLineHeight(
                baseLineHeight: baseLineHeight,
                extraSpacing: configuration.core.lists.extraLineHeight
            )
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacing = ceil(baseLineHeight * configuration.core.paragraph.spacingFactor)
            let targetFirstLineIndent = CGFloat(indentLevel) * configuration.core.lists.indentPerLevel
            let visibleWYSIWYGIndentWidth = configuration.core.editingMode == .wysiwyg
                ? listLeadingWhitespaceWidth(indentLevel: indentLevel, baseFont: baseFont)
                : 0
            style.firstLineHeadIndent = max(0, targetFirstLineIndent - visibleWYSIWYGIndentWidth)
            style.headIndent = CGFloat(indentLevel + 1) * configuration.core.lists.indentPerLevel
            style.defaultTabInterval = configuration.core.lists.indentPerLevel
        case .imageBlock:
            let lineHeight = configuration.core.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            style.paragraphSpacingBefore = configuration.core.imageEmbed.paragraphSpacing
            style.paragraphSpacing = configuration.core.imageEmbed.paragraphSpacing
            style.alignment = .center
        }

        if role.usesThemeParagraphAlignment {
            style.alignment = configuration.core.paragraph.alignment.uiKitTextAlignment
        }

        return style
    }

    private static func listLeadingWhitespaceWidth(indentLevel: Int, baseFont: UIFont) -> CGFloat {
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

    private static func sourcePreviewLabelParagraphStyle(baseFont: UIFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let lineHeight = max(ceil(baseFont.lineHeight), 30)
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        return style
    }

    private static func horizontalRuleParagraphStyle(
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let baseLineHeight = ceil(baseFont.lineHeight)
        let lineHeight = configuration.core.paragraph.resolvedLineHeight(baseLineHeight: baseLineHeight)
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.paragraphSpacingBefore = ceil(baseLineHeight * 0.35)
        style.paragraphSpacing = ceil(baseLineHeight * configuration.core.paragraph.spacingFactor)
        return style
    }

    private static func tableParagraphStyle(
        baseFont: UIFont,
        configuration: MarkdownEditorConfiguration,
        tableLayoutWidth: CGFloat?,
        columns: [MarkdownTableColumn] = []
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let lineHeight = configuration.core.paragraph.resolvedLineHeight(baseLineHeight: ceil(baseFont.lineHeight))
        let tabInterval = max(128, ceil(baseFont.pointSize * 10))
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
                    tableLayoutWidth: tableLayoutWidth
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
        tableLayoutWidth: CGFloat?
    ) -> CGFloat {
        let left = CGFloat(column) * tabInterval + 6
        let fixedRight = CGFloat(column + 1) * tabInterval - 18
        let isTrailingActualColumn = actualColumnCount > 0 && column == actualColumnCount - 1
        let right = isTrailingActualColumn
            ? max(fixedRight, (tableLayoutWidth ?? fixedRight) - 18)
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

private extension UIFont {
    func withSymbolicTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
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
    var uiKitTextAlignment: NSTextAlignment {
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
#endif
