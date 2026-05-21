//
//  NativeTextViewCoordinator+CodeBlocks.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Tracks code-block selections in the document so the host can render the
//  small "copy code" button overlay on top of every fenced code block. Skips
//  blocks the caret is currently inside (`activeTokenIndices`) to avoid the
//  button overlapping the cursor while editing.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    func updateCodeBlockSelection(textView: NSTextView, tokens: [MarkdownToken]? = nil) {
        guard let textContainer = textView.textContainer else {
            onCodeBlockSelectionChange?([])
            return
        }

        if let tokens = tokens {
            cachedCodeBlockTokens = tokens.enumerated()
                .filter { $0.element.kind == .codeBlock }
                .map { (index: $0.offset, token: $0.element) }
        } else if cachedCodeBlockTokens.isEmpty {
            onCodeBlockSelectionChange?([])
            return
        }

        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero

        // One-shot viewport layout per document; individual offscreen rect queries
        // still ensure their target ranges when needed.
        if !didEnsureLayoutForCurrentDocument, let tlm = textView.textLayoutManager {
            let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? (textView.string as NSString).length)
            if let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect),
               NSIntersectionRange(visibleRange, fullRange).length > 0 {
                layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
            } else {
                tlm.textViewportLayoutController.layoutViewport()
            }
            didEnsureLayoutForCurrentDocument = true
        }

        let selections: [CodeBlockSelection] = cachedCodeBlockTokens.compactMap { originalIndex, token in
            guard !activeTokenIndices.contains(originalIndex) else { return nil }
            let activeDisplayState = displayState?.mode == .wysiwyg ? displayState : nil
            let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: token.range)
                ?? token.range
            guard var boundingRect = textView.viewRect(forCharacterRange: displayRange, using: layoutBridge) else { return nil }

            boundingRect.origin.x = textView.textContainerOrigin.x - scrollOffset.x
            boundingRect.size.width = textContainer.containerSize.width

            let storageText = activeDisplayState?.storage ?? textView.string
            let nsStorageText = storageText as NSString
            guard NSMaxRange(token.contentRange) <= nsStorageText.length else { return nil }

            return CodeBlockSelection(
                id: originalIndex,
                rect: boundingRect,
                language: MarkdownTokenizer.extractLanguage(from: token, in: storageText),
                code: nsStorageText.substring(with: token.contentRange)
            )
        }

        onCodeBlockSelectionChange?(selections)
    }
}
