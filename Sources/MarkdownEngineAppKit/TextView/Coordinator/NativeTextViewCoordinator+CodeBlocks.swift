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
    func updateCodeBlockSelection(
        textView: NSTextView,
        tokens: [MarkdownToken]? = nil,
        reason: String = "unspecified",
        inputTraceID: Int? = nil
    ) {
        let start = CFAbsoluteTimeGetCurrent()
        if reason == "typingIdle", lastPublishedCodeBlockSelectionsEmpty {
            return
        }
        guard let textContainer = textView.textContainer else {
            onCodeBlockSelectionChange?([])
            lastPublishedCodeBlockSelectionsEmpty = true
            return
        }

        if let tokens = tokens {
            cachedCodeBlockTokens = tokens.enumerated()
                .filter { $0.element.kind == .codeBlock }
                .map { (index: $0.offset, token: $0.element) }
        } else if cachedCodeBlockTokens.isEmpty {
            if !lastPublishedCodeBlockSelectionsEmpty {
                onCodeBlockSelectionChange?([])
                lastPublishedCodeBlockSelectionsEmpty = true
            }
            return
        }

        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect)
        let activeDisplayState = displayState?.mode == .wysiwyg ? displayState : nil
        let candidates = cachedCodeBlockTokens.compactMap { originalIndex, token -> (Int, MarkdownToken, NSRange)? in
            guard !activeTokenIndices.contains(originalIndex) else { return nil }
            let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: token.range)
                ?? token.range
            if let visibleRange,
               NSIntersectionRange(displayRange, visibleRange).length == 0 {
                return nil
            }
            return (originalIndex, token, displayRange)
        }
        if candidates.isEmpty {
            if !lastPublishedCodeBlockSelectionsEmpty {
                onCodeBlockSelectionChange?([])
                lastPublishedCodeBlockSelectionsEmpty = true
            }
            let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
            if elapsedMS > 8 {
                let visibleLocation = visibleRange?.location ?? NSNotFound
                let visibleLength = visibleRange?.length ?? 0
                let traceLabel = inputTraceID.map(String.init) ?? "nil"
                markdownEditorLogger.debug(
                    "Code block overlay refresh. traceID=\(traceLabel, privacy: .public), reason=\(reason, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), totalCodeBlocks=\(self.cachedCodeBlockTokens.count, privacy: .public), visibleCandidates=0, selections=0, visibleRange=(\(visibleLocation, privacy: .public), \(visibleLength, privacy: .public))"
                )
            }
            return
        }

        // One-shot viewport layout per document; individual offscreen rect queries
        // still ensure their target ranges when needed.
        if !didEnsureLayoutForCurrentDocument, let tlm = textView.textLayoutManager {
            let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? (textView.string as NSString).length)
            if let visibleRange,
               NSIntersectionRange(visibleRange, fullRange).length > 0 {
                layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
            } else {
                tlm.textViewportLayoutController.layoutViewport()
            }
            didEnsureLayoutForCurrentDocument = true
        }

        let selections: [CodeBlockSelection] = candidates.compactMap { originalIndex, token, displayRange in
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
        lastPublishedCodeBlockSelectionsEmpty = selections.isEmpty
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        if elapsedMS > 8 || cachedCodeBlockTokens.count > 100 {
            let visibleLocation = visibleRange?.location ?? NSNotFound
            let visibleLength = visibleRange?.length ?? 0
            let traceLabel = inputTraceID.map(String.init) ?? "nil"
            markdownEditorLogger.debug(
                "Code block overlay refresh. traceID=\(traceLabel, privacy: .public), reason=\(reason, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), totalCodeBlocks=\(self.cachedCodeBlockTokens.count, privacy: .public), visibleCandidates=\(candidates.count, privacy: .public), selections=\(selections.count, privacy: .public), visibleRange=(\(visibleLocation, privacy: .public), \(visibleLength, privacy: .public))"
            )
        }
    }
}
