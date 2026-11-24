//
//  MarkdownElementOverlayCoordinator.swift
//  MarkdownEngineCore
//
//  Platform-neutral rendered-element geometry descriptors.
//

import CoreGraphics
import Foundation

public struct MarkdownRenderedElementBox: Sendable, Equatable {
    public var kind: String
    public var tokenIndex: Int?
    public var isActive: Bool
    public var displayRange: NSRange
    public var storageRange: NSRange
    public var boxRect: CGRect
    public var textRect: CGRect?
    public var displaySnippet: String
    public var sourceSnippet: String

    public init(
        kind: String,
        tokenIndex: Int?,
        isActive: Bool,
        displayRange: NSRange,
        storageRange: NSRange,
        boxRect: CGRect,
        textRect: CGRect? = nil,
        displaySnippet: String,
        sourceSnippet: String
    ) {
        self.kind = kind
        self.tokenIndex = tokenIndex
        self.isActive = isActive
        self.displayRange = displayRange
        self.storageRange = storageRange
        self.boxRect = boxRect
        self.textRect = textRect
        self.displaySnippet = displaySnippet
        self.sourceSnippet = sourceSnippet
    }
}

public struct MarkdownElementOverlayOptions: Sendable, Equatable {
    public var contentToViewOffset: CGPoint
    public var blockOriginX: CGFloat
    public var blockWidth: CGFloat
    public var lineHeight: CGFloat
    public var expandsBlockHitArea: Bool
    public var includeTextRect: Bool
    public var clampOriginToZero: Bool
    public var visibleDisplayRange: NSRange?

    public init(
        contentToViewOffset: CGPoint,
        blockOriginX: CGFloat,
        blockWidth: CGFloat,
        lineHeight: CGFloat,
        expandsBlockHitArea: Bool = true,
        includeTextRect: Bool = false,
        clampOriginToZero: Bool = false,
        visibleDisplayRange: NSRange? = nil
    ) {
        self.contentToViewOffset = contentToViewOffset
        self.blockOriginX = blockOriginX
        self.blockWidth = max(1, blockWidth)
        self.lineHeight = max(1, lineHeight)
        self.expandsBlockHitArea = expandsBlockHitArea
        self.includeTextRect = includeTextRect
        self.clampOriginToZero = clampOriginToZero
        self.visibleDisplayRange = visibleDisplayRange
    }
}

