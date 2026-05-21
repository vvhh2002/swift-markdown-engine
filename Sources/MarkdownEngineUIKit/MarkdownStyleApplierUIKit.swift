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

    public static func attributes(
        for styles: [MarkdownStyleValue],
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
                    attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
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
                attrs[.backgroundColor] = configuration.theme.codeBlockBackground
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
                    attrs[.blockQuoteBarColor] = configuration.theme.mutedText
                }
                if case .callout(_, let level) = role {
                    attrs[.blockQuoteLevel] = max(level, 1)
                    attrs[.blockQuoteBarColor] = configuration.theme.mutedText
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
                attrs[.markdownTableBorderColor] = configuration.theme.mutedText.withAlphaComponent(0.32)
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
                case .headerRow, .headerCell:
                    attrs[.markdownTableHeader] = true
                    attrs[.font] = baseFont.withSymbolicTraits(.traitBold)
                case .delimiterRow:
                    attrs[.foregroundColor] = configuration.theme.mutedText
                    attrs[.font] = codeFont
                case .bodyRow, .bodyCell:
                    break
                }
            case .horizontalRule:
                attrs[.horizontalRule] = true
                attrs[.horizontalRuleColor] = configuration.theme.mutedText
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
                attrs[.backgroundColor] = UIColor.systemYellow.withAlphaComponent(0.35)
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
            case .taskCheckbox, .htmlMedia, .sourcePreviewLabel:
                continue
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
            case .latexInline, .latexBlock:
                let isBlock = role == .latexBlock
                let latex = latexSource(in: attributedString.string, range: range, isBlock: isBlock)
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
        case .htmlMedia, .table, .htmlBlock, .htmlInline:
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

    private static func latexSource(in text: String, range: NSRange, isBlock: Bool) -> String {
        let nsText = text as NSString
        guard range.location >= 0, range.location + range.length <= nsText.length else { return "" }
        let raw = nsText.substring(with: range)
        if isBlock, raw.hasPrefix("$$"), raw.hasSuffix("$$") {
            return String(raw.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !isBlock, raw.hasPrefix("$"), raw.hasSuffix("$") {
            return String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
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
#endif
