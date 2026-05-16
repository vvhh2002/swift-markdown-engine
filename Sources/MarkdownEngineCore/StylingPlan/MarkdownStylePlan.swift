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

        appendHeadings(tokens: tokens, nsText: nsText, scope: scope, to: &plan)
        appendBlockQuotes(text: text, tokens: tokens, nsText: nsText, scope: scope, to: &plan)
        appendHorizontalRules(tokens: tokens, codeTokens: codeTokens, scope: scope, to: &plan)
        appendEmphasis(tokens: tokens, codeTokens: codeTokens, scope: scope, to: &plan)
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
        appendTables(text: text, tokens: tokens, codeTokens: codeTokens, scope: scope, to: &plan)
        appendListItems(text: text, tokens: tokens, codeTokens: codeTokens, configuration: configuration, scope: scope, to: &plan)
        appendImageEmbeds(tokens: tokens, nsText: nsText, codeTokens: codeTokens, activeTokenIndices: activeTokenIndices, scope: scope, to: &plan)
        appendLatex(tokens: tokens, codeTokens: codeTokens, activeTokenIndices: activeTokenIndices, scope: scope, to: &plan)
        appendTaskCheckboxes(text: text, tokens: tokens, codeTokens: codeTokens, configuration: configuration, scope: scope, to: &plan)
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

    private static func appendHeadings(
        tokens: [MarkdownToken],
        nsText: NSString,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for token in tokens where token.kind == .heading && scope.includes(token.range) {
            let level = token.markerRanges.first?.length ?? 1
            plan.append(StyledRangePlan(range: nsText.paragraphRange(for: token.range), styles: [.paragraph(.heading(level: level))]))
            plan.append(StyledRangePlan(range: token.contentRange, styles: [.font(.heading(level: level))]))
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.headingMarker, .font(.heading(level: level))]))
            }
        }
    }

    private static func appendBlockQuotes(
        text: String,
        tokens: [MarkdownToken],
        nsText: NSString,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for token in tokens where token.kind == .blockQuote && scope.includes(token.range) {
            let level = MarkdownTokenizer.blockQuoteLevel(from: token, in: text) ?? 1
            plan.append(StyledRangePlan(
                range: nsText.paragraphRange(for: token.range),
                styles: [.paragraph(.blockQuote(level: level))]
            ))
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText]))
            }
        }
    }

    private static func appendHorizontalRules(
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        let fencedCodeTokens = codeTokens.filter { $0.kind.isFencedCodeBlock }
        for token in tokens where token.kind == .horizontalRule && scope.includes(token.range) {
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: fencedCodeTokens) { continue }
            plan.append(StyledRangePlan(
                range: token.range,
                styles: [.horizontalRule, .font(.hiddenMarker), .spellingSuppressed]
            ))
        }
    }

    private static func appendEmphasis(
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for token in tokens {
            guard scope.includes(token.range) else { continue }
            guard !MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) else { continue }
            switch token.kind {
            case .bold:
                plan.append(StyledRangePlan(range: token.contentRange, styles: [.font(.bold)]))
            case .italic:
                plan.append(StyledRangePlan(range: token.contentRange, styles: [.font(.italic)]))
            case .boldItalic:
                plan.append(StyledRangePlan(range: token.contentRange, styles: [.font(.boldItalic)]))
            case .strikethrough:
                plan.append(StyledRangePlan(range: token.contentRange, styles: [.strikethrough]))
            default:
                continue
            }
            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .font(.hiddenMarker)]))
            }
        }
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

    private static func appendTaskCheckboxes(
        text: String,
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        configuration: MarkdownCoreConfiguration,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        guard configuration.lists.helpersEnabled else { return }
        for token in tokens where token.kind == .taskListItem {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            guard let item = MarkdownTokenizer.taskListItem(from: token, in: text) else { continue }
            plan.append(StyledRangePlan(
                range: token.range,
                styles: [.paragraph(.list(indentLevel: item.indentLevel, checked: item.checked))]
            ))
            plan.append(StyledRangePlan(
                range: item.checkboxRange,
                styles: [.imageAttachment(.taskCheckbox(checked: item.checked))]
            ))
        }
    }

    private static func appendListItems(
        text: String,
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        configuration: MarkdownCoreConfiguration,
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        guard configuration.lists.helpersEnabled else { return }
        for token in tokens where token.kind == .listItem {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            guard let item = MarkdownTokenizer.listItem(from: token, in: text) else { continue }
            plan.append(StyledRangePlan(
                range: token.range,
                styles: [.paragraph(.list(indentLevel: item.indentLevel, checked: nil))]
            ))
            plan.append(StyledRangePlan(range: item.markerRange, styles: [.mutedText]))
        }
    }

    private static func appendTables(
        text: String,
        tokens: [MarkdownToken],
        codeTokens: [MarkdownToken],
        scope: MarkdownStyleScope,
        to plan: inout [StyledRangePlan]
    ) {
        for token in tokens where token.kind == .table {
            if !scope.includes(token.range) { continue }
            if MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens) { continue }
            guard let structure = MarkdownTokenizer.tableStructure(from: token, in: text) else { continue }

            plan.append(StyledRangePlan(
                range: token.range,
                styles: [.table(.table), .spellingSuppressed]
            ))
            plan.append(StyledRangePlan(
                range: structure.headerRange,
                styles: [.table(.headerRow)]
            ))
            plan.append(StyledRangePlan(
                range: structure.delimiterRange,
                styles: [.table(.delimiterRow), .mutedText, .font(.code)]
            ))

            for row in structure.rows {
                if row.index > 0 {
                    plan.append(StyledRangePlan(
                        range: row.range,
                        styles: [.table(.bodyRow(row: row.index))]
                    ))
                }

                for cell in row.cells {
                    let alignment = structure.columns.first { $0.index == cell.columnIndex }?.alignment ?? .none
                    let role: MarkdownTableRole = row.index == 0
                        ? .headerCell(column: cell.columnIndex, alignment: alignment)
                        : .bodyCell(row: row.index, column: cell.columnIndex, alignment: alignment)
                    plan.append(StyledRangePlan(range: cell.contentRange, styles: [.table(role)]))
                }
            }

            for markerRange in token.markerRanges {
                plan.append(StyledRangePlan(range: markerRange, styles: [.mutedText, .font(.code)]))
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