public enum MarkdownElementOverlayCoordinator {
    public static func renderedElementBoxes(
        displayState: MarkdownDisplayState,
        document: MarkdownParsedDocument,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions
    ) -> [MarkdownRenderedElementBox] {
        guard displayState.mode == .wysiwyg else { return [] }

        let nsDisplay = displayState.display as NSString
        let nsStorage = displayState.storage as NSString
        let validDisplayRange = NSRange(location: 0, length: nsDisplay.length)
        let validStorageRange = NSRange(location: 0, length: nsStorage.length)
        let visibleDisplayRange = options.visibleDisplayRange.map {
            NSIntersectionRange($0, validDisplayRange)
        }
        let visibleStorageRange = visibleDisplayRange
            .flatMap { $0.length > 0 ? displayState.storageRange(forDisplayRange: $0) : nil }
            .map { NSIntersectionRange($0, validStorageRange) }

        var candidateNodes: [MarkdownMarkupNode] = []
        collectRenderedElementOverlayCandidates(
            from: document.markup,
            visibleStorageRange: visibleStorageRange,
            into: &candidateNodes
        )

        return candidateNodes.compactMap { node in
            guard isRenderedElementOverlayCandidate(node),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                return nil
            }
            let safeDisplayRange = NSIntersectionRange(displayRange, validDisplayRange)
            guard safeDisplayRange.length > 0 else { return nil }
            if let visibleDisplayRange,
               NSIntersectionRange(safeDisplayRange, visibleDisplayRange).length == 0 {
                return nil
            }

            let prefersPreciseRangeRect = node.isSourceRevealInlineWhenActive
            let textRect = viewRect(
                for: safeDisplayRange,
                node: node,
                displayText: nsDisplay,
                layoutBridge: layoutBridge,
                options: options,
                expandsBlockHitArea: false,
                prefersPreciseRangeRect: prefersPreciseRangeRect
            )
            guard var boxRect = viewRect(
                for: safeDisplayRange,
                node: node,
                displayText: nsDisplay,
                layoutBridge: layoutBridge,
                options: options,
                expandsBlockHitArea: options.expandsBlockHitArea,
                prefersPreciseRangeRect: prefersPreciseRangeRect
            ) else {
                return nil
            }
            boxRect = normalized(boxRect, clampOriginToZero: options.clampOriginToZero)
            guard boxRect.width > 0, boxRect.height > 0 else { return nil }

            let storageRange = NSIntersectionRange(node.range, validStorageRange)
            let source = storageRange.length > 0 ? nsStorage.substring(with: storageRange) : ""
            let display = nsDisplay.substring(with: safeDisplayRange)
            let active = node.tokenIndex.map { displayState.activeTokenIndices.contains($0) } ?? false

            return MarkdownRenderedElementBox(
                kind: renderedDebugName(for: node.kind),
                tokenIndex: node.tokenIndex,
                isActive: active,
                displayRange: safeDisplayRange,
                storageRange: storageRange,
                boxRect: boxRect,
                textRect: options.includeTextRect ? textRect.map { normalized($0, clampOriginToZero: options.clampOriginToZero) } : nil,
                displaySnippet: debugSnippet(display),
                sourceSnippet: debugSnippet(source)
            )
        }
    }

    private static func collectRenderedElementOverlayCandidates(
        from node: MarkdownMarkupNode,
        visibleStorageRange: NSRange?,
        into result: inout [MarkdownMarkupNode]
    ) {
        if let visibleStorageRange,
           node.kind != .document,
           NSIntersectionRange(node.range, visibleStorageRange).length == 0 {
            return
        }

        if isRenderedElementOverlayCandidate(node) {
            result.append(node)
        }

        for child in node.children {
            collectRenderedElementOverlayCandidates(
                from: child,
                visibleStorageRange: visibleStorageRange,
                into: &result
            )
        }
    }

    private static func isRenderedElementOverlayCandidate(_ node: MarkdownMarkupNode) -> Bool {
        if node.isSourceRevealWhenActive {
            return true
        }
        if case .table = node.kind {
            return true
        }
        return false
    }

    public static func debugString(for boxes: [MarkdownRenderedElementBox]) -> String {
        boxes.map { box in
            var fields = [
                "kind=\(box.kind)",
                "token=\(box.tokenIndex.map(String.init) ?? "-")",
                "active=\(box.isActive ? "1" : "0")",
                "displayRange=\(box.displayRange.location),\(box.displayRange.length)",
                "storageRange=\(box.storageRange.location),\(box.storageRange.length)",
                "box=\(format(box.boxRect.origin.x)),\(format(box.boxRect.origin.y)),\(format(box.boxRect.width)),\(format(box.boxRect.height))"
            ]
            if let textRect = box.textRect {
                fields.append("textBox=\(format(textRect.origin.x)),\(format(textRect.origin.y)),\(format(textRect.width)),\(format(textRect.height))")
            }
            fields.append("display=\(box.displaySnippet)")
            fields.append("source=\(box.sourceSnippet)")
            return fields.joined(separator: ";")
        }.joined(separator: "\n")
    }

    private static func viewRect(
        for displayRange: NSRange,
        node: MarkdownMarkupNode,
        displayText: NSString,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions,
        expandsBlockHitArea: Bool,
        prefersPreciseRangeRect: Bool
    ) -> CGRect? {
        let queryRange = displayRange.length > 0
            ? displayRange
            : NSRange(location: displayRange.location, length: 0)
        var rect = contentRect(
            for: queryRange,
            layoutBridge: layoutBridge,
            options: options,
            prefersPreciseRangeRect: prefersPreciseRangeRect
        ) ?? .zero
        if !isUsable(rect), displayRange.length > 0 {
            let paragraphRange = displayText.paragraphRange(for: displayRange)
            rect = contentRect(
                for: paragraphRange,
                layoutBridge: layoutBridge,
                options: options,
                prefersPreciseRangeRect: false
            ) ?? .zero
        }
        if !isUsable(rect), node.kind == .thematicBreak {
            rect = estimatedSourceBlockLineRect(
                for: displayRange,
                displayText: displayText,
                layoutBridge: layoutBridge,
                options: options
            ) ?? .zero
        }
        guard isUsable(rect) else { return nil }

        guard expandsBlockHitArea else { return rect }
        if node.isSourceRevealBlockWhenActive {
            rect.origin.x = options.blockOriginX
            rect.size.width = max(rect.width, options.blockWidth)
            rect = rect.insetBy(dx: -2, dy: -6)
        } else {
            rect = rect.insetBy(dx: -3, dy: -4)
        }
        return rect
    }

    private static func contentRect(
        for range: NSRange,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions,
        prefersPreciseRangeRect: Bool
    ) -> CGRect? {
        let preciseRect = layoutBridge.contentRect(for: range)
        let lineRect = lineFragmentUnionRect(for: range, layoutBridge: layoutBridge)
        guard var rect = (prefersPreciseRangeRect ? (preciseRect ?? lineRect) : (lineRect ?? preciseRect)),
              isUsable(rect) else {
            return nil
        }
        rect = MarkdownViewportLayoutCoordinator.viewRect(
            forContentRect: rect,
            contentToViewOffset: options.contentToViewOffset
        )
        return rect
    }

    private static func lineFragmentUnionRect(
        for range: NSRange,
        layoutBridge: MarkdownTextLayoutBridge
    ) -> CGRect? {
        let rects = layoutBridge.lineFragments(for: range)
            .map(\.usedRect)
            .filter(isUsable)
        guard var union = rects.first else {
            return nil
        }
        for rect in rects.dropFirst() {
            union = union.union(rect)
        }
        return union
    }

    private static func estimatedSourceBlockLineRect(
        for displayRange: NSRange,
        displayText: NSString,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions
    ) -> CGRect? {
        let fullRange = NSRange(location: 0, length: displayText.length)
        guard let paragraphRange = clampedParagraphRange(containing: displayRange, in: displayText) else {
            return nil
        }
        if let paragraphRect = contentRect(
            for: paragraphRange,
            layoutBridge: layoutBridge,
            options: options,
            prefersPreciseRangeRect: false
        ),
           isUsable(paragraphRect) {
            return paragraphRect
        }

        let previousRect = nearestUsableParagraphRect(
            before: paragraphRange.location,
            displayText: displayText,
            fullRange: fullRange,
            layoutBridge: layoutBridge,
            options: options
        )
        let nextRect = nearestUsableParagraphRect(
            after: NSMaxRange(paragraphRange),
            displayText: displayText,
            fullRange: fullRange,
            layoutBridge: layoutBridge,
            options: options
        )

        let y: CGFloat
        switch (previousRect, nextRect) {
        case let (previous?, next?) where next.minY > previous.maxY:
            y = previous.maxY + ((next.minY - previous.maxY - options.lineHeight) / 2)
        case let (previous?, _):
            y = previous.maxY + options.lineHeight * 0.6
        case let (_, next?):
            y = max(0, next.minY - options.lineHeight * 1.6)
        default:
            let lineIndex = displayText.substring(with: NSRange(location: 0, length: paragraphRange.location))
                .filter { $0 == "\n" }
                .count
            y = options.contentToViewOffset.y + CGFloat(lineIndex) * options.lineHeight
        }

        let originY = options.clampOriginToZero ? max(0, y) : y
        return CGRect(
            x: options.blockOriginX,
            y: originY,
            width: options.blockWidth,
            height: options.lineHeight
        )
    }

    private static func nearestUsableParagraphRect(
        before location: Int,
        displayText: NSString,
        fullRange: NSRange,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor > fullRange.location {
            let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor - 1, length: 0))
            cursor = paragraphRange.location
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                continue
            }
            if let rect = contentRect(
                for: paragraphRange,
                layoutBridge: layoutBridge,
                options: options,
                prefersPreciseRangeRect: false
            ),
               isUsable(rect) {
                return rect
            }
        }
        return nil
    }

    private static func nearestUsableParagraphRect(
        after location: Int,
        displayText: NSString,
        fullRange: NSRange,
        layoutBridge: MarkdownTextLayoutBridge,
        options: MarkdownElementOverlayOptions
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor < NSMaxRange(fullRange) {
            let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor, length: 0))
            cursor = max(NSMaxRange(paragraphRange), cursor + 1)
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                continue
            }
            if let rect = contentRect(
                for: paragraphRange,
                layoutBridge: layoutBridge,
                options: options,
                prefersPreciseRangeRect: false
            ),
               isUsable(rect) {
                return rect
            }
        }
        return nil
    }

    private static func clampedParagraphRange(containing range: NSRange, in text: NSString) -> NSRange? {
        guard text.length > 0 else { return nil }
        let location = min(max(0, range.location), text.length - 1)
        let length = min(max(0, range.length), max(0, text.length - location))
        return text.paragraphRange(for: NSRange(location: location, length: length))
    }

    private static func paragraphHasVisibleContent(_ range: NSRange, in text: NSString) -> Bool {
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard safeRange.length > 0 else { return false }
        return !text.substring(with: safeRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func normalized(_ rect: CGRect, clampOriginToZero: Bool) -> CGRect {
        CGRect(
            x: clampOriginToZero ? max(0, rect.origin.x) : rect.origin.x,
            y: clampOriginToZero ? max(0, rect.origin.y) : rect.origin.y,
            width: max(1, rect.width),
            height: max(1, rect.height)
        )
    }

    private static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
            && rect.width > 0
            && rect.height > 0
    }

    private static func renderedDebugName(for kind: MarkdownMarkupKind) -> String {
        switch kind {
        case .heading(let level):
            return "heading\(level)"
        case .yamlFrontMatter:
            return "yamlFrontMatter"
        case .tocMarker:
            return "tocMarker"
        case .pageBreak:
            return "pageBreak"
        case .blockQuote:
            return "blockQuote"
        case .callout(let kind, _):
            return "callout.\(kind.rawValue)"
        case .thematicBreak:
            return "horizontalRule"
        case .htmlBlock:
            return "htmlBlock"
        case .codeBlock:
            return "codeBlock"
        case .mermaidBlock:
            return "mermaid"
        case .listItem(_, let orderedNumber, _, let checked):
            if checked != nil { return "taskListItem" }
            return orderedNumber == nil ? "unorderedListItem" : "orderedListItem"
        case .table:
            return "table"
        case .link:
            return "link"
        case .wikiLink:
            return "wikiLink"
        case .image:
            return "image"
        case .htmlImage:
            return "htmlImage"
        case .imageEmbed:
            return "imageEmbed"
        case .inlineCode:
            return "inlineCode"
        case .emphasis:
            return "italic"
        case .strong:
            return "bold"
        case .strongEmphasis:
            return "boldItalic"
        case .strikethrough:
            return "strikethrough"
        case .underline:
            return "underline"
        case .highlight:
            return "highlight"
        case .subscriptText:
            return "subscript"
        case .superscriptText:
            return "superscript"
        case .htmlInline(let tagName):
            return "htmlInline.\(tagName)"
        case .htmlEntity:
            return "htmlEntity"
        case .escapedCharacter:
            return "escapedCharacter"
        case .htmlMedia(let kind):
            return "htmlMedia.\(kind.rawValue)"
        case .emojiShortcode:
            return "emojiShortcode"
        case .latexBlock:
            return "latexBlock"
        case .latexInline:
            return "latexInline"
        case .document:
            return "document"
        case .paragraph:
            return "paragraph"
        case .orderedList:
            return "orderedList"
        case .unorderedList:
            return "unorderedList"
        case .tableHead:
            return "tableHead"
        case .tableBody:
            return "tableBody"
        case .tableRow:
            return "tableRow"
        case .tableCell:
            return "tableCell"
        case .footnoteDefinition:
            return "footnoteDefinition"
        case .footnoteReference:
            return "footnoteReference"
        case .linkReferenceDefinition:
            return "linkReferenceDefinition"
        }
    }

    private static func format(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private static func debugSnippet(_ value: String) -> String {
        let flattened = value
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: ";", with: ",")
        return String(flattened.prefix(120))
    }
}
