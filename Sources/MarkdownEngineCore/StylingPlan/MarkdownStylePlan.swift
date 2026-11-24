//
//  MarkdownStylePlan.swift
//  MarkdownEngineCore
//
//  Semantic style planning with no AppKit/UIKit types.
//

import Foundation

public enum FontRole: Sendable, Equatable {
    case body
    case heading(level: Int)
    case bold
    case italic
    case boldItalic
    case code
    case marker
    case hiddenMarker
}

public enum ParagraphRole: Sendable, Equatable {
    case body
    case heading(level: Int)
    case codeBlock
    case blockQuote(level: Int)
    case callout(kind: MarkdownCalloutKind, level: Int)
    case list(indentLevel: Int, checked: Bool?)
    case imageBlock
}

public enum ImageRole: Sendable, Equatable {
    case taskCheckbox(checked: Bool)
    case embeddedImage(reference: EmbeddedImageRequest)
    case markdownImage(MarkdownImageRequest)
    case htmlMedia(MarkdownHTMLMediaRequest)
    case tableOfContents(MarkdownTOCRequest)
    case mermaidDiagram(MermaidDiagramRequest)
    case pageBreak
    case latexBlock(source: String)
    case latexInline(source: String)
    case sourcePreview(MarkdownSourcePreviewRequest)
    case sourcePreviewLabel(String)
}

public enum MarkdownTableRole: Sendable, Equatable {
    case table
    case columnLayout(columns: [MarkdownTableColumn])
    case headerRow
    case delimiterRow
    case bodyRow(row: Int)
    case headerCell(column: Int, alignment: MarkdownTableAlignment)
    case bodyCell(row: Int, column: Int, alignment: MarkdownTableAlignment)
}

public enum MarkdownStyleValue: Sendable, Equatable {
    case bodyText
    case mutedText
    case disabledText
    case headingMarker
    case link(URL?)
    case wikiLink(id: String?, exists: Bool, active: Bool)
    case codeBlockBackground
    case sourcePreviewContainer
    case sourcePreviewContent
    case font(FontRole)
    case paragraph(ParagraphRole)
    case imageAttachment(ImageRole)
    case table(MarkdownTableRole)
    case horizontalRule
    case strikethrough
    case underline
    case highlight
    case abbreviation
    case subscriptText
    case superscriptText
    case spellingSuppressed
    case syntaxToken(kind: String)
}

public struct StyledRangePlan: Sendable, Equatable {
    public let range: NSRange
    public let styles: [MarkdownStyleValue]

    public init(range: NSRange, styles: [MarkdownStyleValue]) {
        self.range = range
        self.styles = styles
    }
}

private struct MarkdownStyleScope {
    let ranges: [NSRange]?

    init(
        fullRange: NSRange,
        scopedRanges: [NSRange]?,
        activeNodeIDs: Set<MarkdownMarkupNodeID>,
        sourceRevealNodeIDs: Set<MarkdownMarkupNodeID> = [],
        markup: MarkdownMarkupNode
    ) {
        guard let scopedRanges, !scopedRanges.isEmpty else {
            self.ranges = nil
            return
        }

        var clippedRanges = scopedRanges.compactMap { range -> NSRange? in
            let clipped = NSIntersectionRange(range, fullRange)
            return clipped.length > 0 ? clipped : nil
        }

        let expandedNodeIDs = activeNodeIDs.union(sourceRevealNodeIDs)
        for node in markup.descendants(includingSelf: true) where expandedNodeIDs.contains(node.markupID) {
            clippedRanges.append(node.range)
        }

        self.ranges = Self.normalized(clippedRanges)
    }

    func includes(_ range: NSRange) -> Bool {
        guard let ranges else { return true }
        return ranges.contains { scope in
            NSIntersectionRange(scope, range).length > 0
        }
    }

    private static func normalized(_ ranges: [NSRange]) -> [NSRange]? {
        let sorted = ranges
            .filter { $0.location != NSNotFound && $0.length > 0 }
            .sorted { lhs, rhs in
                lhs.location == rhs.location ? lhs.length < rhs.length : lhs.location < rhs.location
            }
        guard !sorted.isEmpty else { return nil }

        var result: [NSRange] = []
        for range in sorted {
            guard let last = result.last else {
                result.append(range)
                continue
            }

            if range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSRange(
                    location: last.location,
                    length: max(NSMaxRange(last), NSMaxRange(range)) - last.location
                )
            } else {
                result.append(range)
            }
        }
        return result
    }
}

private struct MarkdownMarkupStyleCollector: MarkdownMarkupVisitor {
    let sourceText: String
    let nsText: NSString
    let markupRoot: MarkdownMarkupNode
    let outline: MarkdownDocumentOutline
    let scope: MarkdownStyleScope
    let configuration: MarkdownCoreConfiguration
    let performanceDecision: MarkdownStylingPerformanceDecision
    let syntaxHighlighter: (any SyntaxHighlightingService)?
    let suppressedInlineRanges: [NSRange]
    let activeNodeIDs: Set<MarkdownMarkupNodeID>
    let sourceRevealNodeIDs: Set<MarkdownMarkupNodeID>
    let wikiLinkResolver: (any WikiLinkResolver)?
    let wikiLinkIDProvider: (NSRange) -> String?
    var plan: [StyledRangePlan] = []

