//
//  NativeUITextViewWrapper+RenderedElementDebug.swift
//  MarkdownEngineUIKit
//
//  Test/debug bridge for exposing rendered Markdown element geometry.
//

#if canImport(UIKit) && canImport(SwiftUI)
import UIKit
import SwiftUI
import MarkdownEngineCore

extension NativeUITextViewWrapper.Coordinator {
    func publishRenderedElementBoxesDebug(from textView: NativeUITextView, reason: String) {
        guard let notificationName = textView.markdownConfiguration.services.bus.renderedElementBoxesDidChange,
              textView.markdownConfiguration.core.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg else {
            return
        }

        textView.layoutManager.ensureLayout(for: textView.textContainer)

        let parsed = MarkdownParsedDocument.parse(displayState.storage)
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
        textView: NativeUITextView,
        nsDisplay: NSString
    ) -> CGRect? {
        var rect = glyphRect(for: displayRange, in: textView) ?? .zero
        if !isUsable(rect), displayRange.length > 0 {
            let paragraphRange = nsDisplay.paragraphRange(for: displayRange)
            rect = glyphRect(for: paragraphRange, in: textView) ?? .zero
        }
        if !isUsable(rect), node.kind == .thematicBreak {
            rect = estimatedSourceBlockLineRect(
                for: displayRange,
                textView: textView,
                nsDisplay: nsDisplay
            ) ?? .zero
        }
        guard isUsable(rect) else { return nil }

        if node.isSourceRevealBlockWhenActive {
            let visibleWidth = textView.bounds.width
            rect.origin.x = max(0, textView.textContainerInset.left - 4)
            rect.size.width = max(rect.width, visibleWidth - rect.origin.x - 4, textView.textContainer.size.width)
            rect = rect.insetBy(dx: -2, dy: -6)
        } else {
            rect = rect.insetBy(dx: -3, dy: -4)
        }
        return rect
    }

    private func estimatedSourceBlockLineRect(
        for displayRange: NSRange,
        textView: NativeUITextView,
        nsDisplay: NSString
    ) -> CGRect? {
        let fullRange = NSRange(location: 0, length: nsDisplay.length)
        guard let paragraphRange = clampedParagraphRange(containing: displayRange, in: nsDisplay) else {
            return nil
        }
        let paragraphRect = glyphRect(for: paragraphRange, in: textView) ?? .zero
        if isUsable(paragraphRect) {
            return paragraphRect
        }

        let lineHeight = max(textView.font?.lineHeight ?? 0, (textView.font?.pointSize ?? 17) + 4)
        let previousRect = nearestUsableParagraphRect(
            before: paragraphRange.location,
            textView: textView,
            nsDisplay: nsDisplay,
            fullRange: fullRange
        )
        let nextRect = nearestUsableParagraphRect(
            after: NSMaxRange(paragraphRange),
            textView: textView,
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
            y = textView.textContainerInset.top + CGFloat(lineIndex) * lineHeight
        }

        return CGRect(
            x: textView.textContainerInset.left,
            y: max(0, y),
            width: max(textView.bounds.width - textView.textContainerInset.left - textView.textContainerInset.right, 1),
            height: lineHeight
        )
    }

    private func nearestUsableParagraphRect(
        before location: Int,
        textView: NativeUITextView,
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
            let rect = glyphRect(for: paragraphRange, in: textView) ?? .zero
            if isUsable(rect) { return rect }
        }
        return nil
    }

    private func nearestUsableParagraphRect(
        after location: Int,
        textView: NativeUITextView,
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
            let rect = glyphRect(for: paragraphRange, in: textView) ?? .zero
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

    private func glyphRect(for range: NSRange, in textView: NativeUITextView) -> CGRect? {
        let fullLength = (textView.textStorage.string as NSString).length
        guard range.location >= 0,
              range.location <= fullLength,
              NSMaxRange(range) <= fullLength else {
            return nil
        }
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        if range.length > 0 {
            let glyphRange = textView.layoutManager.glyphRange(
                forCharacterRange: range,
                actualCharacterRange: nil
            )
            if glyphRange.length > 0 {
                var rect = textView.layoutManager.boundingRect(
                    forGlyphRange: glyphRange,
                    in: textView.textContainer
                )
                rect.origin.x += textView.textContainerInset.left
                rect.origin.y += textView.textContainerInset.top
                return rect
            }
        }
        guard let position = textView.position(from: textView.beginningOfDocument, offset: range.location) else {
            return nil
        }
        return textView.caretRect(for: position)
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
#endif
