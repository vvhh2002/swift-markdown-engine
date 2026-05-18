//
//  NativeTextViewCoordinator+RenderedElementDebug.swift
//  MarkdownEngineAppKit
//
//  Test/debug bridge for exposing rendered Markdown element geometry.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    func publishRenderedElementBoxesDebug(from textView: NSTextView, reason: String) {
        guard let notificationName = configuration.services.bus.renderedElementBoxesDidChange,
              configuration.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer = textView.textContainer else {
            return
        }

        if let textLayoutManager = textView.textLayoutManager {
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
        }

        let parsed = parsedDocument(for: displayState.storage)
        let nsDisplay = displayState.display as NSString
        let nsStorage = displayState.storage as NSString
        let validDisplayRange = NSRange(location: 0, length: nsDisplay.length)

        let entries: [String] = parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealWhenActive,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                return nil
            }
            let safeDisplayRange = NSIntersectionRange(displayRange, validDisplayRange)
            guard safeDisplayRange.length > 0 else { return nil }

            guard var rect = renderedElementRect(
                for: safeDisplayRange,
                node: node,
                textView: textView,
                textContainer: textContainer,
                bridge: bridge,
                nsDisplay: nsDisplay
            ) else {
                return nil
            }
            rect = normalizedDebugRect(rect)
            guard rect.width > 0, rect.height > 0 else { return nil }

            let storageRange = NSIntersectionRange(node.range, NSRange(location: 0, length: nsStorage.length))
            let source = storageRange.length > 0 ? nsStorage.substring(with: storageRange) : ""
            let display = nsDisplay.substring(with: safeDisplayRange)
            let active = node.tokenIndex.map { displayState.activeTokenIndices.contains($0) } ?? false

            return [
                "kind=\(node.kind.renderedDebugName)",
                "token=\(node.tokenIndex.map(String.init) ?? "-")",
                "active=\(active ? "1" : "0")",
                "displayRange=\(safeDisplayRange.location),\(safeDisplayRange.length)",
                "storageRange=\(storageRange.location),\(storageRange.length)",
                "box=\(format(rect.origin.x)),\(format(rect.origin.y)),\(format(rect.width)),\(format(rect.height))",
                "display=\(debugSnippet(display))",
                "source=\(debugSnippet(source))"
            ].joined(separator: ";")
        }

        NotificationCenter.default.post(
            name: notificationName,
            object: textView,
            userInfo: [
                "reason": reason,
                "count": entries.count,
                "boxes": entries.joined(separator: "\n")
            ]
        )
    }

    private func renderedElementRect(
        for displayRange: NSRange,
        node: MarkdownMarkupNode,
        textView: NSTextView,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        nsDisplay: NSString
    ) -> CGRect? {
        let queryRange = displayRange.length > 0
            ? displayRange
            : NSRange(location: displayRange.location, length: 0)
        var rect = textView.viewRect(forCharacterRange: queryRange, using: bridge) ?? .zero
        if !isUsable(rect), displayRange.length > 0 {
            let paragraphRange = nsDisplay.paragraphRange(for: displayRange)
            rect = textView.viewRect(forCharacterRange: paragraphRange, using: bridge) ?? .zero
        }
        if !isUsable(rect), node.kind == .thematicBreak {
            rect = estimatedSourceBlockLineRect(
                for: displayRange,
                textView: textView,
                textContainer: textContainer,
                bridge: bridge,
                nsDisplay: nsDisplay
            ) ?? .zero
        }
        guard isUsable(rect) else { return nil }

        if node.isSourceRevealBlockWhenActive {
            let visibleWidth = textView.enclosingScrollView?.contentView.bounds.width
                ?? textView.visibleRect.width
            rect.origin.x = max(0, textView.textContainerOrigin.x - 4)
            rect.size.width = max(rect.width, visibleWidth - rect.origin.x - 4, textContainer.containerSize.width)
            rect = rect.insetBy(dx: -2, dy: -6)
        } else {
            rect = rect.insetBy(dx: -3, dy: -4)
        }
        return rect
    }

    private func estimatedSourceBlockLineRect(
        for displayRange: NSRange,
        textView: NSTextView,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        nsDisplay: NSString
    ) -> CGRect? {
        let fullRange = NSRange(location: 0, length: nsDisplay.length)
        guard let paragraphRange = clampedParagraphRange(containing: displayRange, in: nsDisplay) else {
            return nil
        }
        let paragraphRect = textView.viewRect(forCharacterRange: paragraphRange, using: bridge) ?? .zero
        if isUsable(paragraphRect) {
            return paragraphRect
        }

        let baseFont = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        let lineHeight = max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), baseFont.pointSize + 4)
        let previousRect = nearestUsableParagraphRect(
            before: paragraphRange.location,
            textView: textView,
            bridge: bridge,
            nsDisplay: nsDisplay,
            fullRange: fullRange
        )
        let nextRect = nearestUsableParagraphRect(
            after: NSMaxRange(paragraphRange),
            textView: textView,
            bridge: bridge,
            nsDisplay: nsDisplay,
            fullRange: fullRange
        )

        let y: CGFloat
        switch (previousRect, nextRect) {
        case let (previous?, next?) where next.minY > previous.maxY:
            y = previous.maxY + ((next.minY - previous.maxY - lineHeight) / 2)
        case let (previous?, _):
            y = previous.maxY + lineHeight * 0.6
        case let (_, next?):
            y = max(0, next.minY - lineHeight * 1.6)
        default:
            let lineIndex = nsDisplay.substring(with: NSRange(location: 0, length: paragraphRange.location))
                .filter { $0 == "\n" }
                .count
            y = CGFloat(lineIndex) * lineHeight
        }

        let visibleWidth = textView.enclosingScrollView?.contentView.bounds.width
            ?? textView.visibleRect.width
        return CGRect(
            x: max(0, textView.textContainerOrigin.x - 4),
            y: max(0, y),
            width: max(visibleWidth, textContainer.containerSize.width, 1),
            height: lineHeight
        )
    }

    private func nearestUsableParagraphRect(
        before location: Int,
        textView: NSTextView,
        bridge: LayoutBridge,
        nsDisplay: NSString,
        fullRange: NSRange
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor > fullRange.location {
            let paragraphRange = nsDisplay.paragraphRange(for: NSRange(location: cursor - 1, length: 0))
            cursor = paragraphRange.location
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: nsDisplay) else {
                continue
            }
            let rect = textView.viewRect(forCharacterRange: paragraphRange, using: bridge) ?? .zero
            if isUsable(rect) { return rect }
        }
        return nil
    }

    private func nearestUsableParagraphRect(
        after location: Int,
        textView: NSTextView,
        bridge: LayoutBridge,
        nsDisplay: NSString,
        fullRange: NSRange
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor < NSMaxRange(fullRange) {
            let paragraphRange = nsDisplay.paragraphRange(for: NSRange(location: cursor, length: 0))
            cursor = max(NSMaxRange(paragraphRange), cursor + 1)
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: nsDisplay) else {
                continue
            }
            let rect = textView.viewRect(forCharacterRange: paragraphRange, using: bridge) ?? .zero
            if isUsable(rect) { return rect }
        }
        return nil
    }

    private func clampedParagraphRange(containing range: NSRange, in text: NSString) -> NSRange? {
        guard text.length > 0 else { return nil }
        let location = min(max(0, range.location), text.length - 1)
        let length = min(max(0, range.length), max(0, text.length - location))
        return text.paragraphRange(for: NSRange(location: location, length: length))
    }

    private func paragraphHasVisibleContent(_ range: NSRange, in text: NSString) -> Bool {
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard safeRange.length > 0 else { return false }
        return !text.substring(with: safeRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func normalizedDebugRect(_ rect: CGRect) -> CGRect {
        CGRect(
            x: max(0, rect.origin.x),
            y: max(0, rect.origin.y),
            width: max(1, rect.width),
            height: max(1, rect.height)
        )
    }

    private func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
            && rect.width > 0
            && rect.height > 0
    }

    private func format(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private func debugSnippet(_ value: String) -> String {
        let flattened = value
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: ";", with: ",")
        return String(flattened.prefix(120))
    }
}

private extension MarkdownMarkupKind {
    var renderedDebugName: String {
        switch self {
        case .heading(let level):
            return "heading\(level)"
        case .blockQuote:
            return "blockQuote"
        case .thematicBreak:
            return "horizontalRule"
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
}
