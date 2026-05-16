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
        activeTokenIndices: Set<Int>,
        tokens: [MarkdownToken]
    ) {
        guard let scopedRanges, !scopedRanges.isEmpty else {
            self.ranges = nil
            return
        }

        var clippedRanges = scopedRanges.compactMap { range -> NSRange? in
            let clipped = NSIntersectionRange(range, fullRange)
            return clipped.length > 0 ? clipped : nil
        }

        for index in activeTokenIndices where index >= 0 && index < tokens.count {
            clippedRanges.append(tokens[index].range)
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
    let nsText: NSString
    let scope: MarkdownStyleScope
    let configuration: MarkdownCoreConfiguration
    let suppressedInlineRanges: [NSRange]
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
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.horizontalRule, .font(.hiddenMarker), .spellingSuppressed]
        ))
    }

    mutating func visitListItem(_ node: MarkdownMarkupNode) {
        guard scope.includes(node.range),
              case .listItem(_, _, let indentLevel, let checked) = node.kind else {
            defaultVisit(node)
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
        plan.append(StyledRangePlan(
            range: node.range,
            styles: [.table(.table), .spellingSuppressed]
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
        guard scope.includes(node.range),
              !isSuppressedInline(node.range) else { return }

        switch node.kind {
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
        default:
            break
        }
    }

    private func isSuppressedInline(_ range: NSRange) -> Bool {
        suppressedInlineRanges.contains { NSIntersectionRange($0, range).length > 0 }
    }

    private mutating func appendInlineFont(_ font: FontRole, for node: MarkdownMarkupNode) {
        if let contentRange = node.contentRange {
            plan.append(StyledRangePlan(range: contentRange, styles: [.font(font)]))
        }
        appendMutedMarkers(for: node)
    }

    private mutating func appendMutedMarkers(for node: MarkdownMarkupNode) {
        for markerRange in node.markerRanges {
            plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .font(.hiddenMarker)]))
        }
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
        wikiLinkIDProvider: (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let tokens = precomputedTokens ?? MarkdownTokenizer.parseTokens(in: text)
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let codeTokens = tokens.filter { $0.kind.suppressesInlineParsing }
        let performanceDecision = MarkdownStylingPerformanceRules.decision(
            for: text,
            tokens: tokens,
            policy: configuration.performance
        )
        let scope = MarkdownStyleScope(
            fullRange: fullRange,
            scopedRanges: scopedRanges,
            activeTokenIndices: activeTokenIndices,
            tokens: tokens
        )
        var plan: [StyledRangePlan] = []

        appendMarkupStyles(
            markup: MarkdownMarkupParser.parse(text, tokens: tokens),
            nsText: nsText,
            codeTokens: codeTokens,
            configuration: configuration,
            scope: scope,
            to: &plan
        )
        appendAutoLinks(text: text, fullRange: fullRange, scopedRanges: scope.ranges, codeTokens: codeTokens, to: &plan)
        appendWikiLinks(
            tokens: tokens,
            nsText: nsText,
            codeTokens: codeTokens,
            activeTokenIndices: activeTokenIndices,
            scope: scope,
            resolver: wikiLinkResolver,
            idProvider: wikiLinkIDProvider,
            to: &plan
        )
        appendMarkdownImages(
            text: text,
            tokens: tokens,
            codeTokens: codeTokens,
            activeTokenIndices: activeTokenIndices,
            scope: scope,
            to: &plan
        )
        appendMarkdownLinks(
            tokens: tokens,
            nsText: nsText,
            codeTokens: codeTokens,
            activeTokenIndices: activeTokenIndices,
            scope: scope,
            to: &plan
        )
        appendFootnotes(text: text, tokens: tokens, codeTokens: codeTokens, activeTokenIndices: activeTokenIndices, scope: scope, to: &plan)
        appendCode(
            text: text,
            nsText: nsText,
            tokens: tokens,
            activeTokenIndices: activeTokenIndices,
            configuration: configuration,
            performanceDecision: performanceDecision,
            highlighter: syntaxHighlighter,
            scope: scope,
            to: &plan
        )
        appendImageEmbeds(tokens: tokens, nsText: nsText, codeTokens: codeTokens, activeTokenIndices: activeTokenIndices, scope: scope, to: &plan)
        appendLatex(tokens: tokens, codeTokens: codeTokens, activeTokenIndices: activeTokenIndices, scope: scope, to: &plan)
        return plan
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
        wikiLinkIDProvider: (NSRange) -> String? = { _ in nil },
        syntaxHighlighter: (any SyntaxHighlightingService)? = nil
    ) -> [StyledRangePlan] {
        let sourcePlan = makePlan(
            text: displayState.storage,
            activeTokenIndices: activeTokenIndices,
            tokens: precomputedTokens,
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

    private static func appendMarkupStyles(
        markup: MarkdownMarkupNode,
        nsText: NSString,
        codeTokens: [MarkdownToken],
        configuration: MarkdownCoreConfiguration,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        var collector = MarkdownMarkupStyleCollector(
            nsText: nsText,
            scope: scope,
            configuration: configuration,
            suppressedInlineRanges: codeTokens.map(\.range)
        )
        collector.visit(markup)
        plan.append(contentsOf: collector.plan)
    }

    private static func appendAutoLinks(
        text: String,
        fullRange: NSRange,
        scopedRanges: [NSRange]?,
        codeTokens: [MarkdownToken],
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
                if MarkdownDetection.isInsideCodeBlock(range: match.range, codeTokens: codeTokens) { return }
                plan.append(StyledRangePlan(range: match.range, styles: [.link(url)]))
            }
        }
    }

    private static func appendWikiLinks(
        tokens: [MarkdownToken],
        nsText: NSString,
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        resolver: (any WikiLinkResolver)?,
        idProvider: (NSRange) -> String?,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() where token.kind == .wikiLink {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            let nodeName = nsText.substring(with: token.contentRange)
            let resolution = resolver?.resolve(displayName: nodeName, range: token.contentRange)
            let linkID = idProvider(token.range) ?? resolution?.id
            let isActive = activeTokenIndices.contains(index)
            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
            plan.append(StyledRangePlan(
                range: token.contentRange,
                styles: [.wikiLink(id: linkID, exists: resolution?.exists ?? false, active: isActive)]
            ))
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
            }
        }
    }

    private static func appendMarkdownLinks(
        tokens: [MarkdownToken],
        nsText: NSString,
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() where token.kind == .link {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            let fullMatch = nsText.substring(with: token.range)
            guard let urlStart = fullMatch.firstIndex(of: "("),
                  let urlEnd = fullMatch.lastIndex(of: ")") else { continue }
            let rawUrl = String(fullMatch[fullMatch.index(after: urlStart)..<urlEnd])
            let urlCandidate = rawUrl.contains("://") ? rawUrl : "https://\(rawUrl)"
            let url = URL(string: urlCandidate)
            let isActive = activeTokenIndices.contains(index)
            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
            plan.append(StyledRangePlan(range: token.contentRange, styles: isActive ? [.mutedText] : [.link(url)]))
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
            }
        }
    }

    private static func appendCode(
        text: String,
        nsText: NSString,
        tokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        configuration: MarkdownCoreConfiguration,
        performanceDecision: MarkdownStylingPerformanceDecision,
        highlighter: (any SyntaxHighlightingService)?,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() {
            guard scope.includes(token.range) else { continue }
            switch token.kind {
            case .codeBlock, .mermaidBlock:
                let isActive = activeTokenIndices.contains(index)
                if token.kind == .mermaidBlock {
                    plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
                    if !isActive,
                       let request = MarkdownTokenizer.mermaidDiagramRequest(from: token, in: text) {
                        plan.append(StyledRangePlan(range: token.range, styles: [.imageAttachment(.mermaidDiagram(request))]))
                        continue
                    }
                }

                plan.append(StyledRangePlan(range: token.range, styles: [.font(.code), .codeBlockBackground, .paragraph(.codeBlock)]))
                let language = MarkdownTokenizer.extractLanguage(from: token, in: text)
                let code = nsText.substring(with: token.contentRange)
                let shouldHighlightCode =
                    !performanceDecision.skipsSyntaxHighlighting
                    && (!configuration.performance.isEnabled
                        || token.contentRange.length <= configuration.performance.maxHighlightedCodeBlockLength)
                let spans = shouldHighlightCode ? highlighter?.highlight(code: code, language: language) ?? [] : []
                for span in spans {
                    let absoluteRange = NSRange(location: token.contentRange.location + span.range.location, length: span.range.length)
                    plan.append(StyledRangePlan(range: absoluteRange, styles: [.syntaxToken(kind: span.tokenKind)]))
                }
                let markerStyles: [MarkdownStyleValue] = isActive
                    ? [.mutedText, .font(.code)]
                    : [.font(.hiddenMarker)]
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: markerStyles))
                }
            case .inlineCode:
                plan.append(StyledRangePlan(range: token.contentRange, styles: [.font(.code), .codeBlockBackground]))
                let markerStyles: [MarkdownStyleValue] = activeTokenIndices.contains(index)
                    ? [.mutedText, .font(.code)]
                    : [.mutedText, .font(.hiddenMarker)]
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: markerStyles))
                }
            default:
                continue
            }
        }
    }

    private static func appendFootnotes(
        text: String,
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated()
        where token.kind == .footnoteDefinition || token.kind == .footnoteReference {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            guard let footnote = MarkdownTokenizer.footnote(from: token, in: text) else { continue }
            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
            switch token.kind {
            case .footnoteReference:
                let isActive = activeTokenIndices.contains(index)
                if !isActive {
                    plan.append(StyledRangePlan(range: token.range, styles: [.link(footnoteURL(for: footnote.id))]))
                }
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            case .footnoteDefinition:
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            default:
                break
            }
        }
    }

    private static func footnoteURL(for id: String) -> URL? {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? id
        return URL(string: "markdownengine-footnote://\(encoded)")
    }

    private static func appendImageEmbeds(
        tokens: [MarkdownToken],
        nsText: NSString,
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() where token.kind == .imageEmbed {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            let rawContent = nsText.substring(with: token.contentRange)
            guard let reference = EmbeddedImageRequest(content: rawContent) else {
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
                continue
            }

            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
            if activeTokenIndices.contains(index) {
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            } else {
                plan.append(StyledRangePlan(
                    range: token.range,
                    styles: [.imageAttachment(.embeddedImage(reference: reference))]
                ))
            }
        }
    }

    private static func appendMarkdownImages(
        text: String,
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() where token.kind == .image {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            guard let request = MarkdownTokenizer.markdownImageRequest(from: token, in: text, tokens: tokens) else {
                continue
            }

            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))
            if activeTokenIndices.contains(index) {
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            } else {
                plan.append(StyledRangePlan(
                    range: token.range,
                    styles: [.imageAttachment(.markdownImage(request))]
                ))
            }
        }

        for token in tokens where token.kind == .linkReferenceDefinition {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
            }
        }
    }

    private static func appendLatex(
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        activeTokenIndices: Set<Int>,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for (index, token) in tokens.enumerated() where token.kind == .blockLatex || token.kind == .inlineLatex {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            plan.append(StyledRangePlan(range: token.range, styles: [.spellingSuppressed]))

            if activeTokenIndices.contains(index) {
                for markerRange in token.markerRanges {
                    plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
                }
            } else {
                let role: ImageRole = token.kind == .blockLatex ? .latexBlock : .latexInline
                plan.append(StyledRangePlan(range: token.range, styles: [.imageAttachment(role)]))
            }
        }
    }
}