    mutating func defaultVisit(_ node: MarkdownMarkupNode) {
        for child in node.children {
            visit(child)
        }
    }

    mutating func visitHeading(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .heading(let level) = node.kind else {
            defaultVisit(node)
            return
        }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }

        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.heading(level: level))]
        ))
        if let contentRange = node.contentRange {
            plan.append(StyledRangePlan(range: contentRange, styles: [.font(.heading(level: level))]))
        }
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.headingMarker, .font(.heading(level: level))]))
        }
        defaultVisit(node)
    }

    mutating func visitYamlFrontMatter(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }

        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.font(.code), .mutedText, .codeBlockBackground, .spellingSuppressed]
        ))
    }

    mutating func visitTocMarker(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }

        let request = outline.tocMarkers.first(where: { $0.storageRange == node.range }).map {
            MarkdownTOCRequest(items: outline.items, marker: $0)
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: request.map { [.imageAttachment(.tableOfContents($0)), .spellingSuppressed] }
                ?? [.mutedText, .spellingSuppressed]
        ))
    }

    mutating func visitPageBreak(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.imageAttachment(.pageBreak), .spellingSuppressed]
        ))
    }

    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .blockQuote(let level) = node.kind else {
            defaultVisit(node)
            return
        }
        if isActiveSourceRevealBlock(node) {
            appendActiveBlockQuoteSourceRevealBlock(for: node, level: level)
            return
        }

        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.blockQuote(level: level))]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
        }
        defaultVisit(node)
    }

    mutating func visitCallout(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .callout(let kind, let level) = node.kind else {
            defaultVisit(node)
            return
        }
        if isActiveSourceRevealBlock(node) {
            appendActiveCalloutSourceRevealBlock(for: node, kind: kind, level: level)
            return
        }

        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.callout(kind: kind, level: level))]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
        }
        defaultVisit(node)
    }

    mutating func visitThematicBreak(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActive(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.horizontalRule, .font(.hiddenMarker), .spellingSuppressed]
        ))
    }

    mutating func visitHTMLBlock(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
            return
        }
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceBlock(for: node)
            return
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.font(.code), .mutedText, .spellingSuppressed]
        ))
        defaultVisit(node)
    }

    mutating func visitCodeBlock(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        appendCodeBlock(for: node)
    }

    mutating func visitMermaidBlock(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceBlock(for: node)
            return
        }
        if !isActive(node),
           let request = mermaidDiagramRequest(for: node) {
            plan.append(StyledRangePlan(range: node.range, styles: [.imageAttachment(.mermaidDiagram(request))]))
            return
        }
        appendCodeBlock(for: node)
    }

    mutating func visitListItem(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .listItem(_, _, let indentLevel, let checked) = node.kind else {
            defaultVisit(node)
            return
        }
        if isActiveSourceRevealBlock(node) {
            appendActiveListSourceRevealBlock(for: node, indentLevel: indentLevel, checked: checked)
            return
        }

        if configuration.lists.helpersEnabled {
            plan.append(StyledRangePlan(
                range: node.range,
                styles: [.paragraph(.list(indentLevel: indentLevel, checked: checked))]
            ))
            if let checked {
                if let checkboxRange = node.markerRanges.last {
                    plan.append(StyledRangePlan(
                        range: checkboxRange,
                        styles: [.imageAttachment(.taskCheckbox(checked: checked))]
                    ))
                }
            } else {
                for markerRange in node.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            }
        }
        defaultVisit(node)
    }

    mutating func visitTable(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isActiveSourceRevealBlock(node) {
            appendActiveTableSourceRevealBlock(for: node)
            return
        }
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceBlock(for: node)
            return
        }
        let columns: [MarkdownTableColumn]
        if case .table(let tableColumns) = node.kind {
            columns = tableColumns
        } else {
            columns = []
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.table(.table), .table(.columnLayout(columns: columns)), .spellingSuppressed]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.table(.delimiterRow), .mutedText, .font(.code)]))
        }
        defaultVisit(node)
    }

    mutating func visitTableHead(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else {
            defaultVisit(node)
            return
        }
        plan.append(StyledRangePlan(range: node.range, styles: [.table(.headerRow)]))
        defaultVisit(node)
    }

    mutating func visitTableRow(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .tableRow(let index) = node.kind else {
            defaultVisit(node)
            return
        }
        if index > 0 {
            plan.append(StyledRangePlan(range: node.range, styles: [.table(.bodyRow(row: index))]))
        }
        defaultVisit(node)
    }

    mutating func visitTableCell(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              let contentRange = node.contentRange,
              case .tableCell(let row, let column, let alignment) = node.kind else {
            defaultVisit(node)
            return
        }
        let role: MarkdownTableRole = row == 0
            ? .headerCell(column: column, alignment: alignment)
            : .bodyCell(row: row, column: column, alignment: alignment)
        plan.append(StyledRangePlan(range: contentRange, styles: [.table(role)]))
        defaultVisit(node)
    }

    mutating func visitInline(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        if isSuppressedInline(node) { return }

        switch node.kind {
        case .inlineCode:
            appendInlineCode(for: node)
        case .emphasis:
            appendInlineFont(.italic, for: node)
        case .strong:
            appendInlineFont(.bold, for: node)
        case .strongEmphasis:
            appendInlineFont(.boldItalic, for: node)
        case .strikethrough:
            if let contentRange = node.contentRange {
                plan.append(StyledRangePlan(range: contentRange, styles: [.strikethrough]))
            }
            appendMutedMarkers(for: node)
        case .underline:
            appendInlineSemanticStyle(.underline, for: node)
        case .highlight:
            appendInlineSemanticStyle(.highlight, for: node)
        case .subscriptText:
            appendInlineSemanticStyle(.subscriptText, for: node)
        case .superscriptText:
            appendInlineSemanticStyle(.superscriptText, for: node)
        case .wikiLink:
            appendWikiLink(for: node)
        case .link:
            appendMarkdownLink(for: node)
        case .footnoteReference:
            appendFootnoteReference(for: node)
        case .footnoteDefinition:
            appendFootnoteDefinition(for: node)
        case .linkReferenceDefinition:
            appendLinkReferenceDefinition(for: node)
        case .image, .htmlImage:
            appendMarkdownImage(for: node)
        case .imageEmbed:
            appendImageEmbed(for: node)
        case .htmlMedia:
            appendHTMLMedia(for: node)
        case .htmlInline:
            appendHTMLInline(for: node)
        case .latexBlock:
            appendLatex(for: node, isBlock: true)
        case .latexInline:
            appendLatex(for: node, isBlock: false)
        case .escapedCharacter:
            appendMutedMarkers(for: node)
        default:
            break
        }
    }

    private func isSuppressedInline(_ node: MarkdownMarkupNode) -> Bool {
        if case .inlineCode = node.kind {
            return false
        }
        let contentRange = node.contentRange ?? node.range
        return suppressedInlineRanges.contains { codeRange in
            guard NSIntersectionRange(codeRange, node.range).length > 0 else { return false }
            // A code span may sit inside link text: the link around it is still a link.
            return codeRange.location < contentRange.location || NSMaxRange(codeRange) > NSMaxRange(contentRange)
        }
    }

    private mutating func appendCodeBlock(for node: MarkdownMarkupNode) {
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.font(.code), .codeBlockBackground, .paragraph(.codeBlock)]
        ))
        appendSyntaxHighlighting(for: node)
        let markerStyles: [MarkdownStyleValue] = isActive(node)
            ? [.mutedText, .font(.code)]
            : [.font(.hiddenMarker)]
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: markerStyles))
        }
    }

    private mutating func appendActiveSourceRevealBlock(for node: MarkdownMarkupNode) {
        if case .heading(let level) = node.kind {
            appendActiveHeadingSourceRevealBlock(for: node, level: level)
            return
        }

        let paragraphRange = nsText.paragraphRange(for: node.range)
        plan.append(StyledRangePlan(
            range: paragraphRange,
            styles: [.codeBlockBackground, .paragraph(.codeBlock), .spellingSuppressed]
        ))
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.font(.code), .spellingSuppressed]
        ))
    }

    private mutating func appendActiveBlockQuoteSourceRevealBlock(for node: MarkdownMarkupNode, level: Int) {
        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.blockQuote(level: level)), .spellingSuppressed]
        ))
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .spellingSuppressed]))
        }
        defaultVisit(node)
    }

    private mutating func appendActiveCalloutSourceRevealBlock(
        for node: MarkdownMarkupNode,
        kind: MarkdownCalloutKind,
        level: Int
    ) {
        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.callout(kind: kind, level: level)), .spellingSuppressed]
        ))
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .spellingSuppressed]))
        }
        defaultVisit(node)
    }

    private mutating func appendActiveListSourceRevealBlock(
        for node: MarkdownMarkupNode,
        indentLevel: Int,
        checked: Bool?
    ) {
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.paragraph(.list(indentLevel: indentLevel, checked: checked)), .spellingSuppressed]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .spellingSuppressed]))
        }
        defaultVisit(node)
    }

    private mutating func appendActiveTableSourceRevealBlock(for node: MarkdownMarkupNode) {
        let columns: [MarkdownTableColumn]
        if case .table(let tableColumns) = node.kind {
            columns = tableColumns
        } else {
            columns = []
        }
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.table(.table), .table(.columnLayout(columns: columns)), .spellingSuppressed]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.table(.delimiterRow), .mutedText, .font(.code)]))
        }
        defaultVisit(node)
    }

    private mutating func appendActiveHeadingSourceRevealBlock(for node: MarkdownMarkupNode, level: Int) {
        plan.append(StyledRangePlan(
            range: nsText.paragraphRange(for: node.range),
            styles: [.paragraph(.heading(level: level)), .spellingSuppressed]
        ))
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.font(.heading(level: level)), .spellingSuppressed]
        ))
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(
                range: markerRange,
                styles: [.headingMarker, .font(.heading(level: level)), .spellingSuppressed]
            ))
        }
    }

    private mutating func appendSyntaxHighlighting(for node: MarkdownMarkupNode) {
        guard let contentRange = node.contentRange else { return }
        let shouldHighlightCode =
            !performanceDecision.skipsSyntaxHighlighting
            && (!configuration.performance.isEnabled
                || contentRange.length <= configuration.performance.maxHighlightedCodeBlockLength)
        guard shouldHighlightCode else { return }

        let code = nsText.substring(with: contentRange)
        let spans = syntaxHighlighter?.highlight(code: code, language: codeLanguage(for: node)) ?? []
        for span in spans {
            let absoluteRange = NSRange(location: contentRange.location + span.range.location, length: span.range.length)
            plan.append(StyledRangePlan(range: absoluteRange, styles: [.syntaxToken(kind: span.tokenKind)]))
        }
    }

    private mutating func appendInlineCode(for node: MarkdownMarkupNode) {
        guard let contentRange = node.contentRange else { return }
        plan.append(StyledRangePlan(range: contentRange, styles: [.font(.code), .codeBlockBackground]))
        let markerStyles: [MarkdownStyleValue] = isActive(node)
            ? [.mutedText, .font(.code)]
            : [.mutedText, .font(.hiddenMarker)]
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: markerStyles))
        }
    }

    private mutating func appendInlineFont(_ font: FontRole, for node: MarkdownMarkupNode) {
        if let contentRange = node.contentRange {
            plan.append(StyledRangePlan(range: contentRange, styles: [.font(font)]))
        }
        appendMutedMarkers(for: node)
    }

    private mutating func appendInlineSemanticStyle(_ style: MarkdownStyleValue, for node: MarkdownMarkupNode) {
        if let contentRange = node.contentRange {
            plan.append(StyledRangePlan(range: contentRange, styles: [style]))
        }
        appendMutedMarkers(for: node)
    }

    private mutating func appendMutedMarkers(for node: MarkdownMarkupNode) {
        let styles: [MarkdownStyleValue] = isActiveSourceRevealInline(node)
            ? [.mutedText]
            : [.mutedText, .font(.hiddenMarker)]
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: styles))
        }
    }

    private mutating func appendWikiLink(for node: MarkdownMarkupNode) {
        guard let contentRange = node.contentRange else { return }
        let target = nsText.substring(with: contentRange)
        let resolution = wikiLinkResolver?.resolve(displayName: target, range: contentRange)
        // A wiki link is identified by its target: the id a resolver hands out for it,
        // or otherwise the target text itself. `[[target|alias]]` stores no hidden id.
        let linkID = wikiLinkIDProvider(node.range) ?? resolution?.id ?? target
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        // The alias is what a rendered `[[target|alias]]` shows, so it carries the link style.
        plan.append(StyledRangePlan(
            range: node.wikiLinkLabelRange(in: sourceText) ?? contentRange,
            styles: [.wikiLink(id: linkID, exists: resolution?.exists ?? false, active: isActive(node))]
        ))
        appendMutedMarkersWithoutHiddenFont(for: node)
    }

    private mutating func appendMarkdownLink(for node: MarkdownMarkupNode) {
        guard let contentRange = node.contentRange,
              let url = markdownLinkURL(for: node) else { return }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        plan.append(StyledRangePlan(range: contentRange, styles: isActive(node) ? [.mutedText] : [.link(url)]))
        appendMutedMarkersWithoutHiddenFont(for: node)
    }

    private mutating func appendFootnoteReference(for node: MarkdownMarkupNode) {
        guard case .footnoteReference(let id) = node.kind else { return }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if !isActive(node) {
            plan.append(StyledRangePlan(range: node.range, styles: [.link(Self.footnoteURL(for: id))]))
        }
        appendMutedMarkersWithoutHiddenFont(for: node)
    }

    private mutating func appendFootnoteDefinition(for node: MarkdownMarkupNode) {
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        appendMutedMarkersWithoutHiddenFont(for: node)
    }

    private mutating func appendLinkReferenceDefinition(for node: MarkdownMarkupNode) {
        appendMutedMarkersWithoutHiddenFont(for: node)
    }

    private mutating func appendMarkdownImage(for node: MarkdownMarkupNode) {
        guard let request = node.markdownImageRequest(in: sourceText, markup: markupRoot) else {
            return
        }

        if let paragraphRange = standaloneImageParagraphRange(for: node) {
            plan.append(StyledRangePlan(range: paragraphRange, styles: [.paragraph(.imageBlock)]))
        }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceRun(for: node)
        } else if isActiveSourceRevealInline(node) || isActiveSourceRevealBlock(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            plan.append(StyledRangePlan(
                range: node.range,
                styles: [.imageAttachment(.markdownImage(request))]
            ))
        }
    }

    private mutating func appendImageEmbed(for node: MarkdownMarkupNode) {
        guard let contentRange = node.contentRange else { return }
        let rawContent = nsText.substring(with: contentRange)
        guard let reference = EmbeddedImageRequest(content: rawContent) else {
            appendMutedMarkersWithoutHiddenFont(for: node)
            return
        }

        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if let paragraphRange = standaloneImageParagraphRange(for: node) {
            plan.append(StyledRangePlan(range: paragraphRange, styles: [.paragraph(.imageBlock)]))
        }
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceRun(for: node)
        } else if isActiveSourceRevealInline(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            plan.append(StyledRangePlan(
                range: node.range,
                styles: [.imageAttachment(.embeddedImage(reference: reference))]
            ))
        }
    }

    private mutating func appendHTMLMedia(for node: MarkdownMarkupNode) {
        guard let request = node.htmlMediaRequest(in: sourceText) else { return }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceRun(for: node)
        } else if isActiveSourceRevealInline(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            plan.append(StyledRangePlan(range: node.range, styles: [.imageAttachment(.htmlMedia(request))]))
        }
    }

    private mutating func appendHTMLInline(for node: MarkdownMarkupNode) {
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceRun(for: node)
            return
        }
        if case .htmlInline(let tagName) = node.kind,
           let contentRange = node.contentRange,
           contentRange.length > 0 {
            let styles: [MarkdownStyleValue]
            switch tagName {
            case "abbr":
                styles = [.abbreviation]
            case "u":
                styles = [.underline]
            case "s", "del":
                styles = [.strikethrough]
            case "mark":
                styles = [.highlight]
            case "sub":
                styles = [.subscriptText]
            case "sup":
                styles = [.superscriptText]
            case "kbd":
                styles = [.font(.code), .codeBlockBackground]
            default:
                styles = []
            }
            if !styles.isEmpty {
                plan.append(StyledRangePlan(range: contentRange, styles: styles))
            }
        }
        appendMutedMarkers(for: node)
    }

    private mutating func appendLatex(for node: MarkdownMarkupNode, isBlock: Bool) {
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if showsSourcePreviewSourceText(for: node) {
            appendSourcePreviewSourceRun(for: node)
        } else if isActiveSourceRevealInline(node) || isActiveSourceRevealBlock(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            let source = latexSource(for: node, isBlock: isBlock)
            let role: ImageRole = isBlock
                ? .latexBlock(source: source)
                : .latexInline(source: source)
            plan.append(StyledRangePlan(range: node.range, styles: [.imageAttachment(role)]))
        }
    }

    private func latexSource(for node: MarkdownMarkupNode, isBlock: Bool) -> String {
        let range = node.contentRange ?? node.range
        guard range.location >= 0,
              range.location + range.length <= nsText.length else {
            return ""
        }
        return nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func standaloneImageParagraphRange(for node: MarkdownMarkupNode) -> NSRange? {
        guard node.range.location != NSNotFound,
              node.range.length > 0,
              NSMaxRange(node.range) <= nsText.length else {
            return nil
        }
        for paragraph in markupRoot.descendants(includingSelf: true) where paragraph.kind == .paragraph {
            guard let contentRange = paragraph.contentRange,
                  contentRange.location != NSNotFound,
                  contentRange.location <= node.range.location,
                  NSMaxRange(node.range) <= NSMaxRange(contentRange),
                  NSMaxRange(contentRange) <= nsText.length else {
                continue
            }
            let before = NSRange(location: contentRange.location, length: node.range.location - contentRange.location)
            let after = NSRange(location: NSMaxRange(node.range), length: NSMaxRange(contentRange) - NSMaxRange(node.range))
            let hasOnlyImage = nsText.substring(with: before).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && nsText.substring(with: after).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hasOnlyImage {
                return nsText.paragraphRange(for: paragraph.range)
            }
        }
        return nil
    }

    private func isActive(_ node: MarkdownMarkupNode) -> Bool {
        activeNodeIDs.contains(node.markupID)
    }

    private func isExplicitSourceReveal(_ node: MarkdownMarkupNode) -> Bool {
        sourceRevealNodeIDs.contains(node.markupID)
    }

    private func showsSourcePreviewSourceText(for _: MarkdownMarkupNode) -> Bool {
        // Editable source mode is raw Markdown; previews can return only as a separate overlay layer.
        false
    }

    private mutating func appendSourcePreviewSourceBlock(for node: MarkdownMarkupNode) {
        let paragraphRange = nsText.paragraphRange(for: node.range)
        plan.append(StyledRangePlan(
            range: paragraphRange,
            styles: [.font(.code), .codeBlockBackground, .paragraph(.codeBlock), .spellingSuppressed]
        ))
    }

    private mutating func appendSourcePreviewSourceRun(for node: MarkdownMarkupNode) {
        var styles: [MarkdownStyleValue] = [.font(.code), .codeBlockBackground, .spellingSuppressed]
        if isStandaloneLine(range: node.range) {
            styles.append(.paragraph(.codeBlock))
        }
        plan.append(StyledRangePlan(range: node.range, styles: styles))
    }

    private func isStandaloneLine(range: NSRange) -> Bool {
        guard range.location != NSNotFound,
              range.length > 0,
              NSMaxRange(range) <= nsText.length else {
            return false
        }
        let lineRange = nsText.lineRange(for: range)
        let line = nsText.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        let source = nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        return line == source
    }

    private func isActiveSourceRevealBlock(_ node: MarkdownMarkupNode) -> Bool {
        isExplicitSourceReveal(node) || (isActive(node) && node.isSourceRevealBlockWhenActive)
    }

    private func isActiveSourceRevealInline(_ node: MarkdownMarkupNode) -> Bool {
        (isActive(node) || isExplicitSourceReveal(node)) && node.isSourceRevealInlineWhenActive
    }

    private mutating func appendMutedMarkersWithoutHiddenFont(for node: MarkdownMarkupNode) {
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
        }
    }

    private func markdownLinkURL(for node: MarkdownMarkupNode) -> URL? {
        node.markdownLinkURL(in: sourceText, markup: markupRoot)
    }

    private static func footnoteURL(for id: String) -> URL? {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? id
        return URL(string: "markdownengine-footnote://\(encoded)")
    }

    private func mermaidDiagramRequest(for node: MarkdownMarkupNode) -> MermaidDiagramRequest? {
        node.mermaidDiagramRequest(in: sourceText)
    }

    private func codeLanguage(for node: MarkdownMarkupNode) -> String? {
        node.codeLanguage(in: sourceText)
    }
}

