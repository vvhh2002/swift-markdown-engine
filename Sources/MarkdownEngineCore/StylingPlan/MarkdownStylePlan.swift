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
    case list(indentLevel: Int, checked: Bool?)
}

public enum ImageRole: Sendable, Equatable {
    case taskCheckbox(checked: Bool)
    case embeddedImage(reference: EmbeddedImageRequest)
    case markdownImage(MarkdownImageRequest)
    case mermaidDiagram(MermaidDiagramRequest)
    case latexBlock
    case latexInline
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
    case font(FontRole)
    case paragraph(ParagraphRole)
    case imageAttachment(ImageRole)
    case table(MarkdownTableRole)
    case horizontalRule
    case strikethrough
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

        for node in markup.descendants(includingSelf: true) where activeNodeIDs.contains(node.markupID) {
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
    let scope: MarkdownStyleScope
    let configuration: MarkdownCoreConfiguration
    let performanceDecision: MarkdownStylingPerformanceDecision
    let syntaxHighlighter: (any SyntaxHighlightingService)?
    let suppressedInlineRanges: [NSRange]
    let activeNodeIDs: Set<MarkdownMarkupNodeID>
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

    mutating func visitBlockQuote(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .blockQuote(let level) = node.kind else {
            defaultVisit(node)
            return
        }
        if isActiveSourceRevealBlock(node) {
            appendActiveSourceRevealBlock(for: node)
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

    mutating func visitCodeBlock(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        appendCodeBlock(for: node)
    }

    mutating func visitMermaidBlock(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range) else { return }
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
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
            appendActiveSourceRevealBlock(for: node)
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
            appendActiveSourceRevealBlock(for: node)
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
        case .image:
            appendMarkdownImage(for: node)
        case .imageEmbed:
            appendImageEmbed(for: node)
        case .latexBlock:
            appendLatex(for: node, role: .latexBlock)
        case .latexInline:
            appendLatex(for: node, role: .latexInline)
        default:
            break
        }
    }

    private func isSuppressedInline(_ node: MarkdownMarkupNode) -> Bool {
        if case .inlineCode = node.kind {
            return false
        }
        return suppressedInlineRanges.contains { NSIntersectionRange($0, node.range).length > 0 }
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
        let nodeName = nsText.substring(with: contentRange)
        let resolution = wikiLinkResolver?.resolve(displayName: nodeName, range: contentRange)
        let linkID = wikiLinkIDProvider(node.range) ?? resolution?.id
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        plan.append(StyledRangePlan(
            range: contentRange,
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

        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if isActive(node) {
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
        if isActive(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            plan.append(StyledRangePlan(
                range: node.range,
                styles: [.imageAttachment(.embeddedImage(reference: reference))]
            ))
        }
    }

    private mutating func appendLatex(for node: MarkdownMarkupNode, role: ImageRole) {
        plan.append(StyledRangePlan(range: node.range, styles: [.spellingSuppressed]))
        if isActive(node) {
            appendMutedMarkersWithoutHiddenFont(for: node)
        } else {
            plan.append(StyledRangePlan(range: node.range, styles: [.imageAttachment(role)]))
        }
    }

    private func isActive(_ node: MarkdownMarkupNode) -> Bool {
        activeNodeIDs.contains(node.markupID)
    }

    private func isActiveSourceRevealBlock(_ node: MarkdownMarkupNode) -> Bool {
        isActive(node) && node.isSourceRevealBlockWhenActive
    }

    private func isActiveSourceRevealInline(_ node: MarkdownMarkupNode) -> Bool {
        isActive(node) && node.isSourceRevealInlineWhenActive
    }

    private mutating func appendMutedMarkersWithoutHiddenFont(for node: MarkdownMarkupNode) {
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
        }
    }

    private func markdownLinkURL(for node: MarkdownMarkupNode) -> URL? {
        node.markdownLinkURL(in: sourceText)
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
        let document = precomputedTokens.map { MarkdownParsedDocument.parse(text, tokens: $0) }
            ?? MarkdownParsedDocument.parse(text)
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
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let text = document.text
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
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
            markup: document.markup
        )
        var plan: [StyledRangePlan] = []

        appendMarkupStyles(
            markup: document.markup,
            sourceText: text,
            nsText: nsText,
            codeNodes: codeNodes,
            activeNodeIDs: activeNodeIDs,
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
        let document = precomputedTokens.map { MarkdownParsedDocument.parse(displayState.storage, tokens: $0) }
            ?? MarkdownParsedDocument.parse(displayState.storage)
        return makePlan(
            displayState: displayState,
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
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        activeNodeIDs: Set<MarkdownMarkupNodeID> = [],
        scopedRanges: [NSRange]? = nil,
        configuration: MarkdownCoreConfiguration = .default,
        wikiLinkResolver: (any WikiLinkResolver)? = nil,
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let sourcePlan = makePlan(
            document: document,
            activeNodeIDs: activeNodeIDs,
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

        return sourcePlan.flatMap { plan in
            displayState.displayRanges(intersectingStorageRange: plan.range).map { displayRange in
                StyledRangePlan(range: displayRange, styles: plan.styles)
            }
        }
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
            scopedRanges: scopedRanges,
            configuration: configuration,
            wikiLinkResolver: wikiLinkResolver,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: syntaxHighlighter
        )
    }

    private static func appendMarkupStyles(
        markup: MarkdownMarkupNode,
        sourceText: String,
        nsText: NSString,
        codeNodes: [MarkdownMarkupNode],
        activeNodeIDs: Set<MarkdownMarkupNodeID>,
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
            scope: scope,
            configuration: configuration,
            performanceDecision: performanceDecision,
            syntaxHighlighter: syntaxHighlighter,
            suppressedInlineRanges: codeNodes.map(\.range),
            activeNodeIDs: activeNodeIDs,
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

}

private extension MarkdownMarkupKind {
    var suppressesInlineStyling: Bool {
        switch self {
        case .codeBlock, .mermaidBlock, .inlineCode, .thematicBreak:
            return true
        default:
            return false
        }
    }
}
