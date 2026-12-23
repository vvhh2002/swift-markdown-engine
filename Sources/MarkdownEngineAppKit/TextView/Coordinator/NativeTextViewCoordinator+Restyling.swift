//
//  NativeTextViewCoordinator+Restyling.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Re-tokenization, paragraph-scoped restyling, and the inline-replacement
//  pipeline. The TextDelegate extension decides WHEN and on WHICH ranges to
//  restyle; this extension owns the tokenize cache and the actual call into
//  `TextStylingService`.
//

import AppKit
import MarkdownEngineCore

private struct WYSIWYGSourceSelectionViewportAnchor {
    let scrollOrigin: CGPoint
    let visibleRange: NSRange
    let selection: NSRange
}

extension NativeTextViewCoordinator {
    /// Atomically rebuilds the text view's contents + base attributes + Markdown styling from a storage-form `text`; caller handles scroll/overscroll and code-block selection refresh.
    func rebuildTextStorageAndStyle(
        _ textView: NSTextView,
        from text: String,
        invalidateLayout: Bool = false
    ) {
        var rebuildTimer = PerformancePhaseTimer(phaseThresholdMS: 3)
        let reusedExistingDisplayState: Bool
        let displayState: MarkdownDisplayState
        if let currentDisplayState = self.displayState,
           currentDisplayState.mode == configuration.editingMode,
           currentDisplayState.storage == text {
            displayState = currentDisplayState
            reusedExistingDisplayState = true
        } else {
            displayState = makeDisplayState(fromStorageText: text)
            self.displayState = displayState
            reusedExistingDisplayState = false
        }
        rebuildTimer.mark("displayState")
        let displayText = displayState.display
        wikiLinkMetadata = displayState.wikiLinkMetadata
        syncEditorSession(
            storageText: text,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        rebuildTimer.mark("sync")

        AppKitRenderAdapter.applyDisplayText(displayText, to: textView)
        rebuildTimer.mark("applyDisplayText")
        lastSyncedText = text
        let nsDisplay = displayText as NSString
        guard let textStorage = textView.textStorage else { return }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        if fullRange.length != nsDisplay.length {
            markdownEditorLogger.debug(
                "Rebuild text storage length mismatch. displayLength=\(nsDisplay.length, privacy: .public), textStorageLength=\(fullRange.length, privacy: .public)"
            )
        }

        let (baseFont, paragraph) = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            configuration: configuration
        )
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: configuration.theme.bodyText,
            .paragraphStyle: paragraph
        ]