public enum MarkdownStylePlanner {
    /// Whether a `.link` style targets a footnote definition instead of an
    /// external destination. Platform appliers render those as superscript markers.
    public static func isFootnoteLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "markdownengine-footnote"
    }

    private static let linkDataDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    public static func makePlan(
        text: String,
        activeTokenIndices: Set<Int> = [],
        tokens precomputedTokens: [MarkdownToken]? = nil,
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let document = precomputedTokens.map { MarkdownParsedDocument.parse(text, tokens: $0, configuration: configuration) }
            ?? MarkdownParsedDocument.parse(text, configuration: configuration)
        return makePlan(
            document: document,
            activeNodeIDs: document.activeNodeIDs(forTokenIndices: activeTokenIndices),
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
    }

    public static func makePlan(
        document: MarkdownParsedDocument,
        activeNodeIDs: Set<MarkdownMarkupNodeID> = [],
        sourceRevealNodeIDs: Set<MarkdownMarkupNodeID> = [],
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let text = document.text
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard configuration.editingMode != .source else {
            return []
        }
        let codeNodes = document.markup.descendants(includingSelf: true)
            .filter { $0.kind.suppressesInlineStyling }
        let performanceDecision = MarkdownStylingPerformanceRules.decision(
            for: document,
            policy: configuration.performance
        )
        let scope = MarkdownStyleScope(
            fullRange: fullRange,
            scopedRanges: scopedRanges,
            activeNodeIDs: activeNodeIDs,
            sourceRevealNodeIDs: sourceRevealNodeIDs,
            markup: document.markup
        )
        var plan: [StyledRangePlan] = []

        appendMarkupStyles(
            markup: document.markup,
            outline: document.model.outline,
            sourceText: text,
            nsText: nsText,
            codeNodes: codeNodes,
            activeNodeIDs: activeNodeIDs,
            sourceRevealNodeIDs: sourceRevealNodeIDs,
            configuration: configuration,
            performanceDecision: performanceDecision,
            syntaxHighlighter: syntaxHighlighter,
            scope: scope,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            to: &plan
        )
        appendAutoLinks(text: text, fullRange: fullRange, scopedRanges: scope.ranges, codeNodes: codeNodes, to: &plan)
        return plan
    }

    public static func makePlan(
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>,
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        makePlan(
            document: document,
            activeNodeIDs: document.activeNodeIDs(forTokenIndices: activeTokenIndices),
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
    }

    /// Build a style plan for display text whose ranges no longer match the
    /// Markdown storage string. Source-coordinate plans are generated first,
    /// then projected through `MarkdownDisplayState`.
    public static func makePlan(
        displayState: MarkdownDisplayState,
        activeTokenIndices: Set<Int> = [],
        tokens precomputedTokens: [MarkdownToken]? = nil,
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let document = precomputedTokens.map {
            MarkdownParsedDocument.parse(displayState.storage, tokens: $0, configuration: configuration)
        } ?? MarkdownParsedDocument.parse(displayState.storage, configuration: configuration)
        return makePlan(
            displayState: displayState,
            document: document,
            activeNodeIDs: document.activeNodeIDs(forTokenIndices: activeTokenIndices),
            sourceRevealNodeIDs: document.activeNodeIDs(forTokenIndices: displayState.sourceRevealTokenIndices),
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
    }

    public static func makePlan(
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeNodeIDs: Set<MarkdownMarkupNodeID> = [],
        sourceRevealNodeIDs: Set<MarkdownMarkupNodeID> = [],
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let sourcePlan = makePlan(
            document: document,
            activeNodeIDs: activeNodeIDs,
            sourceRevealNodeIDs: sourceRevealNodeIDs,
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: { sourceRange in
                if let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: sourceRange),
                   let id = wikiLinkIDProvider(displayRange) {
                    return id
                }
                return wikiLinkIDProvider(sourceRange)
            },
            syntaxHighlighter: syntaxHighlighter
        )

        let sourcePreviewSourceDisplayRanges = sourcePreviewSourceDisplayRanges(for: displayState)
        let projectedPlan = sourcePlan.flatMap { plan in
            displayState.displayRanges(intersectingStorageRange: plan.range).map { displayRange in
                StyledRangePlan(range: displayRange, styles: plan.styles)
            }
        }.filter { plan in
            !sourcePreviewSourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            }
        }
        return projectedPlan
            + sourcePreviewSourcePlans(for: displayState)
            + sourcePreviewPlans(for: displayState)
    }

    public static func makePlan(
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeTokenIndices: Set<Int>,
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        makePlan(
            displayState: displayState,
            document: document,
            activeNodeIDs: document.activeNodeIDs(forTokenIndices: activeTokenIndices),
            sourceRevealNodeIDs: document.activeNodeIDs(forTokenIndices: displayState.sourceRevealTokenIndices),
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
    }

    private static func appendMarkupStyles(
        markup: MarkdownMarkupNode,
        outline: MarkdownDocumentOutline,
        sourceText: String,
        nsText: NSString,
        codeNodes: [MarkdownMarkupNode],
        activeNodeIDs: Set<MarkdownMarkupNodeID>,
        sourceRevealNodeIDs: Set<MarkdownMarkupNodeID>,
        configuration: MarkdownCoreConfiguration,
        performanceDecision: MarkdownStylingPerformanceDecision,
        syntaxHighlighter: (any SyntaxHighlightingService)?,
        scope: MarkdownStyleScope,
        wikiLinkResolver: (any WikiLinkResolver)?,
        wikiLinkIDProvider: @escaping (NSRange) -> String?,
        to plan: inout [StyledRangePlan]
    ) {
        var collector = MarkdownMarkupStyleCollector(
            sourceText: sourceText,
            nsText: nsText,
            markupRoot: markup,
            outline: outline,
            scope: scope,
            configuration: configuration,
            performanceDecision: performanceDecision,
            syntaxHighlighter: syntaxHighlighter,
            suppressedInlineRanges: codeNodes.map(\.range),
            activeNodeIDs: activeNodeIDs,
            sourceRevealNodeIDs: sourceRevealNodeIDs,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider
        )
        collector.visit(markup)
        plan.append(contentsOf: collector.plan)
    }

    private static func appendAutoLinks(
        text: String,
        fullRange: NSRange,
        scopedRanges: [NSRange]?,
        codeNodes: [MarkdownMarkupNode],
        to plan: inout [StyledRangePlan]
    ) {
        guard let detector = linkDataDetector else { return }
        let rangesToScan: [NSRange]
        if let scopedRanges, !scopedRanges.isEmpty {
            rangesToScan = scopedRanges.compactMap {
                let clipped = NSIntersectionRange($0, fullRange)
                return clipped.length > 0 ? clipped : nil
            }
        } else {
            rangesToScan = [fullRange]
        }

        for range in rangesToScan {
            detector.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
                guard let match, let url = match.url else { return }
                if MarkdownDetection.isInsideCodeBlock(range: match.range, codeNodes: codeNodes) { return }
                plan.append(StyledRangePlan(range: match.range, styles: [.link(url)]))
            }
        }
    }

    private static func sourcePreviewSourcePlans(for displayState: MarkdownDisplayState) -> [StyledRangePlan] {
        var seenSourceRanges: Set<String> = []
        let nsStorage = displayState.storage as NSString
        var plans: [StyledRangePlan] = []

        for segment in displayState.segments {
            guard case .sourcePreview(let request) = segment.kind,
                  request.sourceRange.length > 0 else {
                continue
            }
            let key = "\(request.sourceRange.location):\(request.sourceRange.length)"
            guard seenSourceRanges.insert(key).inserted else { continue }

            var sourceStyles: [MarkdownStyleValue] = [.font(.code), .codeBlockBackground, .spellingSuppressed]
            if sourcePreviewSourceShouldUseBlockParagraph(request, storage: nsStorage) {
                sourceStyles.append(.paragraph(.codeBlock))
            }
            for range in displayState.displayRanges(intersectingStorageRange: request.sourceRange) where range.length > 0 {
                plans.append(StyledRangePlan(range: range, styles: sourceStyles))
            }
        }

        return plans
    }

    private static func sourcePreviewSourceDisplayRanges(for displayState: MarkdownDisplayState) -> [NSRange] {
        var seenSourceRanges: Set<String> = []
        var ranges: [NSRange] = []
        for request in displayState.sourcePreviewRequests where request.sourceRange.length > 0 {
            let key = "\(request.sourceRange.location):\(request.sourceRange.length)"
            guard seenSourceRanges.insert(key).inserted else { continue }
            ranges.append(contentsOf: displayState.displayRanges(intersectingStorageRange: request.sourceRange))
        }
        return ranges
    }

    private static func sourcePreviewPlans(for displayState: MarkdownDisplayState) -> [StyledRangePlan] {
        let nsDisplay = displayState.display as NSString
        return displayState.segments.flatMap { segment -> [StyledRangePlan] in
            guard case .sourcePreview(let request) = segment.kind,
                  segment.displayRange.length > 0 else {
                return []
            }

            let previewRanges = sourcePreviewSubranges(
                in: segment.displayRange,
                label: request.label,
                display: nsDisplay
            )
            var plans: [StyledRangePlan] = [
                StyledRangePlan(
                    range: segment.displayRange,
                    styles: [.sourcePreviewContainer, .spellingSuppressed]
                )
            ]
            if let labelRange = previewRanges.label {
                plans.append(StyledRangePlan(
                    range: labelRange,
                    styles: [.imageAttachment(.sourcePreviewLabel(request.label)), .spellingSuppressed]
                ))
            }

            let contentRange = previewRanges.content
            guard contentRange.length > 0 else { return plans }
            switch request.kind {
            case .markdownImage, .embeddedImage, .mermaidDiagram, .latexBlock, .latexInline, .htmlMedia:
                if let attachmentRange = firstObjectReplacementRange(in: contentRange, display: nsDisplay) {
                    plans.append(StyledRangePlan(
                        range: attachmentRange,
                        styles: [.imageAttachment(.sourcePreview(request)), .sourcePreviewContent, .spellingSuppressed]
                    ))
                }
            case .htmlBlock, .htmlInline:
                plans.append(StyledRangePlan(
                    range: contentRange,
                    styles: [.font(.code), .mutedText, .codeBlockBackground, .sourcePreviewContent, .spellingSuppressed]
                ))
            case .table(let columns):
                plans.append(StyledRangePlan(
                    range: contentRange,
                    styles: [.table(.table), .table(.columnLayout(columns: columns)), .sourcePreviewContent, .spellingSuppressed]
                ))
            }
            return plans
        }
    }

    private static func sourcePreviewSubranges(
        in range: NSRange,
        label: String,
        display: NSString
    ) -> (label: NSRange?, content: NSRange) {
        var contentLocation = range.location
        var contentLength = range.length
        let newline = unichar(10)
        while contentLength > 0,
              display.character(at: contentLocation) == newline {
            contentLocation += 1
            contentLength -= 1
        }

        var labelRange: NSRange?
        if !label.isEmpty {
            let labelLength = (label as NSString).length
            let labelWithNewlineLength = labelLength + 1
            if contentLength >= labelWithNewlineLength {
                labelRange = NSRange(location: contentLocation, length: labelLength)
                contentLocation += labelWithNewlineLength
                contentLength -= labelWithNewlineLength
            }
        }

        while contentLength > 0,
              display.character(at: contentLocation + contentLength - 1) == newline {
            contentLength -= 1
        }

        return (
            label: labelRange,
            content: NSRange(location: contentLocation, length: contentLength)
        )
    }

    private static func firstObjectReplacementRange(in range: NSRange, display: NSString) -> NSRange? {
        guard range.length > 0 else { return nil }
        let objectReplacementScalar = unichar(0xFFFC)
        for offset in 0..<range.length {
            let location = range.location + offset
            if display.character(at: location) == objectReplacementScalar {
                return NSRange(location: location, length: 1)
            }
        }
        return NSRange(location: range.location, length: 1)
    }

    private static func sourcePreviewSourceShouldUseBlockParagraph(
        _ request: MarkdownSourcePreviewRequest,
        storage: NSString
    ) -> Bool {
        switch request.kind {
        case .table, .mermaidDiagram, .latexBlock, .htmlBlock:
            return true
        case .markdownImage, .embeddedImage, .htmlMedia, .latexInline, .htmlInline:
            return sourceRangeIsStandaloneLine(request.sourceRange, storage: storage)
        }
    }

    private static func sourceRangeIsStandaloneLine(_ range: NSRange, storage: NSString) -> Bool {
        guard range.location != NSNotFound,
              range.length > 0,
              NSMaxRange(range) <= storage.length else {
            return false
        }
        let lineRange = storage.lineRange(for: range)
        let line = storage.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        let source = storage.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        return line == source
    }

}

private extension MarkdownMarkupKind {
    var suppressesInlineStyling: Bool {
        switch self {
        case .codeBlock, .mermaidBlock, .inlineCode, .thematicBreak,
             .yamlFrontMatter, .tocMarker, .pageBreak:
            return true
        default:
            return false
        }
    }
}