        let sourceText = styleSourceText(for: displayText)
        let sourceSelection = storageSelectionRange(forDisplaySelection: textView.selectedRange())
        let parsed = parsedDocument(for: sourceText)
        rebuildTimer.mark("parse")
        let tokens = parsed.tokens
        let caretLocation = textView.selectedRange().location
        activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &activeTokenIndices, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &activeTokenIndices,
            displaySelection: textView.selectedRange(),
            markup: parsed.markup
        )
        rebuildTimer.mark("activeTokens")

        let shouldDeferInitialWYSIWYGStyling = configuration.editingMode == .wysiwyg
            && nsDisplay.length >= 8_000
        let initialStyledRanges = shouldDeferInitialWYSIWYGStyling
            ? initialWYSIWYGStylingRanges(in: displayText, textView: textView)
            : [fullRange]
        rebuildTimer.mark("initialRanges")
        let ranges = MarkdownStyler.styleAttributes(
            text: displayText,
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            caretLocation: caretLocation,
            activeTokenIndices: activeTokenIndices,
            precomputedTokens: tokens,
            precomputedDocument: parsed.document,
            scopedRanges: shouldDeferInitialWYSIWYGStyling ? initialStyledRanges : nil,
            displayState: activeDisplayStateForStyling(),
            configuration: configuration
        )
        rebuildTimer.mark("style")
        if shouldDeferInitialWYSIWYGStyling {
            AppKitRenderAdapter.apply(
                styledRanges: [],
                to: textStorage,
                targetRanges: [fullRange],
                baseAttributes: baseAttrs,
                layoutBridge: layoutBridge
            )
        }
        rebuildTimer.mark("baseApply")
        AppKitRenderAdapter.apply(
            styledRanges: ranges,
            to: textStorage,
            targetRanges: initialStyledRanges,
            baseAttributes: baseAttrs,
            layoutBridge: layoutBridge
        )
        rebuildTimer.mark("styleApply")
        tableStylingWidth = layoutBridge?.tableLayoutWidth

        textView.typingAttributes = TextStylingService.makeBaseTypingAttributes(
            font: baseFont,
            paragraphStyle: paragraph,
            theme: configuration.theme
        )
        rebuildTimer.mark("typingAttrs")

        if let tlm = textView.textLayoutManager {
            if invalidateLayout {
                tlm.invalidateLayout(for: tlm.documentRange)
            }
            let fullRange = NSRange(location: 0, length: textStorage.length)
            if let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect),
               NSIntersectionRange(visibleRange, fullRange).length > 0 {
                layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
            } else {
                tlm.textViewportLayoutController.layoutViewport()
            }
        }
        rebuildTimer.mark("layout")
        (textView as? NativeTextView)?.invalidateLineNumberRuler()
        rebuildTimer.mark("ruler")
        if rebuildTimer.shouldLog(thresholdMS: 20) {
            markdownEditorLogger.debug(
                "WYSIWYG rebuild phases. totalMS=\(rebuildTimer.totalMS, privacy: .public), textLength=\((text as NSString).length, privacy: .public), displayLength=\(nsDisplay.length, privacy: .public), reusedDisplayState=\(reusedExistingDisplayState, privacy: .public), deferredInitialStyling=\(shouldDeferInitialWYSIWYGStyling, privacy: .public), initialRanges=\(initialStyledRanges.count, privacy: .public), phases=\(rebuildTimer.phaseSummary(), privacy: .public)"
            )
        }
        if shouldDeferInitialWYSIWYGStyling {
            scheduleDeferredInitialWYSIWYGStyling(
                textView: textView,
                displayText: displayText,
                alreadyStyledRanges: initialStyledRanges,
                tokens: tokens,
                document: parsed.document
            )
        } else {
            publishRenderedElementBoxesDebug(from: textView, reason: "rebuild")
        }
    }

    private func initialWYSIWYGStylingRanges(
        in displayText: String,
        textView: NSTextView
    ) -> [NSRange] {
        let nsDisplay = displayText as NSString
        guard nsDisplay.length > 0 else { return [] }
        let fallbackLength = min(nsDisplay.length, 4_000)
        let seedRange: NSRange
        if let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect),
           visibleRange.location != NSNotFound,
           visibleRange.length > 0 {
            let start = max(0, visibleRange.location - 512)
            let end = min(nsDisplay.length, NSMaxRange(visibleRange) + 2_048)
            seedRange = NSRange(location: start, length: max(1, end - start))
        } else {
            seedRange = NSRange(location: 0, length: fallbackLength)
        }
        return paragraphRanges(in: nsDisplay, intersecting: seedRange)
    }

    private func scheduleDeferredInitialWYSIWYGStyling(
        textView: NSTextView,
        displayText: String,
        alreadyStyledRanges: [NSRange],
        tokens: [MarkdownToken],
        document: MarkdownParsedDocument
    ) {
        deferredInitialStyleGeneration &+= 1
        let generation = deferredInitialStyleGeneration
        let chunks = deferredInitialWYSIWYGStyleChunks(
            displayText: displayText,
            excluding: alreadyStyledRanges
        )
        guard !chunks.isEmpty else {
            publishRenderedElementBoxesDebug(from: textView, reason: "rebuild")
            return
        }
        markdownEditorLogger.debug(
            "Initial WYSIWYG deferred styling scheduled. chunks=\(chunks.count, privacy: .public), displayLength=\((displayText as NSString).length, privacy: .public), initialRanges=\(alreadyStyledRanges.count, privacy: .public)"
        )
        scheduleDeferredInitialWYSIWYGStyleChunk(
            textView: textView,
            displayText: displayText,
            chunks: chunks,
            index: 0,
            generation: generation,
            tokens: tokens,
            document: document
        )
    }

    private func scheduleDeferredInitialWYSIWYGStyleChunk(
        textView: NSTextView,
        displayText: String,
        chunks: [NSRange],
        index: Int,
        generation: Int,
        tokens: [MarkdownToken],
        document: MarkdownParsedDocument
    ) {
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self,
                  let textView,
                  generation == self.deferredInitialStyleGeneration,
                  textView.string == displayText,
                  index < chunks.count else {
                return
            }
            if let lastUserTypingAt = self.lastUserTypingAt,
               Date().timeIntervalSince(lastUserTypingAt) < 0.2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self, weak textView] in
                    guard let self, let textView else { return }
                    self.scheduleDeferredInitialWYSIWYGStyleChunk(
                        textView: textView,
                        displayText: displayText,
                        chunks: chunks,
                        index: index,
                        generation: generation,
                        tokens: tokens,
                        document: document
                    )
                }
                return
            }
            let chunkStart = CFAbsoluteTimeGetCurrent()
            self.restyleTextView(
                textView,
                paragraphCandidates: [chunks[index]],
                tokens: tokens,
                document: document
            )
            let elapsedMS = (CFAbsoluteTimeGetCurrent() - chunkStart) * 1_000
            let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
            if diagnosticsActive || elapsedMS > 8 {
                markdownEditorLogger.debug(
                    "Initial WYSIWYG deferred style chunk. index=\(index, privacy: .public), total=\(chunks.count, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), range=(\(chunks[index].location, privacy: .public), \(chunks[index].length, privacy: .public))"
                )
            }
            if index + 1 < chunks.count {
                self.scheduleDeferredInitialWYSIWYGStyleChunk(
                    textView: textView,
                    displayText: displayText,
                    chunks: chunks,
                    index: index + 1,
                    generation: generation,
                    tokens: tokens,
                    document: document
                )
            } else {
                self.publishRenderedElementBoxesDebug(from: textView, reason: "rebuildDeferred")
            }
        }
    }

    func deferredInitialWYSIWYGStyleChunks(
        displayText: String,
        excluding styledRanges: [NSRange]
    ) -> [NSRange] {
        let nsDisplay = displayText as NSString
        let fullLength = nsDisplay.length
        guard fullLength > 0 else { return [] }
        let normalizedStyledRanges = styledRanges
            .map { NSIntersectionRange($0, NSRange(location: 0, length: fullLength)) }
            .filter { $0.length > 0 }
            .sorted { $0.location < $1.location }
        var chunks: [NSRange] = []
        var cursor = 0
        let targetChunkLength = 160
        let maxChunkLength = 220

        func appendChunks(in range: NSRange) {
            var chunkStart = range.location
            let rangeEnd = NSMaxRange(range)
            while chunkStart < rangeEnd {
                let tentativeEnd = min(rangeEnd, chunkStart + targetChunkLength)
                let hardEnd = min(rangeEnd, chunkStart + maxChunkLength)
                let chunkEnd = deferredInitialWYSIWYGChunkEnd(
                    in: nsDisplay,
                    start: chunkStart,
                    targetEnd: tentativeEnd,
                    hardEnd: hardEnd,
                    rangeEnd: rangeEnd
                )
                chunks.append(NSRange(location: chunkStart, length: max(0, chunkEnd - chunkStart)))
                guard chunkEnd > chunkStart else { break }
                chunkStart = chunkEnd
            }
        }

        for styledRange in normalizedStyledRanges {
            if cursor < styledRange.location {
                appendChunks(in: NSRange(location: cursor, length: styledRange.location - cursor))
            }
            cursor = max(cursor, NSMaxRange(styledRange))
        }
        if cursor < fullLength {
            appendChunks(in: NSRange(location: cursor, length: fullLength - cursor))
        }
        return chunks.filter { $0.length > 0 }
    }

    private func deferredInitialWYSIWYGChunkEnd(
        in text: NSString,
        start: Int,
        targetEnd: Int,
        hardEnd: Int,
        rangeEnd: Int
    ) -> Int {
        guard hardEnd < rangeEnd else { return rangeEnd }

        if targetEnd < hardEnd {
            let forwardRange = NSRange(location: targetEnd, length: hardEnd - targetEnd)
            let forwardBreak = text.range(of: "\n", options: [], range: forwardRange)
            if forwardBreak.location != NSNotFound {
                return min(rangeEnd, NSMaxRange(forwardBreak))
            }
        }

        let backwardStart = max(start + 1, targetEnd - 80)
        if backwardStart < targetEnd {
            let backwardRange = NSRange(location: backwardStart, length: targetEnd - backwardStart)
            let backwardBreak = text.range(of: "\n", options: .backwards, range: backwardRange)
            if backwardBreak.location != NSNotFound {
                return min(rangeEnd, NSMaxRange(backwardBreak))
            }
        }

        return min(rangeEnd, targetEnd)
    }

    func restyleTextView(
        _ textView: NSTextView,
        paragraphCandidates: [NSRange],
        tokens: [MarkdownToken]? = nil,
        document: MarkdownParsedDocument? = nil
    ) {
        if normalizeSourceTextStorageIfNeeded(textView, reason: "restyle") {
            return
        }

        let (baseFont, paragraphStyle) = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            configuration: configuration
        )

        TextStylingService.restyle(
            textView: textView,
            layoutBridge: layoutBridge,
            paragraphCandidates: paragraphCandidates,
            baseFont: baseFont,
            paragraphStyle: paragraphStyle,
            caretLocation: textView.selectedRange().location,
            activeTokenIndices: activeTokenIndices,
            wikiLinkIDProvider: { [weak self] range in
                self?.wikiLinkID(for: range)
            },
            precomputedTokens: tokens,
            precomputedDocument: document,
            displayState: activeDisplayStateForStyling(),
            configuration: configuration
        )
        (textView as? NativeTextView)?.invalidateLineNumberRuler()
        publishRenderedElementBoxesDebug(from: textView, reason: "restyle")
    }

    func makeDisplayState(fromStorageText storageText: String) -> MarkdownDisplayState {
        let parsed = parsedDocument(for: storageText)
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: displayState?.activeTokenIndices ?? []
        )
        return MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: configuration.editingMode,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
    }

    func makeStorageState(
        fromDisplayText displayText: String,
        textStorage _: NSTextStorage?
    ) -> MarkdownDisplayState {
        if configuration.editingMode == .wysiwyg {
            if let displayState, displayState.mode == .wysiwyg {
                return MarkdownDisplayService.makeStorageState(
                    from: displayText,
                    previousState: displayState,
                    configuration: configuration.coreConfiguration,
                    emojiResolver: configuration.services.emoji
                )
            }
            return MarkdownDisplayService.makeDisplayState(
                from: displayText,
                mode: .wysiwyg,
                configuration: configuration.coreConfiguration,
                emojiResolver: configuration.services.emoji
            )
        }

        let sourceText = displayState?.display == displayText
            ? displayState?.storage ?? displayText
            : displayText
        return MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .source,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
    }

    func styleSourceText(for displayText: String) -> String {
        if let pendingPlainTypingBatch,
           pendingPlainTypingBatch.currentDisplayText == displayText {
            return pendingPlainTypingBatch.currentSourceText
        }
        guard let displayState else { return displayText }
        if configuration.editingMode == .wysiwyg {
            return displayState.storage
        }
        if configuration.editingMode == .source {
            return displayState.display == displayText ? displayState.storage : displayText
        }
        if displayState.display == displayText {
            return displayState.storage
        }
        return displayText
    }

    @discardableResult
    func normalizeSourceTextStorageIfNeeded(_ textView: NSTextView, reason: String) -> Bool {
        guard configuration.editingMode == .source,
              let currentState = displayState else {
            return false
        }
        let storageText = currentState.storage
        guard textView.string != storageText else {
            return false
        }
        guard currentState.display == textView.string else {
            return false
        }

        let sourceSelection = currentState.storageRange(forDisplayRange: textView.selectedRange())

        let sourceLength = (storageText as NSString).length
        let safeSourceLocation = min(max(0, sourceSelection.location), sourceLength)
        let safeSourceSelection = NSRange(
            location: safeSourceLocation,
            length: min(max(0, sourceSelection.length), max(0, sourceLength - safeSourceLocation))
        )

        rebuildTextStorageAndStyle(textView, from: storageText)
        let nextState = displayState ?? MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let displaySelection = nextState.displayRange(forStorageRange: safeSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeDisplayLocation = min(max(0, displaySelection.location), displayLength)
        let safeDisplaySelection = NSRange(
            location: safeDisplayLocation,
            length: min(max(0, displaySelection.length), max(0, displayLength - safeDisplayLocation))
        )
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }
        textView.setSelectedRangeIfNeeded(safeDisplaySelection)
        syncEditorSession(
            storageText: nextState.storage,
            displayState: nextState,
            displaySelection: safeDisplaySelection
        )
        markdownEditorLogger.debug(
            "Normalized source text storage. reason=\(reason, privacy: .public), storageLength=\(sourceLength, privacy: .public)"
        )
        return true
    }

    func activeDisplayStateForStyling() -> MarkdownDisplayState? {
        guard let displayState else { return nil }
        if configuration.editingMode == .wysiwyg || displayState.containsSourcePreviews {
            return displayState
        }
        return nil
    }

    func storageSelectionRange(forDisplaySelection selection: NSRange) -> NSRange {
        if let pointerSelection = pendingRenderedTablePointerSourceSelection {
            if Date().timeIntervalSince(pointerSelection.createdAt) > 1.0 {
                pendingRenderedTablePointerSourceSelection = nil
            } else if pointerSelection.displaySelection == selection {
                return pointerSelection.sourceSelection
            }
        }
        if let pendingPlainTypingBatch,
           pendingPlainTypingBatch.currentDisplayText == textView?.string,
           let pendingRange = pendingPlainTypingBatch.storageRange(forPendingDisplayRange: selection) {
            return pendingRange
        }
        guard let displayState,
              configuration.editingMode == .wysiwyg else {
            return selection
        }
        return displayState.storageRange(forDisplayRange: selection)
    }

    func sourceRevealPolicy(
        for node: MarkdownMarkupNode,
        entryOrigin: SelectionEntryOrigin
    ) -> WYSIWYGElementEditState {
        switch derivedWYSIWYGDisplayState(for: node, entryOrigin: entryOrigin) {
        case .rendered:
            return .rendered
        case .sourceReveal, .cellSourceReveal:
            return .sourceReveal
        case .structuredEdit:
            return .structuredEdit
        }
    }

    func removeWYSIWYGAtomActiveTokens(from activeTokens: inout Set<Int>, markup: MarkdownMarkupNode) {
        guard configuration.editingMode == .wysiwyg else { return }
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  isWYSIWYGAtomActiveNode(node) else {
                continue
            }
            activeTokens.remove(tokenIndex)
        }
    }

    private func isWYSIWYGAtomActiveNode(_ node: MarkdownMarkupNode) -> Bool {
        switch node.kind {
        case .image, .imageEmbed, .latexBlock, .latexInline:
            return true
        default:
            return false
        }
    }

    func restoreWYSIWYGSourceRevealActiveTokens(
        from activeTokens: inout Set<Int>,
        displaySelection: NSRange,
        markup: MarkdownMarkupNode
    ) {
        guard configuration.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg else {
            return
        }

        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  node.isSourceRevealWhenActive,
                  sourceRevealPolicy(for: node, entryOrigin: selectionEntryOrigin) == .sourceReveal,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  shouldRevealWYSIWYGSource(
                    tokenIndex: tokenIndex,
                    displayRange: displayRange,
                    displaySelection: displaySelection,
                    displayState: displayState,
                    node: node
                  ) else {
                continue
            }
            activeTokens.insert(tokenIndex)
        }
    }

    private func shouldRevealWYSIWYGSource(
        tokenIndex: Int,
        displayRange: NSRange,
        displaySelection: NSRange,
        displayState: MarkdownDisplayState,
        node: MarkdownMarkupNode
    ) -> Bool {
        if displaySelection.length > 0 {
            return displaySelectionStartsInDisplayRange(displaySelection, displayRange: displayRange)
        }

        let wasAlreadyVisible = displayState.activeTokenIndices.contains(tokenIndex)
            || displayState.sourceRevealTokenIndices.contains(tokenIndex)
        if wasAlreadyVisible {
            return displaySelection.location >= displayRange.location
                && (
                    displaySelection.location <= NSMaxRange(displayRange)
                    || displaySelectionIsAtTrailingParagraphBoundary(
                        displaySelection,
                        displayRange: displayRange,
                        displayText: displayState.display as NSString
                    )
                )
        }

        if node.isSourceRevealInlineWhenActive {
            return displaySelection.location >= displayRange.location
                && displaySelection.location <= NSMaxRange(displayRange)
        }

        return displaySelection.location >= displayRange.location
            && displaySelection.location <= NSMaxRange(displayRange)
    }

    private func displaySelectionStartsInDisplayRange(
        _ displaySelection: NSRange,
        displayRange: NSRange
    ) -> Bool {
        displaySelection.location >= displayRange.location
            && displaySelection.location < NSMaxRange(displayRange)
    }

    private func displaySelectionIsAtTrailingParagraphBoundary(
        _ displaySelection: NSRange,
        displayRange: NSRange,
        displayText: NSString
    ) -> Bool {
        guard displaySelection.length == 0,
              displayText.length > 0,
              displayRange.location >= 0,
              displayRange.location < displayText.length else {
            return false
        }
        let safeLength = min(max(displayRange.length, 0), displayText.length - displayRange.location)
        let paragraphRange = displayText.paragraphRange(
            for: NSRange(location: displayRange.location, length: safeLength)
        )
        return displaySelection.location > NSMaxRange(displayRange)
            && displaySelection.location <= NSMaxRange(paragraphRange)
    }

    func activeWYSIWYGSourceVisibleTokenIndices(
        from activeTokens: Set<Int>,
        markup: MarkdownMarkupNode,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg else { return [] }
        guard !activeTokens.isEmpty else { return [] }
        let origin = entryOrigin ?? selectionEntryOrigin
        var visible: Set<Int> = []
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  activeTokens.contains(tokenIndex) else {
                continue
            }
            guard sourceRevealPolicy(for: node, entryOrigin: origin) == .sourceReveal,
                  node.isSourceRevealWhenActive else {
                continue
            }
            visible.insert(tokenIndex)
        }
        return visible
    }

    func activeExplicitSourceRevealTokenIndices(
        from activeTokens: Set<Int>,
        markup: MarkdownMarkupNode
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg,
              let previous = displayState?.sourceRevealTokenIndices,
              !previous.isEmpty else {
            return []
        }

        var visible: Set<Int> = []
        let retainExplicitRevealForKeyboard = selectionEntryOrigin == .keyboard
            || selectionEntryOrigin == .programmatic
            || selectionEntryOrigin == .explicitCommand
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  previous.contains(tokenIndex),
                  (activeTokens.contains(tokenIndex) || retainExplicitRevealForKeyboard) else {
                continue
            }
            if sourceRevealPolicy(for: node, entryOrigin: selectionEntryOrigin) != .sourceReveal {
                guard retainExplicitRevealForKeyboard,
                      previous.contains(tokenIndex),
                      case .table = node.kind else {
                    continue
                }
                visible.insert(tokenIndex)
                continue
            }
            visible.insert(tokenIndex)
        }
        return visible
    }

    func activeSourcePreviewSuppressedTokenIndices(
        sourceVisibleTokens: Set<Int>,
        explicitSourceRevealTokens: Set<Int>
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg,
              let previous = displayState?.sourcePreviewSuppressedTokenIndices,
              !previous.isEmpty else {
            return []
        }

        return previous.intersection(sourceVisibleTokens.union(explicitSourceRevealTokens))
    }

    func sourceBlockRefreshTokenState(
        activeTokenIndices: Set<Int>,
        parsed: ParsedDocument,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> SourceBlockRefreshTokenState {
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: activeTokenIndices,
            markup: parsed.markup,
            entryOrigin: entryOrigin
        )
        let explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
            from: activeTokenIndices,
            markup: parsed.markup
        )
        let sourcePreviewSuppressedTokens = activeSourcePreviewSuppressedTokenIndices(
            sourceVisibleTokens: sourceVisibleTokens,
            explicitSourceRevealTokens: explicitSourceRevealTokens
        )
        return SourceBlockRefreshTokenState(
            sourceVisibleTokens: sourceVisibleTokens,
            explicitSourceRevealTokens: explicitSourceRevealTokens,
            sourcePreviewSuppressedTokens: sourcePreviewSuppressedTokens
        )
    }

    func sourceBlockRefreshWouldChangeDisplayState(
        textView: NSTextView,
        sourceText: String,
        tokenState: SourceBlockRefreshTokenState,
        sourceRevealRanges: [NSRange] = []
    ) -> Bool {
        guard let currentState = displayState else { return true }
        return currentState.storage != sourceText
            || currentState.activeTokenIndices != tokenState.sourceVisibleTokens
            || currentState.sourceRevealTokenIndices != tokenState.explicitSourceRevealTokens
            || currentState.sourceRevealRanges != sourceRevealRanges
            || currentState.sourcePreviewSuppressedTokenIndices != tokenState.sourcePreviewSuppressedTokens
            || currentState.display != textView.string
    }

    func shouldSkipUnchangedSourceRevealDisplayRefresh(
        textView: NSTextView,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        tokenState: SourceBlockRefreshTokenState,
        currentState: MarkdownDisplayState?,
        sourceRevealRanges: [NSRange]? = nil,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              entryOrigin != .explicitCommand,
              let currentState else {
            return false
        }
        guard currentState.display == textView.string else {
            return false
        }
        if let sourceRevealRanges,
           currentState.sourceRevealRanges != sourceRevealRanges {
            return false
        }

        let visibleSourceTokens = currentState.activeTokenIndices
            .union(currentState.sourceRevealTokenIndices)
            .union(currentState.sourcePreviewSuppressedTokenIndices)
            .union(tokenState.sourceVisibleTokens)
            .union(tokenState.explicitSourceRevealTokens)
            .union(tokenState.sourcePreviewSuppressedTokens)
        let currentVisibleSourceTokens = currentState.activeTokenIndices
            .union(currentState.sourceRevealTokenIndices)
            .union(currentState.sourcePreviewSuppressedTokenIndices)
        if tokenState.anyVisibleTokens.isEmpty,
           !currentVisibleSourceTokens.isEmpty {
            return false
        }
        guard !visibleSourceTokens.isEmpty else {
            return true
        }

        let storageLength = (currentState.storage as NSString).length
        for node in parsed.markup.descendants(includingSelf: true) {
            guard node.isSourceRevealWhenActive,
                  let tokenIndex = node.tokenIndex,
                  visibleSourceTokens.contains(tokenIndex),
                  node.range.length < storageLength else {
                continue
            }
            if sourceSelection.length > 0 {
                if NSIntersectionRange(sourceSelection, node.range).length > 0 {
                    return false
                }
            } else if rangeContainsLocation(sourceSelection.location, in: node.range, tolerance: 2) {
                return false
            }
        }
        return true
    }

    func shouldSkipPointerStickySourceBlockRefresh(
        textView: NSTextView,
        sourceSelection: NSRange,
        displaySelection: NSRange,
        parsed: ParsedDocument,
        tokenState: SourceBlockRefreshTokenState,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              entryOrigin != .explicitCommand,
              selectionEntryOrigin == .pointer,
              let currentState = displayState,
              currentState.display == textView.string else {
            return false
        }

        let currentVisibleTokens = currentState.sourceRevealTokenIndices
            .union(currentState.sourcePreviewSuppressedTokenIndices)
        guard !currentVisibleTokens.isEmpty,
              tokenState.anyVisibleTokens.isDisjoint(with: currentVisibleTokens) else {
            return false
        }

        let displayLength = (currentState.display as NSString).length
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  currentVisibleTokens.contains(tokenIndex) else {
                continue
            }

            if sourceSelection.location != NSNotFound,
               rangeContainsLocation(sourceSelection.location, in: node.range, tolerance: 2) {
                activeTokenIndices.formUnion(currentVisibleTokens)
                logPointerStickySourceBlockRefreshSkip(
                    tokenIndex: tokenIndex,
                    sourceSelection: sourceSelection,
                    displaySelection: displaySelection,
                    sourceRange: node.range
                )
                return true
            }

            guard let displayRange = currentState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displaySelection.location != NSNotFound,
                  rangeContainsLocation(
                      displaySelection.location,
                      in: displayRange,
                      tolerance: min(12, max(2, displayLength))
                  ) else {
                continue
            }
            activeTokenIndices.formUnion(currentVisibleTokens)
            logPointerStickySourceBlockRefreshSkip(
                tokenIndex: tokenIndex,
                sourceSelection: sourceSelection,
                displaySelection: displaySelection,
                sourceRange: node.range
            )
            return true
        }

        return false
    }

    private func rangeContainsLocation(_ location: Int, in range: NSRange, tolerance: Int) -> Bool {
        guard location != NSNotFound, range.location != NSNotFound else { return false }
        return location >= max(0, range.location - tolerance)
            && location <= NSMaxRange(range) + tolerance
    }

    private func logPointerStickySourceBlockRefreshSkip(
        tokenIndex: Int,
        sourceSelection: NSRange,
        displaySelection: NSRange,
        sourceRange: NSRange
    ) {
        markdownEditorLogger.debug(
            "Pointer source block refresh skipped. reason=stickySameBlock, token=\(tokenIndex, privacy: .public), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), sourceRange=(\(sourceRange.location, privacy: .public), \(sourceRange.length, privacy: .public))"
        )
    }

    func explicitSourceRevealTokenIndices(
        for sourceSelection: NSRange,
        entryOrigin: SelectionEntryOrigin,
        markup: MarkdownMarkupNode
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg else { return [] }
        var result: Set<Int> = []
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  sourceRevealPolicy(for: node, entryOrigin: entryOrigin) == .sourceReveal,
                  sourceSelectionTouchesRange(sourceSelection, node.range) else {
                continue
            }
            result.insert(tokenIndex)
        }
        return result
    }

    @discardableResult
    func applyWYSIWYGSourceSelection(
        _ requestedSourceSelection: NSRange,
        entryOrigin: SelectionEntryOrigin,
        to textView: NSTextView,
        actionName: String? = nil,
        transitionReason: WYSIWYGEditingTransitionReason? = nil
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display == textView.string else {
            return false
        }

        let sourceText = currentState.storage
        let sourceLength = (sourceText as NSString).length
        let sourceLocation = min(max(requestedSourceSelection.location, 0), sourceLength)
        let sourceSelection = NSRange(
            location: sourceLocation,
            length: min(max(requestedSourceSelection.length, 0), max(0, sourceLength - sourceLocation))
        )
        let parsed = parsedDocument(for: sourceText)
        transitionWYSIWYGInteractionState(
            sourceText: sourceText,
            displaySelection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: transitionReason ?? (entryOrigin == .explicitCommand ? .explicitCommand : .selectionChange),
            entryOrigin: entryOrigin
        )
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        let explicitSourceRevealTokens = explicitSourceRevealTokenIndices(
            for: sourceSelection,
            entryOrigin: entryOrigin,
            markup: parsed.markup
        )
        nextActiveTokens.formUnion(explicitSourceRevealTokens)
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            explicitSourceRevealTokenIndices: explicitSourceRevealTokens,
            forcedSourcePreviewSuppressedTokenIndices: explicitSourceRevealTokens
        )
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let displaySelection = nextState.displayRange(forStorageRange: sourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(displaySelection.location, displayLength),
            length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
        )
        if currentState.storage == sourceText,
           currentState.display == textView.string,
           nextState.display == textView.string,
           sourceRevealMetadataPatchIsSafe(currentState: currentState, plan: plan, parsed: parsed) {
            let patchedState = displayStateByReplacingPresentationMetadata(
                currentState,
                plan: plan
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceSelection.metadataBeforeSet",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: sourceSelection,
                force: true
            )
            isProgrammaticEdit = true
            displayState = patchedState
            wikiLinkMetadata = patchedState.wikiLinkMetadata
            lastSyncedText = patchedState.storage
            activeTokenIndices = nextActiveTokens
            (textView as? NativeTextView)?.suppressAutoRevealOnce = true
            textView.setSelectedRangeIfNeeded(safeSelection)
            isProgrammaticEdit = false
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = safeSelection.location
            installPrecomputedEditorPresentationState(
                storageText: sourceText,
                parsedDocument: parsed.document,
                displayState: patchedState,
                selectedStorageRange: sourceSelection,
                activeTokenIndices: nextActiveTokens
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceSelection.metadataAfterSet",
                textView: textView,
                selection: safeSelection,
                sourceSelection: sourceSelection,
                force: true
            )
            if let actionName {
                textView.undoManager?.setActionName(actionName)
            }
            (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                reason: "sourceSelection.metadataPatch",
                selection: safeSelection
            )
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "sourceSelection.metadataNextRunLoop",
                    textView: textView,
                    selection: textView.selectedRange(),
                    sourceSelection: sourceSelection,
                    force: true
                )
            }
            return true
        }

        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.beforeApply",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        activeTokenIndices = nextActiveTokens
        AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterDisplayText",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        (textView as? NativeTextView)?.suppressAutoRevealOnce = true
        textView.setSelectedRangeIfNeeded(safeSelection)
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterSetSelection",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        let viewportAnchor = captureSourceSelectionViewportAnchor(
            textView: textView,
            selection: safeSelection
        )
        let restyleCandidates = sourceSelectionRestyleCandidates(
            previousState: currentState,
            nextState: nextState,
            parsed: parsed,
            sourceSelection: sourceSelection,
            displaySelection: safeSelection
        )
        restyleTextView(
            textView,
            paragraphCandidates: restyleCandidates,
            tokens: parsed.tokens,
            document: parsed.document
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterRestyle",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        let nativeTextView = textView as? NativeTextView
        restoreSourceSelectionViewportIfDrifted(
            anchor: viewportAnchor,
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            stage: "sourceSelection.afterRestyle"
        )
        nativeTextView?.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "sourceSelection.afterRestyle",
            selection: safeSelection
        )
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = safeSelection.location
        installPrecomputedEditorPresentationState(
            storageText: nextState.storage,
            parsedDocument: parsed.document,
            displayState: nextState,
            selectedStorageRange: sourceSelection,
            activeTokenIndices: nextActiveTokens
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterSyncEditorSession",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        if let actionName {
            textView.undoManager?.setActionName(actionName)
        }
        nativeTextView?.suppressAutoRevealOnce = true
        nativeTextView?.suppressAutoRevealUntil = Date().addingTimeInterval(0.38)
        updateCodeBlockSelection(textView: textView, tokens: parsed.tokens)
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterCodeBlockOverlay",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        nativeTextView?.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "sourceSelection.afterCodeBlockOverlay",
            selection: safeSelection
        )
        updateTableSelection(textView: textView)
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterTableSelection",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        nativeTextView?.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "sourceSelection.afterTableSelection",
            selection: safeSelection
        )
        publishRenderedElementBoxesDebug(from: textView, reason: "sourceSelection")
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterPublishBoxes",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        nativeTextView?.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "sourceSelection.afterPublishBoxes",
            selection: safeSelection
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceSelection.afterDerivedWork",
            textView: textView,
            selection: safeSelection,
            sourceSelection: sourceSelection,
            force: true
        )
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.logKeyboardNavigationVisibilityProbe(
                stage: "sourceSelection.nextRunLoop",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: sourceSelection,
                force: true
            )
        }
        return true
    }

    func activateWYSIWYGDoubleClickEditing(
        atDisplayLocation displayLocation: Int,
        in textView: NSTextView
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display == textView.string else {
            return false
        }
        let displayLength = (currentState.display as NSString).length
        let displaySelection = NSRange(location: min(max(0, displayLocation), displayLength), length: 0)
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        selectionEntryOrigin = .pointer
        return applyWYSIWYGSourceSelection(
            sourceSelection,
            entryOrigin: .pointer,
            to: textView,
            transitionReason: .doubleClick
        )
    }

    @discardableResult
    func collapseWYSIWYGEditingState(
        reason: WYSIWYGEditingTransitionReason,
        textView: NSTextView
    ) -> Bool {
        guard reason == .escape || reason == .focusLoss else { return false }
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: reason.rawValue, textView: textView)
        }
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }
        let displaySelection = textView.selectedRange()
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        let parsed = parsedDocument(for: currentState.storage)
        transitionWYSIWYGInteractionState(
            sourceText: currentState.storage,
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: reason,
            entryOrigin: .programmatic
        )
        let plan = currentWYSIWYGStateDisplayPlan(parsed: parsed, activeTokenIndices: [])
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let remappedSelection = nextState.displayRange(forStorageRange: sourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(remappedSelection.location, displayLength),
            length: min(remappedSelection.length, max(0, displayLength - min(remappedSelection.location, displayLength)))
        )
        isProgrammaticEdit = true
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        activeTokenIndices = []
        previousActiveTokenIndices = []
        AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        textView.setSelectedRangeIfNeeded(safeSelection)
        isProgrammaticEdit = false
        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: displayLength)],
            tokens: parsed.tokens,
            document: parsed.document
        )
        markdownEditorLogger.debug(
            "WYSIWYG editing state collapsed. reason=\(reason.rawValue, privacy: .public), displaySelection=(\(safeSelection.location, privacy: .public), \(safeSelection.length, privacy: .public)), \(self.wysiwygDebugFields(sourceSelection: sourceSelection, parsed: parsed, plan: plan), privacy: .public)"
        )
        return true
    }

    private func sourceSelectionTouchesRange(_ selection: NSRange, _ sourceRange: NSRange) -> Bool {
        guard selection.location != NSNotFound,
              sourceRange.location != NSNotFound else {
            return false
        }
        if selection.length > 0 {
            return NSIntersectionRange(selection, sourceRange).length > 0
        }
        return selection.location >= sourceRange.location
            && selection.location <= NSMaxRange(sourceRange)
    }

    func refreshWYSIWYGDisplayStateForActiveSourceBlocks(
        _ textView: NSTextView,
        sourceText: String,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        activeTokenIndices: Set<Int>,
        entryOrigin: SelectionEntryOrigin? = nil,
        sourceRevealAnchorRange: NSRange? = nil,
        flushPointerLayoutAfterRestore: Bool = true
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg else { return false }
        let refreshStart = CFAbsoluteTimeGetCurrent()
        let tokenState = sourceBlockRefreshTokenState(
            activeTokenIndices: activeTokenIndices,
            parsed: parsed,
            entryOrigin: entryOrigin
        )
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: activeTokenIndices,
            explicitSourceRevealTokenIndices: tokenState.explicitSourceRevealTokens,
            forcedSourcePreviewSuppressedTokenIndices: tokenState.sourcePreviewSuppressedTokens
        )
        let plannedTokenState = SourceBlockRefreshTokenState(
            sourceVisibleTokens: plan.activeTokenIndices,
            explicitSourceRevealTokens: plan.sourceRevealTokenIndices,
            sourcePreviewSuppressedTokens: plan.sourcePreviewSuppressedTokenIndices
        )
        let sourceRevealRanges = plan.sourceRevealRanges

        let currentState = displayState
        if shouldSkipPointerStickySourceBlockRefresh(
            textView: textView,
            sourceSelection: sourceSelection,
            displaySelection: textView.selectedRange(),
            parsed: parsed,
            tokenState: plannedTokenState,
            entryOrigin: entryOrigin
        ) {
            return false
        }
        if shouldSkipUnchangedSourceRevealDisplayRefresh(
            textView: textView,
            sourceSelection: sourceSelection,
            parsed: parsed,
            tokenState: plannedTokenState,
            currentState: currentState,
            sourceRevealRanges: sourceRevealRanges,
            entryOrigin: entryOrigin
        ) {
            return false
        }
        if !sourceBlockRefreshWouldChangeDisplayState(
            textView: textView,
            sourceText: sourceText,
            tokenState: plannedTokenState,
            sourceRevealRanges: sourceRevealRanges
        ) {
            return false
        }

        if let currentState,
           currentState.storage == sourceText,
           currentState.display == textView.string,
           sourceRevealMetadataPatchIsSafe(currentState: currentState, plan: plan, parsed: parsed) {
            let patchedState = displayStateByReplacingPresentationMetadata(
                currentState,
                plan: plan
            )
            let adjustedSourceSelection = normalizedWYSIWYGSourceRevealSelection(
                sourceSelection,
                markup: parsed.markup,
                activeTokenIndices: plan.activeTokenIndices.union(plan.sourceRevealTokenIndices)
            )
            let displaySelection = patchedState.displayRange(forStorageRange: adjustedSourceSelection)
            let displayLength = (patchedState.display as NSString).length
            let safeSelection = NSRange(
                location: min(displaySelection.location, displayLength),
                length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceBlockRefresh.metadataBeforeSet",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: adjustedSourceSelection,
                force: true
            )
            isProgrammaticEdit = true
            displayState = patchedState
            self.activeTokenIndices = plan.activeTokenIndices
            (textView as? NativeTextView)?.suppressAutoRevealOnce = true
            textView.setSelectedRangeIfNeeded(safeSelection)
            isProgrammaticEdit = false
            previousActiveTokenIndices = self.activeTokenIndices
            previousCaretLocation = safeSelection.location
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceBlockRefresh.metadataAfterSet",
                textView: textView,
                selection: safeSelection,
                sourceSelection: adjustedSourceSelection,
                force: true
            )
            markdownEditorLogger.debug(
                "WYSIWYG source block refresh metadata patch. totalMS=\(((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000), privacy: .public), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), displaySelection=(\(safeSelection.location, privacy: .public), \(safeSelection.length, privacy: .public)), \(self.wysiwygDebugFields(sourceSelection: adjustedSourceSelection, parsed: parsed, plan: plan, entryOrigin: entryOrigin), privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
            )
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "sourceBlockRefresh.metadataNextRunLoop",
                    textView: textView,
                    selection: textView.selectedRange(),
                    sourceSelection: adjustedSourceSelection,
                    force: true
                )
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "sourceBlockRefresh.metadataAfter80ms",
                    textView: textView,
                    selection: textView.selectedRange(),
                    sourceSelection: adjustedSourceSelection,
                    force: true
                )
            }
            return true
        }

        let buildStart = CFAbsoluteTimeGetCurrent()
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let buildMS = (CFAbsoluteTimeGetCurrent() - buildStart) * 1_000
        if buildMS > 20 {
            markdownEditorLogger.debug(
                "WYSIWYG source reveal display state build. elapsedMS=\(buildMS, privacy: .public), totalMS=\(((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000), privacy: .public), sourceLength=\((sourceText as NSString).length, privacy: .public), displayLength=\((textView.string as NSString).length, privacy: .public), visibleTokens=\(plan.activeTokenIndices.count, privacy: .public), explicitTokens=\(plan.sourceRevealTokenIndices.count, privacy: .public), suppressedTokens=\(plan.sourcePreviewSuppressedTokenIndices.count, privacy: .public), displayChanged=\((currentState?.display != nextState.display || textView.string != nextState.display), privacy: .public), \(self.wysiwygDebugFields(sourceSelection: sourceSelection, parsed: parsed, plan: plan, entryOrigin: entryOrigin), privacy: .public)"
            )
        }
        guard currentState?.activeTokenIndices != plan.activeTokenIndices
                || currentState?.sourceRevealTokenIndices != plan.sourceRevealTokenIndices
                || currentState?.sourceRevealRanges != sourceRevealRanges
                || currentState?.sourcePreviewSuppressedTokenIndices != plan.sourcePreviewSuppressedTokenIndices
                || currentState?.display != nextState.display
                || textView.string != nextState.display else {
            return false
        }
        let adjustedSourceSelection = normalizedWYSIWYGSourceRevealSelection(
            sourceSelection,
            markup: parsed.markup,
            activeTokenIndices: plan.activeTokenIndices.union(plan.sourceRevealTokenIndices)
        )
        let containsFence = nextState.display.contains("```")
        let displaySelection = nextState.displayRange(forStorageRange: adjustedSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(displaySelection.location, displayLength),
            length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
        )
        let currentDisplaySelection = displayState?.displayRange(forStorageRange: adjustedSourceSelection)
        markdownEditorLogger.debug(
            "WYSIWYG source block refresh applying. visibleTokens=\(plan.activeTokenIndices.count, privacy: .public), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), adjustedSourceSelection=(\(adjustedSourceSelection.location, privacy: .public), \(adjustedSourceSelection.length, privacy: .public)), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), safeSelection=(\(safeSelection.location, privacy: .public), \(safeSelection.length, privacy: .public)), displayLength=\(displayLength, privacy: .public), containsFence=\(containsFence, privacy: .public), \(self.wysiwygDebugFields(sourceSelection: adjustedSourceSelection, parsed: parsed, plan: plan, entryOrigin: entryOrigin), privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
        )
        let displayTextChanged = textView.string != nextState.display
        if let nativeTextView = textView as? NativeTextView {
            let beforeRanges = currentDisplaySelection.map { [("currentDisplaySelection", $0)] } ?? []
            markdownEditorLogger.debug(
                "WYSIWYG source block refresh layout before apply. \(nativeTextView.pointerLayoutDebugSnapshot(reason: "sourceBlockRefresh.beforeApply", ranges: beforeRanges), privacy: .public)"
            )
        }

        let applyRefresh = {
            self.isProgrammaticEdit = true
            self.displayState = nextState
            self.wikiLinkMetadata = nextState.wikiLinkMetadata
            self.lastSyncedText = nextState.storage
            if displayTextChanged {
                AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
            }
            (textView as? NativeTextView)?.suppressAutoRevealOnce = true
            textView.setSelectedRangeIfNeeded(safeSelection)
            if let nativeTextView = textView as? NativeTextView {
                markdownEditorLogger.debug(
                    "WYSIWYG source block refresh layout after apply. \(nativeTextView.pointerLayoutDebugSnapshot(reason: "sourceBlockRefresh.afterApply", ranges: [("safeSelection", safeSelection)]), privacy: .public)"
                )
            }
            self.isProgrammaticEdit = false
        }
        if let nativeTextView = textView as? NativeTextView,
           nativeTextView.isHandlingPointerMouseDown {
            let selectionAnchorBeforeRange = sourceRevealAnchorRange == nil ? currentDisplaySelection : nil
            let selectionAnchorAfterRange = sourceRevealAnchorRange == nil ? safeSelection : nil
            let anchorBeforeRange = sourceRevealAnchorRange.flatMap {
                self.displayState?.mergedDisplayRange(intersectingStorageRange: $0)
            } ?? selectionAnchorBeforeRange
            let maxAnchorDelta = sourceRevealAnchorRange == nil
                ? nil
                : max(textView.visibleRect.height * 3, 2_400)
            nativeTextView.preservePointerScrollDuringMutation(
                reason: "sourceBlockRefresh",
                anchorBeforeRange: anchorBeforeRange,
                anchorAfterRange: {
                    sourceRevealAnchorRange.flatMap {
                        nextState.mergedDisplayRange(intersectingStorageRange: $0)
                    } ?? selectionAnchorAfterRange
                },
                maxAnchorDelta: maxAnchorDelta,
                flushLayoutAfterRestore: flushPointerLayoutAfterRestore,
                applyRefresh
            )
        } else {
            if entryOrigin == .keyboard {
                (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                    reason: "sourceBlockRefresh",
                    selection: safeSelection
                )
            }
            applyRefresh()
        }
        markdownEditorLogger.debug(
            "WYSIWYG source block refresh complete. textViewLength=\((textView.string as NSString).length, privacy: .public), textViewContainsFence=\(textView.string.contains("```"), privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public)), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
        )
        return true
    }

    private func normalizedWYSIWYGSourceRevealSelection(
        _ sourceSelection: NSRange,
        markup: MarkdownMarkupNode,
        activeTokenIndices: Set<Int>
    ) -> NSRange {
        guard configuration.editingMode == .wysiwyg else { return sourceSelection }
        if sourceSelection.length > 0 {
            return expandedWYSIWYGSourceRevealRangeSelection(
                sourceSelection,
                markup: markup,
                activeTokenIndices: activeTokenIndices
            )
        }

        let matchingNodes = markup.descendants(includingSelf: true).filter { node in
            guard let tokenIndex = node.tokenIndex,
                  activeTokenIndices.contains(tokenIndex),
                  node.isSourceRevealWhenActive else {
                return false
            }

            return sourceSelection.location >= node.range.location
                && sourceSelection.location <= NSMaxRange(node.range) + 1
        }

        guard let node = matchingNodes.min(by: { $0.range.length < $1.range.length }) else {
            return sourceSelection
        }

        let isBoundarySelection = sourceSelection.location <= node.range.location
            || sourceSelection.location >= NSMaxRange(node.range)
        guard isBoundarySelection else {
            return sourceSelection
        }

        guard node.isSourceRevealInlineWhenActive || sourceRevealSelectionUsesContentRange(node.kind) else {
            return sourceSelection
        }

        if sourceSelection.length == 0,
           sourceSelection.location >= NSMaxRange(node.range) {
            if node.kind == .wikiLink,
               let contentRange = node.contentRange {
                return NSRange(location: NSMaxRange(contentRange), length: 0)
            }
            return NSRange(location: NSMaxRange(node.range), length: 0)
        }
        if sourceSelection.length == 0,
           sourceSelection.location <= node.range.location {
            return NSRange(location: node.range.location, length: 0)
        }

        return NSRange(
            location: preferredSourceRevealCaretLocation(in: node, fallback: sourceSelection.location),
            length: 0
        )
    }

    private func expandedWYSIWYGSourceRevealRangeSelection(
        _ sourceSelection: NSRange,
        markup: MarkdownMarkupNode,
        activeTokenIndices: Set<Int>
    ) -> NSRange {
        guard sourceSelection.location != NSNotFound else { return sourceSelection }

        var lower = sourceSelection.location
        var upper = NSMaxRange(sourceSelection)
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  activeTokenIndices.contains(tokenIndex),
                  node.isSourceRevealWhenActive,
                  case .heading = node.kind,
                  let contentRange = node.contentRange,
                  NSIntersectionRange(sourceSelection, contentRange).length > 0 else {
                continue
            }

            if sourceSelection.location <= contentRange.location {
                lower = min(lower, node.range.location)
            }
            if NSMaxRange(sourceSelection) >= NSMaxRange(contentRange) {
                upper = max(upper, NSMaxRange(node.range))
            }
        }

        guard lower != sourceSelection.location || upper != NSMaxRange(sourceSelection) else {
            return sourceSelection
        }
        return NSRange(location: lower, length: max(0, upper - lower))
    }

    private func preferredSourceRevealCaretLocation(in node: MarkdownMarkupNode, fallback: Int) -> Int {
        if let contentRange = node.contentRange, contentRange.length > 0 {
            return contentRange.location
        }

        let lower = node.range.location
        let upper = max(lower, NSMaxRange(node.range) - 1)
        return min(max(max(lower, fallback), lower + 1), upper)
    }

    private func sourceRevealSelectionUsesContentRange(_ kind: MarkdownMarkupKind) -> Bool {
        switch kind {
        case .codeBlock, .mermaidBlock:
            return true
        default:
            return false
        }
    }

    @discardableResult
    func activateWYSIWYGTableSourceForEditing(
        tableRange requestedTableRange: NSRange? = nil,
        sourceSelection requestedSourceSelection: NSRange? = nil,
        in textView: NSTextView
    ) -> Bool {
        activateWYSIWYGWholeTableSourceForEditing(
            tableRange: requestedTableRange,
            sourceSelection: requestedSourceSelection,
            in: textView
        )
    }

    private func displayStateByReplacingPresentationMetadata(
        _ state: MarkdownDisplayState,
        plan: WYSIWYGStateDisplayPlan
    ) -> MarkdownDisplayState {
        MarkdownDisplayState(
            mode: state.mode,
            storage: state.storage,
            display: state.display,
            segments: state.segments,
            wikiLinkMetadata: state.wikiLinkMetadata,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            documentModel: state.documentModel
        )
    }

    private func sourceRevealMetadataPatchIsSafe(
        currentState: MarkdownDisplayState,
        plan: WYSIWYGStateDisplayPlan,
        parsed: ParsedDocument
    ) -> Bool {
        guard currentState.sourceRevealTokenIndices == plan.sourceRevealTokenIndices else {
            return false
        }
        // The patch only swaps metadata; the display text was built from the
        // current token sets. If the plan reveals different blocks (for example
        // an active block is no longer active), the text has to be rebuilt.
        guard currentState.activeTokenIndices.union(currentState.sourceRevealTokenIndices)
                == plan.activeTokenIndices.union(plan.sourceRevealTokenIndices) else {
            return false
        }

        let changedRanges = currentState.sourceRevealRanges + plan.sourceRevealRanges
        for range in changedRanges where range.location != NSNotFound && range.length > 0 {
            if sourceRevealRangeRequiresDisplayRebuild(range, parsed: parsed) {
                return false
            }
        }
        return true
    }

    private func sourceRevealRangeRequiresDisplayRebuild(
        _ range: NSRange,
        parsed: ParsedDocument
    ) -> Bool {
        for node in parsed.markup.descendants(includingSelf: true) {
            guard sourceRangesTouch(range, node.range) else { continue }
            if node.markerRanges.contains(where: { sourceRangesTouch(range, $0) }) {
                return true
            }
        }
        return false
    }

    private func sourceRangesTouch(_ lhs: NSRange, _ rhs: NSRange) -> Bool {
        guard lhs.location != NSNotFound,
              rhs.location != NSNotFound else {
            return false
        }
        if lhs.length == 0 || rhs.length == 0 {
            let lhsLocation = lhs.location
            return lhsLocation >= rhs.location && lhsLocation <= NSMaxRange(rhs)
        }
        return NSIntersectionRange(lhs, rhs).length > 0
    }

    private func sourceSelectionRestyleCandidates(
        previousState: MarkdownDisplayState,
        nextState: MarkdownDisplayState,
        parsed: ParsedDocument,
        sourceSelection: NSRange,
        displaySelection: NSRange
    ) -> [NSRange] {
        let nsDisplay = nextState.display as NSString
        guard nsDisplay.length > 0 else { return [] }

        var sourceRanges: [NSRange] = [sourceSelection]
        sourceRanges.append(contentsOf: previousState.sourceRevealRanges)
        sourceRanges.append(contentsOf: nextState.sourceRevealRanges)

        let activeIndices = previousState.activeTokenIndices.union(nextState.activeTokenIndices)
        for index in activeIndices where index >= 0 && index < parsed.tokens.count {
            sourceRanges.append(parsed.tokens[index].range)
        }

        if case .editing(.tableCellEditing(let tableRange, let cellRange)) = wysiwygInteractionState {
            sourceRanges.append(tableRange)
            sourceRanges.append(cellRange)
        }

        var candidates: [NSRange] = []
        for sourceRange in sourceRanges where sourceRange.location != NSNotFound {
            if let displayRange = nextState.mergedDisplayRange(intersectingStorageRange: sourceRange) {
                candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displayRange))
            } else {
                let displayRange = nextState.displayRange(forStorageRange: sourceRange)
                candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displayRange))
            }
        }
        candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displaySelection))

        var seen: Set<String> = []
        return candidates.compactMap { range in
            let clipped = NSIntersectionRange(range, NSRange(location: 0, length: nsDisplay.length))
            guard clipped.length > 0 else { return nil }
            let key = "\(clipped.location):\(clipped.length)"
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return clipped
        }
    }

    private func captureSourceSelectionViewportAnchor(
        textView: NSTextView,
        selection: NSRange
    ) -> WYSIWYGSourceSelectionViewportAnchor? {
        guard let scrollView = textView.enclosingScrollView,
              let visibleRange = layoutBridge?.visibleDisplayRange(in: textView.visibleRect),
              visibleRange.location != NSNotFound,
              visibleRange.length > 0 else {
            return nil
        }
        return WYSIWYGSourceSelectionViewportAnchor(
            scrollOrigin: scrollView.contentView.bounds.origin,
            visibleRange: visibleRange,
            selection: selection
        )
    }

    private func restoreSourceSelectionViewportIfDrifted(
        anchor: WYSIWYGSourceSelectionViewportAnchor?,
        textView: NSTextView,
        selection: NSRange,
        sourceSelection: NSRange,
        stage: String
    ) {
        guard let anchor,
              let scrollView = textView.enclosingScrollView,
              let currentVisibleRange = layoutBridge?.visibleDisplayRange(in: textView.visibleRect),
              currentVisibleRange.location != NSNotFound,
              currentVisibleRange.length > 0,
              selection.location != NSNotFound else {
            return
        }

        let currentOrigin = scrollView.contentView.bounds.origin
        let originUnchanged = abs(currentOrigin.x - anchor.scrollOrigin.x) <= 0.5
            && abs(currentOrigin.y - anchor.scrollOrigin.y) <= 0.5
        guard originUnchanged else { return }

        let anchorContainedSelection = sourceSelectionDisplayRange(anchor.selection, touches: anchor.visibleRange)
        let currentContainsSelection = sourceSelectionDisplayRange(selection, touches: currentVisibleRange)
        let rangeDrift = abs(currentVisibleRange.location - anchor.visibleRange.location)
        let driftThreshold = max(300, anchor.visibleRange.length)
        guard (anchorContainedSelection && !currentContainsSelection) || rangeDrift > driftThreshold else {
            return
        }

        let beforeRange = currentVisibleRange
        let beforeOrigin = currentOrigin
        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        let layoutRange = NSIntersectionRange(anchor.visibleRange, fullRange)
        if layoutRange.length > 0 {
            layoutBridge?.ensureLayout(for: layoutRange)
        }
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        scrollView.contentView.scroll(to: anchor.scrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let afterRange = layoutBridge?.visibleDisplayRange(in: textView.visibleRect)
        markdownEditorLogger.debug(
            "WYSIWYG source selection viewport drift restored. stage=\(stage, privacy: .public), beforeOrigin=(\(beforeOrigin.x, privacy: .public),\(beforeOrigin.y, privacy: .public)), restoredOrigin=(\(anchor.scrollOrigin.x, privacy: .public),\(anchor.scrollOrigin.y, privacy: .public)), anchorVisibleRange=(\(anchor.visibleRange.location, privacy: .public),\(anchor.visibleRange.length, privacy: .public)), beforeVisibleRange=(\(beforeRange.location, privacy: .public),\(beforeRange.length, privacy: .public)), afterVisibleRange=(\(afterRange?.location ?? -1, privacy: .public),\(afterRange?.length ?? -1, privacy: .public)), selection=(\(selection.location, privacy: .public),\(selection.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public),\(sourceSelection.length, privacy: .public)), rangeDrift=\(rangeDrift, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView, currentScroll: anchor.scrollOrigin), privacy: .public)"
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "\(stage).afterViewportRestore",
            textView: textView,
            selection: selection,
            sourceSelection: sourceSelection,
            force: true
        )
    }

    private func sourceSelectionDisplayRange(_ selection: NSRange, touches visibleRange: NSRange) -> Bool {
        guard selection.location != NSNotFound,
              visibleRange.location != NSNotFound else {
            return false
        }
        if selection.length > 0 {
            return NSIntersectionRange(selection, visibleRange).length > 0
        }
        return selection.location >= visibleRange.location
            && selection.location <= NSMaxRange(visibleRange)
    }

    private func tableCellSourceRevealRestyleCandidates(
        previousState: MarkdownDisplayState,
        nextState: MarkdownDisplayState,
        tableRange: NSRange,
        cellRange: NSRange,
        sourceSelection: NSRange
    ) -> [NSRange] {
        let nsDisplay = nextState.display as NSString
        guard nsDisplay.length > 0 else { return [] }

        var sourceRanges = [cellRange, sourceSelection]
        sourceRanges.append(contentsOf: previousState.sourceRevealRanges.filter { oldRange in
            oldRange.location != NSNotFound
                && NSIntersectionRange(oldRange, tableRange).length > 0
        })

        var candidates: [NSRange] = []
        for sourceRange in sourceRanges where sourceRange.location != NSNotFound {
            if let displayRange = nextState.mergedDisplayRange(intersectingStorageRange: sourceRange) {
                candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displayRange))
            } else {
                let displayRange = nextState.displayRange(forStorageRange: sourceRange)
                candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displayRange))
            }
        }
        if candidates.isEmpty {
            let fallback = nextState.displayRange(forStorageRange: tableRange)
            candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: fallback))
        }

        var seen: Set<String> = []
        return candidates.compactMap { range in
            let clipped = NSIntersectionRange(range, NSRange(location: 0, length: nsDisplay.length))
            guard clipped.length > 0 || nsDisplay.length == 0 else { return nil }
            let key = "\(clipped.location):\(clipped.length)"
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return clipped
        }
    }

    @discardableResult
    func activateWYSIWYGTableCellSourceEditing(
        tableRange requestedTableRange: NSRange? = nil,
        sourceSelection requestedSourceSelection: NSRange? = nil,
        in textView: NSTextView
    ) -> Bool {
        let activationStart = CFAbsoluteTimeGetCurrent()
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        var phaseTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
        func markPhase(_ name: String) {
            phaseTimer.mark(name)
        }
        func logActivationPhases(
            outcome: String,
            sourceSelection: NSRange = NSRange(location: NSNotFound, length: 0),
            plan: WYSIWYGStateDisplayPlan? = nil,
            parsed: ParsedDocument? = nil
        ) {
            guard diagnosticsActive || phaseTimer.totalMS > 8 else { return }
            let debugFields = parsed.map {
                self.wysiwygDebugFields(sourceSelection: sourceSelection, parsed: $0, plan: plan)
            } ?? "interactionState=\(self.wysiwygInteractionState.description), editState=\(self.wysiwygInteractionState.editStateDescription), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none"), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue)"
            markdownEditorLogger.debug(
                "activateTableSourceRevealForKeyboardSelectionIfNeeded phases. outcome=\(outcome, privacy: .public), active=\(diagnosticsActive, privacy: .public), totalMS=\(((CFAbsoluteTimeGetCurrent() - activationStart) * 1_000), privacy: .public), phases=\(phaseTimer.phaseSummary(), privacy: .public), selection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), \(debugFields, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
            )
        }
        func pointSummary(_ point: CGPoint?) -> String {
            guard let point else { return "nil" }
            return "(\(String(format: "%.1f", point.x)),\(String(format: "%.1f", point.y)))"
        }
        func logKeyboardScrollProbe(
            outcome: String,
            before: CGPoint?,
            after: CGPoint?,
            selection: NSRange
        ) {
            let recentKeyboardTrace = lastKeyboardNavigationTraceID > 0
                && CFAbsoluteTimeGetCurrent() - lastKeyboardNavigationTraceStartedAt < 0.75
            let dx = (after?.x ?? before?.x ?? 0) - (before?.x ?? after?.x ?? 0)
            let dy = (after?.y ?? before?.y ?? 0) - (before?.y ?? after?.y ?? 0)
            guard diagnosticsActive || recentKeyboardTrace || abs(dx) > 0.5 || abs(dy) > 0.5 else {
                return
            }
            markdownEditorLogger.debug(
                "WYSIWYG table cell source reveal scroll. outcome=\(outcome, privacy: .public), before=\(pointSummary(before), privacy: .public), after=\(pointSummary(after), privacy: .public), delta=\(pointSummary(CGPoint(x: dx, y: dy)), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), \(self.keyboardNavigationTraceDebugFields(textView: textView, currentScroll: after), privacy: .public)"
            )
        }

        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "tableCellSourceActivation", textView: textView)
            markPhase("flushPendingPlainTyping")
        }

        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            logActivationPhases(outcome: "missingState")
            return false
        }

        let sourceText = currentState.storage
        let parsed = parsedDocument(for: sourceText)
        markPhase("parse")
        let mappedSourceSelection = requestedSourceSelection ?? currentState.storageRange(forDisplayRange: textView.selectedRange())
        let selectionTableContext = MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: mappedSourceSelection
        )
        let tableContext: MarkdownTableEditContext?
        if let requestedTableRange {
            if selectionTableContext?.tableRange == requestedTableRange {
                tableContext = selectionTableContext
            } else {
                let contextProbeLocation = min(
                    max(requestedTableRange.location + 1, requestedTableRange.location),
                    max(requestedTableRange.location, NSMaxRange(requestedTableRange))
                )
                let contextProbe = NSRange(location: contextProbeLocation, length: 0)
                let context = MarkdownTableEditingRules.context(
                    in: parsed.document,
                    selectedRange: contextProbe
                )
                tableContext = context?.tableRange == requestedTableRange ? context : nil
            }
        } else {
            tableContext = selectionTableContext ?? lastPublishedTableSelection?.context
        }
        guard let tableContext,
              let tableNode = tableNode(matching: tableContext.tableRange, in: parsed.markup),
              let tokenIndex = tableNode.tokenIndex else {
            logActivationPhases(outcome: "missingTable", sourceSelection: mappedSourceSelection, parsed: parsed)
            return false
        }
        markPhase("tableContext")

        let cellRange = tableCellRange(
            for: tableContext,
            sourceSelection: mappedSourceSelection,
            sourceText: sourceText,
            parsed: parsed
        ) ?? tableContext.tableRange
        setWYSIWYGInteractionState(
            .editing(.tableCellEditing(tableRange: tableContext.tableRange, cellRange: cellRange)),
            reason: .keyboardInput,
            displaySelection: textView.selectedRange(),
            sourceSelection: mappedSourceSelection
        )

        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: mappedSourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        nextActiveTokens.insert(tokenIndex)
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        markPhase("activeTokens")
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens
        )
        markPhase("plan")
        logKeyboardNavigationVisibilityProbe(
            stage: "tableCellSourceReveal.plan",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: mappedSourceSelection,
            force: diagnosticsActive
        )
        if currentState.storage == sourceText,
           currentState.display == textView.string,
           currentState.sourceRevealTokenIndices == plan.sourceRevealTokenIndices,
           currentState.sourceRevealRanges == plan.sourceRevealRanges,
           currentState.sourcePreviewSuppressedTokenIndices == plan.sourcePreviewSuppressedTokenIndices {
            let scrollBefore = textView.enclosingScrollView?.contentView.bounds.origin
            displayState = displayStateByReplacingPresentationMetadata(
                currentState,
                plan: plan
            )
            activeTokenIndices = nextActiveTokens
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = textView.selectedRange().location
            updateTableSelection(textView: textView)
            markPhase("skipInstalled")
            (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                reason: "tableCellSourceRevealInstalled",
                selection: textView.selectedRange()
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "tableCellSourceReveal.skipInstalled",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: mappedSourceSelection,
                force: true
            )
            logKeyboardScrollProbe(
                outcome: "skipInstalled",
                before: scrollBefore,
                after: textView.enclosingScrollView?.contentView.bounds.origin,
                selection: textView.selectedRange()
            )
            logActivationPhases(
                outcome: "skipInstalled",
                sourceSelection: mappedSourceSelection,
                plan: plan,
                parsed: parsed
            )
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "tableCellSourceReveal.skipInstalledNextRunLoop",
                    textView: textView,
                    selection: textView.selectedRange(),
                    sourceSelection: mappedSourceSelection,
                    force: true
                )
            }
            return true
        }
        if currentState.storage == sourceText,
           currentState.display == textView.string,
           sourceRevealMetadataPatchIsSafe(currentState: currentState, plan: plan, parsed: parsed) {
            let patchedState = displayStateByReplacingPresentationMetadata(
                currentState,
                plan: plan
            )
            let displaySelection = patchedState.displayRange(forStorageRange: mappedSourceSelection)
            let displayLength = (patchedState.display as NSString).length
            let safeSelection = NSRange(
                location: min(displaySelection.location, displayLength),
                length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
            )
            let scrollBefore = textView.enclosingScrollView?.contentView.bounds.origin
            logKeyboardNavigationVisibilityProbe(
                stage: "tableCellSourceReveal.metadataBeforeSet",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: mappedSourceSelection,
                force: true
            )
            isProgrammaticEdit = true
            displayState = patchedState
            activeTokenIndices = nextActiveTokens
            textView.setSelectedRangeIfNeeded(safeSelection)
            isProgrammaticEdit = false
            logKeyboardNavigationVisibilityProbe(
                stage: "tableCellSourceReveal.metadataAfterSet",
                textView: textView,
                selection: safeSelection,
                sourceSelection: mappedSourceSelection,
                force: true
            )
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = safeSelection.location
            updateTableSelection(textView: textView)
            markPhase("metadataPatch")
            (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                reason: "tableCellSourceRevealMetadataPatch",
                selection: safeSelection
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "tableCellSourceReveal.metadataAfterPreserve",
                textView: textView,
                selection: safeSelection,
                sourceSelection: mappedSourceSelection,
                force: true
            )
            logKeyboardScrollProbe(
                outcome: "metadataPatch",
                before: scrollBefore,
                after: textView.enclosingScrollView?.contentView.bounds.origin,
                selection: safeSelection
            )
            logActivationPhases(
                outcome: "metadataPatch",
                sourceSelection: mappedSourceSelection,
                plan: plan,
                parsed: parsed
            )
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "tableCellSourceReveal.metadataNextRunLoop",
                    textView: textView,
                    selection: textView.selectedRange(),
                    sourceSelection: mappedSourceSelection,
                    force: true
                )
            }
            return true
        }
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        markPhase("makeDisplayState")
        let displaySelection = nextState.displayRange(forStorageRange: mappedSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(displaySelection.location, displayLength),
            length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
        )
        let displayTextChanged = textView.string != nextState.display

        let scrollBefore = textView.enclosingScrollView?.contentView.bounds.origin
        (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "tableCellSourceReveal",
            selection: safeSelection
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "tableCellSourceReveal.fullBeforeApply",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: mappedSourceSelection,
            force: true
        )
        isProgrammaticEdit = true
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        activeTokenIndices = nextActiveTokens
        if displayTextChanged {
            AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        }
        markPhase("applyDisplayText")
        logKeyboardNavigationVisibilityProbe(
            stage: "tableCellSourceReveal.fullAfterDisplayText",
            textView: textView,
            selection: safeSelection,
            sourceSelection: mappedSourceSelection,
            force: true
        )
        (textView as? NativeTextView)?.suppressAutoRevealOnce = true
        textView.setSelectedRangeIfNeeded(safeSelection)
        markPhase("setSelectedRange")
        logKeyboardNavigationVisibilityProbe(
            stage: "tableCellSourceReveal.fullAfterSetSelection",
            textView: textView,
            selection: safeSelection,
            sourceSelection: mappedSourceSelection,
            force: true
        )
        isProgrammaticEdit = false
        activeTokenIndices = nextActiveTokens
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = safeSelection.location
        textView.window?.makeFirstResponder(textView)
        let restyleCandidates = tableCellSourceRevealRestyleCandidates(
            previousState: currentState,
            nextState: nextState,
            tableRange: tableContext.tableRange,
            cellRange: cellRange,
            sourceSelection: mappedSourceSelection
        )
        restyleTextView(
            textView,
            paragraphCandidates: restyleCandidates,
            tokens: parsed.tokens,
            document: parsed.document
        )
        markPhase("restyle")
        updateTableSelection(textView: textView)
        scheduleTypingCodeBlockSelectionRefresh(
            textView: textView,
            tokens: parsed.tokens,
            sourceText: sourceText,
            displayText: textView.string,
            delay: 0.18
        )
        markPhase("derivedWork")
        publishRenderedElementBoxesDebug(from: textView, reason: "tableCellSourceEditing")
        logKeyboardScrollProbe(
            outcome: "applied",
            before: scrollBefore,
            after: textView.enclosingScrollView?.contentView.bounds.origin,
            selection: safeSelection
        )
        logActivationPhases(
            outcome: "applied",
            sourceSelection: mappedSourceSelection,
            plan: plan,
            parsed: parsed
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "tableCellSourceReveal.fullAfterDerivedWork",
            textView: textView,
            selection: safeSelection,
            sourceSelection: mappedSourceSelection,
            force: true
        )
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.logKeyboardNavigationVisibilityProbe(
                stage: "tableCellSourceReveal.fullNextRunLoop",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: mappedSourceSelection,
                force: true
            )
        }
        return true
    }

    @discardableResult
    func activateWYSIWYGWholeTableSourceForEditing(
        tableRange requestedTableRange: NSRange? = nil,
        sourceSelection requestedSourceSelection: NSRange? = nil,
        in textView: NSTextView
    ) -> Bool {
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "tableSourceActivation", textView: textView)
        }

        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let sourceText = currentState.storage
        let parsed = parsedDocument(for: sourceText)
        let mappedSourceSelection = requestedSourceSelection ?? currentState.storageRange(forDisplayRange: textView.selectedRange())
        let selectionTableContext = MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: mappedSourceSelection
        )
        let tableContext: MarkdownTableEditContext?
        if let requestedTableRange {
            if selectionTableContext?.tableRange == requestedTableRange {
                tableContext = selectionTableContext
            } else {
                let contextProbeLocation = min(
                    max(requestedTableRange.location + 1, requestedTableRange.location),
                    max(requestedTableRange.location, NSMaxRange(requestedTableRange))
                )
                let contextProbe = NSRange(location: contextProbeLocation, length: 0)
                let context = MarkdownTableEditingRules.context(
                    in: parsed.document,
                    selectedRange: contextProbe
                )
                tableContext = context?.tableRange == requestedTableRange ? context : nil
            }
        } else {
            tableContext = selectionTableContext ?? lastPublishedTableSelection?.context
        }
        guard let tableContext,
              let tableNode = tableNode(matching: tableContext.tableRange, in: parsed.markup),
              let tokenIndex = tableNode.tokenIndex else {
            return false
        }
        setWYSIWYGInteractionState(
            .editing(.wholeTableSourceEditing(tableRange: tableContext.tableRange)),
            reason: .wholeTableSourceCommand,
            displaySelection: textView.selectedRange(),
            sourceSelection: mappedSourceSelection
        )

        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: mappedSourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        nextActiveTokens.insert(tokenIndex)
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)

        let explicitSourceRevealTokens: Set<Int> = [tokenIndex]
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            explicitSourceRevealTokenIndices: explicitSourceRevealTokens,
            forcedSourcePreviewSuppressedTokenIndices: explicitSourceRevealTokens
        )
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let sourceSelection = tableSourceSelection(
            mappedSourceSelection,
            tableRange: tableContext.tableRange
        )
        let displaySelection = nextState.displayRange(forStorageRange: sourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(displaySelection.location, displayLength),
            length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
        )

        isProgrammaticEdit = true
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        activeTokenIndices = nextActiveTokens
        AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        (textView as? NativeTextView)?.suppressAutoRevealOnce = true
        textView.setSelectedRangeIfNeeded(safeSelection)
        isProgrammaticEdit = false

        textView.window?.makeFirstResponder(textView)
        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: (textView.string as NSString).length)],
            tokens: parsed.tokens,
            document: parsed.document
        )
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = textView.selectedRange().location
        updateTableSelection(textView: textView)
        updateCodeBlockSelection(textView: textView, tokens: parsed.tokens)
        return true
    }

    private func tableNode(matching range: NSRange, in markup: MarkdownMarkupNode) -> MarkdownMarkupNode? {
        markup.descendants(includingSelf: true).first { node in
            guard case .table = node.kind else { return false }
            return node.range == range
        }
    }

    private func tableSourceSelection(_ sourceSelection: NSRange, tableRange: NSRange) -> NSRange {
        if sourceSelection.length > 0,
           NSIntersectionRange(sourceSelection, tableRange).length > 0 {
            return sourceSelection
        }
        if sourceSelection.location >= tableRange.location,
           sourceSelection.location <= NSMaxRange(tableRange) {
            return sourceSelection
        }
        return NSRange(location: tableRange.location, length: 0)
    }

    @discardableResult
    func activateWYSIWYGCodeBlockForEditing(
        displayRange: NSRange,
        in textView: NSTextView
    ) -> Bool {
        activateWYSIWYGSourceBlockForEditing(displayRange: displayRange, in: textView)
    }

    @discardableResult
    func activateWYSIWYGSourceBlockForEditing(
        displayRange: NSRange,
        sourceSelection requestedSourceSelection: NSRange? = nil,
        in textView: NSTextView
    ) -> Bool {
        let activationStart = CFAbsoluteTimeGetCurrent()
        let initialScroll = textView.enclosingScrollView?.contentView.bounds.origin
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let sourceText = currentState.storage
        let parsed = parsedDocument(for: sourceText)
        var sourceSelection = requestedSourceSelection
            ?? currentState.storageRange(forDisplayRange: displayRange)
        let sourceRevealNode = sourceRevealNode(
            containingDisplayLocation: displayRange.location,
            displayState: currentState,
            markup: parsed.markup
        )
        if requestedSourceSelection == nil,
           sourceSelection.length == 0,
           let sourceRevealNode,
           let nodeDisplayRange = currentState.mergedDisplayRange(intersectingStorageRange: sourceRevealNode.range),
           displayRange.location >= NSMaxRange(nodeDisplayRange) {
            sourceSelection = sourceRevealEndSelection(for: sourceRevealNode)
        }
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        if let tokenIndex = sourceRevealNode?.tokenIndex {
            nextActiveTokens.insert(tokenIndex)
        }
        if let sourceRevealNode {
            setWYSIWYGInteractionState(
                .editing(.nonTableEditing(targetRange: sourceRevealNode.range)),
                reason: .sourceBlockActivation,
                displaySelection: displayRange,
                sourceSelection: sourceSelection
            )
        }

        let activationPlan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            explicitSourceRevealTokenIndices: sourceRevealNode?.tokenIndex.map { Set([$0]) } ?? []
        )
        let sourceRevealNodeSummary = sourceRevealNode.map { node -> String in
            let token = node.tokenIndex.map(String.init) ?? "nil"
            let contentRange = node.contentRange.map { "\($0.location),\($0.length)" } ?? "nil"
            let nodeDisplayRange = currentState.mergedDisplayRange(intersectingStorageRange: node.range)
                .map { "\($0.location),\($0.length)" } ?? "nil"
            return "kind=\(node.kind), token=\(token), range=\(node.range.location),\(node.range.length), content=\(contentRange), display=\(nodeDisplayRange)"
        } ?? "nil"
        markdownEditorLogger.debug(
            "Activate WYSIWYG source block requested. displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), activeTokens=\(nextActiveTokens.count, privacy: .public), visibleTokens=\(activationPlan.activeTokenIndices.count, privacy: .public), currentVisibleTokens=\(currentState.activeTokenIndices.count, privacy: .public), initialScrollY=\(initialScroll?.y ?? .nan, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public), \(self.wysiwygDebugFields(sourceSelection: sourceSelection, parsed: parsed, plan: activationPlan, entryOrigin: .explicitCommand), privacy: .public)"
        )
        markdownEditorLogger.debug(
            "Activate WYSIWYG source block target. node=\(sourceRevealNodeSummary, privacy: .public), layout=\((textView as? NativeTextView)?.pointerLayoutDebugSnapshot(reason: "sourceBlockActivation.request", ranges: [("clickDisplayRange", displayRange)]) ?? "nativeTextView=nil", privacy: .public)"
        )
        guard !activationPlan.sourceRevealTokenIndices.isEmpty || !activationPlan.sourceRevealRanges.isEmpty,
              currentState.activeTokenIndices != activationPlan.activeTokenIndices
                || currentState.sourceRevealTokenIndices != activationPlan.sourceRevealTokenIndices
                || currentState.sourceRevealRanges != activationPlan.sourceRevealRanges
                || currentState.sourcePreviewSuppressedTokenIndices != activationPlan.sourcePreviewSuppressedTokenIndices else {
            markdownEditorLogger.debug("Activate WYSIWYG source block rejected before refresh")
            return false
        }

        activeTokenIndices = nextActiveTokens
        let refreshStart = CFAbsoluteTimeGetCurrent()
        guard refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            textView,
            sourceText: sourceText,
            sourceSelection: sourceSelection,
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            entryOrigin: .explicitCommand,
            sourceRevealAnchorRange: sourceRevealNode?.range,
            flushPointerLayoutAfterRestore: false
        ) else {
            markdownEditorLogger.debug(
                "Activate WYSIWYG source block refresh skipped. elapsedMS=\((CFAbsoluteTimeGetCurrent() - activationStart) * 1_000, privacy: .public), scrollY=\(textView.enclosingScrollView?.contentView.bounds.origin.y ?? .nan, privacy: .public)"
            )
            return false
        }
        markdownEditorLogger.debug(
            "Activate WYSIWYG source block refresh done. refreshMS=\((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000, privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public)), scrollY=\(textView.enclosingScrollView?.contentView.bounds.origin.y ?? .nan, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public)"
        )
        if let nativeTextView = textView as? NativeTextView {
            markdownEditorLogger.debug(
                "Activate WYSIWYG source block layout after refresh. \(nativeTextView.pointerLayoutDebugSnapshot(reason: "sourceBlockActivation.afterRefresh", ranges: [("selectedAfterRefresh", textView.selectedRange())]), privacy: .public)"
            )
        }

        let finishActivation = {
            let finishStart = CFAbsoluteTimeGetCurrent()
            let beforeFinishScroll = textView.enclosingScrollView?.contentView.bounds.origin
            let restyleCandidates = self.sourceBlockActivationRestyleCandidates(
                for: sourceRevealNode,
                selection: textView.selectedRange(),
                textView: textView
            )
            textView.window?.makeFirstResponder(textView)
            self.restyleTextView(
                textView,
                paragraphCandidates: restyleCandidates,
                tokens: parsed.tokens,
                document: parsed.document
            )
            self.previousActiveTokenIndices = self.activeTokenIndices
            self.previousCaretLocation = textView.selectedRange().location
            self.updateCodeBlockSelection(textView: textView, tokens: parsed.tokens)
            markdownEditorLogger.debug(
                "Activate WYSIWYG source block finish done. finishMS=\((CFAbsoluteTimeGetCurrent() - finishStart) * 1_000, privacy: .public), beforeScrollY=\(beforeFinishScroll?.y ?? .nan, privacy: .public), afterScrollY=\(textView.enclosingScrollView?.contentView.bounds.origin.y ?? .nan, privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public))"
            )
            if let nativeTextView = textView as? NativeTextView {
                markdownEditorLogger.debug(
                    "Activate WYSIWYG source block layout after finish. \(nativeTextView.pointerLayoutDebugSnapshot(reason: "sourceBlockActivation.afterFinish", ranges: [("selectedAfterFinish", textView.selectedRange())]), privacy: .public)"
                )
            }
        }
        if let nativeTextView = textView as? NativeTextView {
            let activationAnchorDisplayRange = sourceRevealNode
                .flatMap { self.displayState?.mergedDisplayRange(intersectingStorageRange: $0.range) }
                ?? textView.selectedRange()
            let maxAnchorDelta = max(textView.visibleRect.height * 3, 2_400)
            nativeTextView.preservePointerScrollDuringMutation(
                reason: "sourceBlockActivationRestyle",
                anchorBeforeRange: activationAnchorDisplayRange,
                anchorAfterRange: { activationAnchorDisplayRange },
                maxAnchorDelta: maxAnchorDelta,
                finishActivation
            )
        } else {
            finishActivation()
        }
        markdownEditorLogger.debug(
            "Activate WYSIWYG source block complete. totalMS=\((CFAbsoluteTimeGetCurrent() - activationStart) * 1_000, privacy: .public), initialScrollY=\(initialScroll?.y ?? .nan, privacy: .public), finalScrollY=\(textView.enclosingScrollView?.contentView.bounds.origin.y ?? .nan, privacy: .public)"
        )
        if let nativeTextView = textView as? NativeTextView {
            markdownEditorLogger.debug(
                "Activate WYSIWYG source block layout complete. \(nativeTextView.pointerLayoutDebugSnapshot(reason: "sourceBlockActivation.complete", ranges: [("selectedComplete", textView.selectedRange())]), privacy: .public)"
            )
        }
        return true
    }

    private func sourceBlockActivationRestyleCandidates(
        for sourceRevealNode: MarkdownMarkupNode?,
        selection: NSRange,
        textView: NSTextView
    ) -> [NSRange] {
        let nsDisplay = textView.string as NSString
        guard nsDisplay.length > 0 else { return [] }

        var candidates: [NSRange] = []
        if let activatedDisplayRange = sourceRevealNode.flatMap({
            displayState?.mergedDisplayRange(intersectingStorageRange: $0.range)
        }) {
            candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: activatedDisplayRange))
        }
        candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: selection))

        var seen: Set<String> = []
        return candidates.filter { range in
            let clipped = NSIntersectionRange(range, NSRange(location: 0, length: nsDisplay.length))
            guard clipped.length > 0 || nsDisplay.length == 0 else { return false }
            let key = "\(clipped.location):\(clipped.length)"
            guard !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    private func sourceRevealNode(
        containingDisplayLocation displayLocation: Int,
        displayState: MarkdownDisplayState,
        markup: MarkdownMarkupNode
    ) -> MarkdownMarkupNode? {
        markup.descendants(includingSelf: true)
            .filter { node in
                guard node.isSourceRevealWhenActive,
                      node.tokenIndex != nil,
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                    return false
                }
                return displayLocation >= displayRange.location
                    && displayLocation <= NSMaxRange(displayRange)
            }
            .min { $0.range.length < $1.range.length }
    }

    private func sourceRevealEndSelection(for node: MarkdownMarkupNode) -> NSRange {
        if node.isSourceRevealInlineWhenActive,
           let contentRange = node.contentRange {
            return NSRange(location: NSMaxRange(contentRange), length: 0)
        }

        return NSRange(location: NSMaxRange(node.range), length: 0)
    }

    func displayRangeTouchesActiveSourceReveal(
        _ displayRange: NSRange,
        displayState currentDisplayState: MarkdownDisplayState? = nil
    ) -> Bool {
        guard let currentDisplayState = currentDisplayState ?? displayState,
              currentDisplayState.mode == .wysiwyg else {
            return false
        }
        let activeTokens = currentDisplayState.activeTokenIndices
            .union(currentDisplayState.sourceRevealTokenIndices)
            .union(activeTokenIndices)
        guard !activeTokens.isEmpty else { return false }

        let parsed = parsedDocument(for: currentDisplayState.storage)
        return parsed.markup.descendants(includingSelf: true).contains { node in
            guard node.isSourceRevealWhenActive,
                  let tokenIndex = node.tokenIndex,
                  activeTokens.contains(tokenIndex),
                  let nodeDisplayRange = currentDisplayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                return false
            }

            if displayRange.length == 0 {
                return displayRange.location >= nodeDisplayRange.location
                    && displayRange.location <= NSMaxRange(nodeDisplayRange)
            }

            return NSIntersectionRange(displayRange, nodeDisplayRange).length > 0
        }
    }

    func displayRangeTouchesVisibleSourceRevealText(
        _ displayRange: NSRange,
        displayText: String
    ) -> Bool {
        let nsDisplay = displayText as NSString
        guard nsDisplay.length > 0 else { return false }
        let location = min(max(0, displayRange.location), max(0, nsDisplay.length - 1))
        let paragraphRange = safeParagraphRange(
            in: nsDisplay,
            for: NSRange(location: location, length: min(displayRange.length, max(0, nsDisplay.length - location)))
        ) ?? NSRange(location: location, length: 0)
        let paragraph = nsDisplay.substring(with: paragraphRange)
        let trimmedLine = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedLine.hasPrefix(">") {
            return true
        }
        if paragraph.contains("```") {
            return true
        }

        let prefix = nsDisplay.substring(to: location)
        let suffix = nsDisplay.substring(from: location)
        let openingFenceCount = prefix.components(separatedBy: "```").count - 1
        return !openingFenceCount.isMultiple(of: 2) && suffix.contains("```")
    }

    func shouldPreserveTouchedSourceReveal(
        for displayRange: NSRange,
        displayText: String,
        displayState currentDisplayState: MarkdownDisplayState? = nil
    ) -> Bool {
        displayRangeTouchesActiveSourceReveal(displayRange, displayState: currentDisplayState)
            || displayRangeTouchesSourceRevealRange(displayRange, displayState: currentDisplayState)
            || displayRangeTouchesVisibleSourceRevealText(displayRange, displayText: displayText)
    }

    private func displayRangeTouchesSourceRevealRange(
        _ displayRange: NSRange,
        displayState currentDisplayState: MarkdownDisplayState? = nil
    ) -> Bool {
        guard let currentDisplayState = currentDisplayState ?? displayState,
              currentDisplayState.mode == .wysiwyg,
              !currentDisplayState.sourceRevealRanges.isEmpty else {
            return false
        }
        let sourceRange = currentDisplayState.storageRange(forDisplayRange: displayRange)
        guard sourceRange.location != NSNotFound else { return false }
        return currentDisplayState.sourceRevealRanges.contains { revealRange in
            guard revealRange.location != NSNotFound else { return false }
            if sourceRange.length > 0 {
                return NSIntersectionRange(sourceRange, revealRange).length > 0
            }
            return sourceRange.location >= revealRange.location
                && sourceRange.location <= NSMaxRange(revealRange)
        }
    }

    func synchronizeVisibleSourceRevealTextIfNeeded(
        _ textView: NSTextView,
        touchedDisplayRange: NSRange
    ) {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display != textView.string,
              displayRangeTouchesVisibleSourceRevealText(touchedDisplayRange, displayText: textView.string) else {
            return
        }

        let sourceText = textView.string
        let nsSource = sourceText as NSString
        let sourceLocation = min(max(touchedDisplayRange.location, 0), nsSource.length)
        let sourceRange = NSRange(
            location: sourceLocation,
            length: min(max(touchedDisplayRange.length, 0), max(0, nsSource.length - sourceLocation))
        )
        let parsed = parsedDocument(for: sourceText)
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceRange,
            markup: parsed.markup,
            in: nsSource
        )
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  node.isSourceRevealWhenActive,
                  sourceEdit(sourceRange, touches: node.range) else {
                continue
            }
            nextActiveTokens.insert(tokenIndex)
        }
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        transitionWYSIWYGInteractionState(
            sourceText: sourceText,
            displaySelection: textView.selectedRange(),
            sourceSelection: sourceRange,
            parsed: parsed,
            reason: .textDidChange,
            entryOrigin: selectionEntryOrigin
        )
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens
        )
        guard !plan.sourceRevealTokenIndices.isEmpty || !plan.sourceRevealRanges.isEmpty else { return }

        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        activeTokenIndices = nextActiveTokens
        syncEditorSession(
            storageText: nextState.storage,
            displayState: nextState,
            displaySelection: textView.selectedRange()
        )
    }

    func applyWYSIWYGStorageEdit(
        _ edit: MarkdownTextEdit,
        to textView: NSTextView,
        checksShouldChange: Bool = true,
        actionName: String? = nil,
        reassertSelectionAsync: Bool = false,
        preservesTouchedSourceReveal: Bool = false,
        forcedSourceRevealTokenIndices: Set<Int> = [],
        suppressesForcedSourceRevealPreview: Bool = false,
        suppressesTransientTypingReveal: Bool = false,
        inputTraceID: Int? = nil
    ) -> Bool {
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "wysiwygStorageEdit", textView: textView)
        }

        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let storageDiagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        let shouldTraceWYSIWYGStorageEdit = suppressesTransientTypingReveal
            || storageDiagnosticsActive
            || inputTraceID != nil
        var prepareTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
        func markPreparePhase(_ name: String) {
            guard shouldTraceWYSIWYGStorageEdit else { return }
            prepareTimer.mark(name)
        }

        guard let nextStorage = EditorOperation(edit).applied(to: currentState.storage) else {
            return false
        }
        markPreparePhase("applyTextEdit")
        let nextParsed = parsedDocument(for: nextStorage)
        markPreparePhase("parse")
        let nextStorageLength = (nextStorage as NSString).length
        let safeSourceSelection = NSRange(
            location: min(edit.selectedRange.location, nextStorageLength),
            length: min(edit.selectedRange.length, max(0, nextStorageLength - min(edit.selectedRange.location, nextStorageLength)))
        )
        transitionWYSIWYGInteractionState(
            sourceText: nextStorage,
            displaySelection: textView.selectedRange(),
            sourceSelection: safeSourceSelection,
            parsed: nextParsed,
            reason: suppressesTransientTypingReveal ? .keyboardInput : .textDidChange,
            entryOrigin: selectionEntryOrigin
        )
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: safeSourceSelection,
            markup: nextParsed.markup,
            in: nextStorage as NSString
        )
        if preservesTouchedSourceReveal {
            let preservedSourceRevealTokens = preservedWYSIWYGSourceRevealTokenIndices(
                currentState: currentState,
                edit: edit,
                nextMarkup: nextParsed.markup
            )
            nextActiveTokens.formUnion(preservedSourceRevealTokens)
        }
        let sourceRevealActiveTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: nextParsed.markup)
        nextActiveTokens.formUnion(sourceRevealActiveTokens)
        var explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        let effectiveForcedSourceRevealTokenIndices = remappedForcedWYSIWYGSourceRevealTokenIndices(
            forcedSourceRevealTokenIndices,
            currentState: currentState,
            nextParsed: nextParsed
        )
        explicitSourceRevealTokens.formUnion(effectiveForcedSourceRevealTokenIndices)
        forceWYSIWYGInteractionStateForSourceRevealTokens(
            effectiveForcedSourceRevealTokenIndices,
            parsed: nextParsed,
            reason: .explicitCommand,
            displaySelection: textView.selectedRange(),
            sourceSelection: safeSourceSelection
        )
        let forcedSuppressedTokens = suppressesForcedSourceRevealPreview
            ? effectiveForcedSourceRevealTokenIndices
            : []
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: nextParsed,
            activeTokenIndices: nextActiveTokens,
            explicitSourceRevealTokenIndices: explicitSourceRevealTokens,
            forcedSourcePreviewSuppressedTokenIndices: forcedSuppressedTokens
        )
        let sourceRevealRanges = plan.sourceRevealRanges
        markPreparePhase("activeTokens")
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: nextParsed.document,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        markPreparePhase("makeDisplayState")
        if editorSession.state.sourceText != currentState.storage {
            _ = installPrecomputedEditorPresentationState(
                storageText: currentState.storage,
                parsedDocument: parsedDocument(for: currentState.storage).document,
                displayState: currentState,
                selectedStorageRange: storageSelectionRange(forDisplaySelection: textView.selectedRange()),
                activeTokenIndices: activeTokenIndices
            )
            markPreparePhase("sessionCurrentState")
        }
        let transaction = editorSession.applyPrecomputedTextEdit(
            edit,
            parsedDocument: nextParsed.document,
            displayState: nextState,
            activeTokenIndices: nextActiveTokens,
            source: .programmatic
        )
        markPreparePhase("sessionPrecomputedEdit")
        let displaySelection = nextState.displayRange(forStorageRange: safeSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let selectionLocation = min(displaySelection.location, displayLength)
        let safeSelection = NSRange(
            location: selectionLocation,
            length: min(displaySelection.length, max(0, displayLength - selectionLocation))
        )
        markPreparePhase("selectionMapping")
        if shouldTraceWYSIWYGStorageEdit,
           prepareTimer.shouldLog(diagnosticsActive: storageDiagnosticsActive, thresholdMS: 8) {
            markdownEditorLogger.debug(
                "WYSIWYG storage edit prepare phases. traceID=\(traceLabel, privacy: .public), active=\(storageDiagnosticsActive, privacy: .public), totalMS=\(prepareTimer.totalMS, privacy: .public), phases=\(prepareTimer.phaseSummary(), privacy: .public), replacementLength=\((edit.replacement as NSString).length, privacy: .public), editRange=(\(edit.range.location, privacy: .public), \(edit.range.length, privacy: .public)), nextLength=\((nextState.storage as NSString).length, privacy: .public), sourceVisibleTokens=\(plan.activeTokenIndices.count, privacy: .public), explicitSourceRevealTokens=\(plan.sourceRevealTokenIndices.count, privacy: .public), previewSuppressedTokens=\(plan.sourcePreviewSuppressedTokenIndices.count, privacy: .public), \(self.wysiwygDebugFields(sourceSelection: safeSourceSelection, parsed: nextParsed, plan: plan), privacy: .public)"
            )
        }
        let fullDisplayRange = NSRange(location: 0, length: (textView.string as NSString).length)
        let preMutationDisplaySelection = textView.selectedRange()
        let preMutationVisibleDisplayRange = (textView as? NativeTextView)?.layoutBridge?
            .visibleDisplayRange(in: textView.visibleRect)
        let shouldRevealAfterStorageEdit = shouldScheduleWYSIWYGStorageEditReveal(
            suppressesTransientTypingReveal: suppressesTransientTypingReveal,
            preMutationDisplaySelection: preMutationDisplaySelection,
            preMutationVisibleDisplayRange: preMutationVisibleDisplayRange
        )

        let shouldTraceWYSIWYGStorageEditApply = suppressesTransientTypingReveal
            || storageDiagnosticsActive
            || inputTraceID != nil
        let applyDisplayEdit = {
            var applyTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
            let diagnosticsActive = storageDiagnosticsActive
            var didApplyDisplayText = false
            var selectionSetResult: SelectionSetResult?
            var paragraphCandidateCount = 0
            var shouldChangeAllowed: Bool?
            func markApplyPhase(_ name: String) {
                guard shouldTraceWYSIWYGStorageEditApply else { return }
                applyTimer.mark(name)
            }
            defer {
                if shouldTraceWYSIWYGStorageEditApply,
                   applyTimer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 8) {
                    let selected = textView.selectedRange()
                    markdownEditorLogger.debug(
                        "WYSIWYG storage edit apply phases. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), totalMS=\(applyTimer.totalMS, privacy: .public), phases=\(applyTimer.phaseSummary(), privacy: .public), didApplyDisplayText=\(didApplyDisplayText, privacy: .public), selectionResult=\(String(describing: selectionSetResult), privacy: .public), shouldChangeAllowed=\(String(describing: shouldChangeAllowed), privacy: .public), paragraphs=\(paragraphCandidateCount, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public), selection=(\(selected.location, privacy: .public), \(selected.length, privacy: .public)), \(self.wysiwygDebugFields(sourceSelection: safeSourceSelection, parsed: nextParsed, plan: plan), privacy: .public)"
                    )
                }
            }

            self.isProgrammaticEdit = true
            defer { self.isProgrammaticEdit = false }

            if checksShouldChange {
                let allowed = textView.shouldChangeText(in: fullDisplayRange, replacementString: nextState.display)
                shouldChangeAllowed = allowed
                markApplyPhase("shouldChangeText")
                guard allowed else { return true }
            }

            self.displayState = nextState
            markApplyPhase("displayStateAssign")
            _ = self.installPrecomputedEditorPresentationState(
                storageText: nextState.storage,
                parsedDocument: nextParsed.document,
                displayState: nextState,
                selectedStorageRange: safeSourceSelection,
                activeTokenIndices: nextActiveTokens
            )
            markApplyPhase("sessionPresentationUpdate")
            self.wikiLinkMetadata = nextState.wikiLinkMetadata
            self.lastSyncedText = nextState.storage
            self.text = nextState.storage
            self.activeTokenIndices = nextActiveTokens
            didApplyDisplayText = AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
            markApplyPhase("applyDisplayText")
            selectionSetResult = textView.setSelectedRangeIfNeeded(safeSelection)
            markApplyPhase("setSelectedRange")
            textView.didChangeText()
            markApplyPhase("didChangeText")
            let paragraphCandidates = self.restyleParagraphCandidates(
                for: transaction,
                displayText: nextState.display,
                fallbackSelection: safeSelection
            )
            paragraphCandidateCount = paragraphCandidates.count
            self.restyleTextView(
                textView,
                paragraphCandidates: paragraphCandidates,
                tokens: nextParsed.tokens,
                document: nextParsed.document
            )
            markApplyPhase("restyle")
            self.previousActiveTokenIndices = self.activeTokenIndices
            if let actionName {
                textView.undoManager?.setActionName(actionName)
            }
            markApplyPhase("undoActionName")
            if shouldRevealAfterStorageEdit {
                (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygStorageEdit")
            } else {
                markdownEditorLogger.debug(
                    "WYSIWYG storage edit reveal skipped. reason=tableCellOffscreenBeforeMutation, traceID=\(traceLabel, privacy: .public), preSelection=(\(preMutationDisplaySelection.location, privacy: .public), \(preMutationDisplaySelection.length, privacy: .public)), visibleRange=\(preMutationVisibleDisplayRange.map { "\($0.location),\($0.length)" } ?? "nil", privacy: .public), \(self.wysiwygDebugFields(sourceSelection: safeSourceSelection, parsed: nextParsed, plan: plan), privacy: .public)"
                )
            }
            markApplyPhase("revealSchedule")
            if reassertSelectionAsync {
                let expectedDisplay = nextState.display
                DispatchQueue.main.async { [weak textView] in
                    guard let textView,
                          textView.string == expectedDisplay,
                          !textView.hasMarkedText(),
                          textView.selectedRange() != safeSelection else {
                        return
                    }
                    textView.setSelectedRangeIfNeeded(safeSelection)
                    (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygStorageEdit-reassertSelection")
                }
            }
            return true
        }

        if suppressesTransientTypingReveal,
           let nativeTextView = textView as? NativeTextView {
            return nativeTextView.preserveTypingScrollDuringMutation(
                reason: "wysiwygStorageEdit",
                applyDisplayEdit
            )
        }
        return applyDisplayEdit()
    }

    func shouldScheduleWYSIWYGStorageEditReveal(
        suppressesTransientTypingReveal: Bool,
        preMutationDisplaySelection: NSRange,
        preMutationVisibleDisplayRange: NSRange?
    ) -> Bool {
        guard suppressesTransientTypingReveal,
              case .editing(.tableCellEditing) = wysiwygInteractionState else {
            return true
        }
        guard let visibleRange = preMutationVisibleDisplayRange,
              visibleRange.location != NSNotFound,
              visibleRange.length > 0,
              preMutationDisplaySelection.location != NSNotFound else {
            return true
        }
        let caretLocation = preMutationDisplaySelection.length == 0
            ? preMutationDisplaySelection.location
            : NSMaxRange(preMutationDisplaySelection)
        return caretLocation >= visibleRange.location
            && caretLocation <= NSMaxRange(visibleRange)
    }

    private func preservedWYSIWYGSourceRevealTokenIndices(
        currentState: MarkdownDisplayState,
        edit: MarkdownTextEdit,
        nextMarkup: MarkdownMarkupNode
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg else { return [] }

        let currentParsed = parsedDocument(for: currentState.storage)
        let nextSourceRevealTokens = Set(
            nextMarkup.descendants(includingSelf: true).compactMap { nextNode in
                nextNode.isSourceRevealWhenActive ? nextNode.tokenIndex : nil
            }
        )
        var preserved: Set<Int> = []
        for node in currentParsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  node.isSourceRevealWhenActive,
                  sourceEdit(edit.range, touches: node.range),
                  nextSourceRevealTokens.contains(tokenIndex) else {
                continue
            }
            preserved.insert(tokenIndex)
        }
        return preserved
    }

    private func remappedForcedWYSIWYGSourceRevealTokenIndices(
        _ tokenIndices: Set<Int>,
        currentState: MarkdownDisplayState,
        nextParsed: ParsedDocument
    ) -> Set<Int> {
        guard !tokenIndices.isEmpty else { return [] }

        var result = tokenIndices
        let currentParsed = parsedDocument(for: currentState.storage)
        let currentNodes = currentParsed.markup.descendants(includingSelf: true).filter { node in
            guard let tokenIndex = node.tokenIndex else { return false }
            return tokenIndices.contains(tokenIndex)
        }
        guard !currentNodes.isEmpty else { return result }

        for currentNode in currentNodes {
            for nextNode in nextParsed.markup.descendants(includingSelf: true) {
                guard let nextTokenIndex = nextNode.tokenIndex,
                      forcedSourceRevealKindMatches(currentNode.kind, nextNode.kind),
                      sourceRange(nextNode.range, preservesStartOf: currentNode.range) else {
                    continue
                }
                result.insert(nextTokenIndex)
            }
        }
        return result
    }

    private func forcedSourceRevealKindMatches(
        _ current: MarkdownMarkupKind,
        _ next: MarkdownMarkupKind
    ) -> Bool {
        switch (current, next) {
        case (.table, .table):
            return true
        default:
            return current == next && current.isSourceRevealWhenActive && next.isSourceRevealWhenActive
        }
    }

    private func sourceRange(_ range: NSRange, preservesStartOf previousRange: NSRange) -> Bool {
        range.location == previousRange.location
            && NSIntersectionRange(range, previousRange).length > 0
    }

    func sourceEdit(_ editRange: NSRange, touches nodeRange: NSRange) -> Bool {
        if editRange.length == 0 {
            return editRange.location >= nodeRange.location
                && editRange.location <= NSMaxRange(nodeRange)
        }
        if NSIntersectionRange(editRange, nodeRange).length > 0 {
            return true
        }
        return editRange.location == NSMaxRange(nodeRange)
    }

    func parsedDocument(for text: String) -> ParsedDocument {
        if editorSession.state.sourceText == text {
            return MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        }

        return MarkdownDocumentQuery.snapshot(
            for: text,
            configuration: configuration.coreConfiguration
        )
    }

    func paragraphRanges(
        in text: NSString,
        intersecting editedRange: NSRange
    ) -> [NSRange] {
        guard text.length > 0 else { return [] }
        guard editedRange.location != NSNotFound else { return [] }

        var start = editedRange.location
        let end = min(NSMaxRange(editedRange), text.length)
        if start >= text.length {
            start = max(0, text.length - 1)
        }
        if end <= start {
            return safeParagraphRange(in: text, for: NSRange(location: start, length: 0)).map { [$0] } ?? []
        }

        var ranges: [NSRange] = []
        var cursor = start
        while cursor < end {
            guard let paragraph = safeParagraphRange(in: text, for: NSRange(location: cursor, length: 0)) else {
                break
            }
            ranges.append(paragraph)
            let next = NSMaxRange(paragraph)
            if next <= cursor { break }
            cursor = next
        }
        return ranges
    }

    func safeParagraphRange(in text: NSString, for range: NSRange) -> NSRange? {
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0 else {
            return nil
        }
        guard text.length > 0 else {
            return NSRange(location: 0, length: 0)
        }

        let lowerBound = min(range.location, text.length)
        let requestedUpperBound = range.length > Int.max - range.location
            ? text.length
            : range.location + range.length
        let upperBound = min(max(requestedUpperBound, lowerBound), text.length)
        if lowerBound == text.length {
            return text.paragraphRange(for: NSRange(location: text.length - 1, length: 1))
        }
        return text.paragraphRange(for: NSRange(location: lowerBound, length: upperBound - lowerBound))
    }

    func tokenRestyleParagraphs(
        in text: NSString,
        tokens: [MarkdownToken],
        currentActiveTokenIndices: Set<Int>,
        previousActiveTokenIndices: Set<Int>
    ) -> [NSRange] {
        var paragraphs: [NSRange] = []
        let indicesToStyle = currentActiveTokenIndices.union(previousActiveTokenIndices)

        for idx in indicesToStyle where idx >= 0 && idx < tokens.count {
            let token = tokens[idx]
            if let paragraph = safeParagraphRange(in: text, for: token.range) {
                paragraphs.append(paragraph)
            }

            if token.kind.isFencedCodeBlock || token.kind == .blockLatex {
                for markerRange in token.markerRanges {
                    if let paragraph = safeParagraphRange(in: text, for: markerRange) {
                        paragraphs.append(paragraph)
                    }
                }
            }
        }

        return paragraphs
    }

    func restyleParagraphs(_ paragraphs: [NSRange], in textView: NSTextView) {
        let sourceText = styleSourceText(for: textView.string)
        let parsed = parsedDocument(for: sourceText)
        let tokens = parsed.tokens
        let nsText = sourceText as NSString
        activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelectionRange(forDisplaySelection: textView.selectedRange()),
            markup: parsed.markup,
            in: nsText
        )
        removeWYSIWYGAtomActiveTokens(from: &activeTokenIndices, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &activeTokenIndices,
            displaySelection: textView.selectedRange(),
            markup: parsed.markup
        )
        restyleTextView(
            textView,
            paragraphCandidates: paragraphs,
            tokens: tokens,
            document: parsed.document
        )
    }

    func applyInlineReplacement(_ request: InlineReplacementRequest, to textView: NSTextView) {
        lastAppliedInlineReplacementID = request.id

        let currentText = textView.string as NSString
        let range = request.selection.displayRange
        guard range.location != NSNotFound,
              range.location + range.length <= currentText.length else {
            return
        }

        if configuration.editingMode == .wysiwyg,
           applyWYSIWYGInlineReplacement(request, displayRange: range, to: textView) {
            return
        }

        let undoActionName = request.isImageEmbedMode ? "Insert Image Embed" : "Insert Link"
        textView.breakUndoCoalescing()
        let storageText = displayState?.storage ?? styleSourceText(for: textView.string)
        let storageRange = request.selection.storageRange
            ?? displayState?.storageRange(forDisplayRange: range)
            ?? range
        let selectedStorageRange = NSRange(
            location: storageRange.location + (request.storageFragment as NSString).length,
            length: 0
        )
        let result = dispatchEditorTextEdit(
            MarkdownTextEdit(
                range: storageRange,
                replacement: request.storageFragment,
                selectedRange: selectedStorageRange
            ),
            source: .programmatic,
            storageText: storageText,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        applyEditorSessionResult(result, to: textView, reason: "inlineReplacement")
        textView.undoManager?.setActionName(undoActionName)
        textView.breakUndoCoalescing()

        if let bottomTextView = textView as? NativeTextView {
            bottomTextView.suppressAutoRevealOnce = true
        }
        textView.window?.makeFirstResponder(textView)
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "inlineReplacement")
    }

    private func applyWYSIWYGInlineReplacement(
        _ request: InlineReplacementRequest,
        displayRange: NSRange,
        to textView: NSTextView
    ) -> Bool {
        guard let currentState = displayState, currentState.mode == .wysiwyg else {
            return false
        }

        let storageRange = currentState.storageRange(forDisplayRange: displayRange)
        return applyWYSIWYGStorageEdit(
            MarkdownTextEdit(
                range: storageRange,
                replacement: request.storageFragment,
                selectedRange: NSRange(
                    location: storageRange.location + (request.storageFragment as NSString).length,
                    length: 0
                )
            ),
            to: textView,
            actionName: request.isImageEmbedMode ? "Insert Image Embed" : "Insert Link",
            reassertSelectionAsync: true
        )
    }
}
