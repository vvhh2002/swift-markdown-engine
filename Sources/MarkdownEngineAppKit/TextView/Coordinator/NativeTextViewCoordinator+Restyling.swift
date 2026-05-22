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

extension NativeTextViewCoordinator {
    /// Atomically rebuilds the text view's contents + base attributes + Markdown styling from a storage-form `text`; caller handles scroll/overscroll and code-block selection refresh.
    func rebuildTextStorageAndStyle(
        _ textView: NSTextView,
        from text: String,
        invalidateLayout: Bool = false
    ) {
        let displayState = makeDisplayState(fromStorageText: text)
        self.displayState = displayState
        let displayText = displayState.display
        wikiLinkMetadata = displayState.wikiLinkMetadata
        syncEditorSession(
            storageText: text,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )

        AppKitRenderAdapter.applyDisplayText(displayText, to: textView)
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

        let ranges = MarkdownStyler.styleAttributes(
            text: displayText,
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            caretLocation: caretLocation,
            activeTokenIndices: activeTokenIndices,
            precomputedTokens: tokens,
            precomputedDocument: parsed.document,
            displayState: activeDisplayStateForStyling(),
            configuration: configuration
        )
        AppKitRenderAdapter.apply(
            styledRanges: ranges,
            to: textStorage,
            targetRanges: [fullRange],
            baseAttributes: baseAttrs,
            layoutBridge: layoutBridge
        )

        textView.typingAttributes = TextStylingService.makeBaseTypingAttributes(
            font: baseFont,
            paragraphStyle: paragraph,
            theme: configuration.theme
        )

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
        publishRenderedElementBoxesDebug(from: textView, reason: "rebuild")
    }

    func restyleTextView(
        _ textView: NSTextView,
        paragraphCandidates: [NSRange],
        tokens: [MarkdownToken]? = nil,
        document: MarkdownParsedDocument? = nil
    ) {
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
        publishRenderedElementBoxesDebug(from: textView, reason: "restyle")
    }

    func makeDisplayState(fromStorageText storageText: String) -> MarkdownDisplayState {
        MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: configuration.editingMode,
            activeTokenIndices: displayState?.activeTokenIndices ?? [],
            sourceRevealTokenIndices: displayState?.sourceRevealTokenIndices ?? [],
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
    }

    func makeStorageState(
        fromDisplayText displayText: String,
        textStorage: NSTextStorage?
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

        if let displayState,
           displayState.mode == .source,
           displayState.containsSourcePreviews {
            return MarkdownDisplayService.makeStorageState(
                from: displayText,
                previousState: displayState,
                configuration: configuration.coreConfiguration,
                emojiResolver: configuration.services.emoji
            )
        }

        let storageState = WikiLinkService.makeStorageState(
            from: displayText,
            existingMetadata: wikiLinkMetadata,
            textStorage: textStorage
        )
        return MarkdownDisplayService.makeDisplayState(
            from: storageState.storage,
            mode: .source,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
    }

    func styleSourceText(for displayText: String) -> String {
        guard let displayState else { return displayText }
        if configuration.editingMode == .wysiwyg {
            return displayState.storage
        }
        if displayState.containsSourcePreviews,
           displayState.display == displayText {
            return displayState.storage
        }
        return displayText
    }

    func activeDisplayStateForStyling() -> MarkdownDisplayState? {
        guard let displayState else { return nil }
        if configuration.editingMode == .wysiwyg || displayState.containsSourcePreviews {
            return displayState
        }
        return nil
    }

    func storageSelectionRange(forDisplaySelection selection: NSRange) -> NSRange {
        guard let displayState,
              configuration.editingMode == .wysiwyg || displayState.containsSourcePreviews else {
            return selection
        }
        return displayState.storageRange(forDisplayRange: selection)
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
            return NSIntersectionRange(displaySelection, displayRange).length > 0
        }

        let wasAlreadyVisible = displayState.activeTokenIndices.contains(tokenIndex)
        if wasAlreadyVisible {
            return displaySelection.location >= displayRange.location
                && displaySelection.location <= NSMaxRange(displayRange)
        }

        if node.isSourceRevealInlineWhenActive {
            return displaySelection.location >= displayRange.location
                && displaySelection.location <= NSMaxRange(displayRange)
        }

        return displaySelection.location >= displayRange.location
            && displaySelection.location <= NSMaxRange(displayRange)
    }

    func activeWYSIWYGSourceVisibleTokenIndices(
        from activeTokens: Set<Int>,
        markup: MarkdownMarkupNode
    ) -> Set<Int> {
        guard configuration.editingMode == .wysiwyg else { return [] }
        var visible: Set<Int> = []
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  activeTokens.contains(tokenIndex) else {
                continue
            }
            guard node.isSourceRevealWhenActive else {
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
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  previous.contains(tokenIndex),
                  activeTokens.contains(tokenIndex) else {
                continue
            }
            visible.insert(tokenIndex)
        }
        return visible
    }

    func refreshWYSIWYGDisplayStateForActiveSourceBlocks(
        _ textView: NSTextView,
        sourceText: String,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        activeTokenIndices: Set<Int>
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg else { return false }
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: activeTokenIndices,
            markup: parsed.markup
        )
        let explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
            from: activeTokenIndices,
            markup: parsed.markup
        )

        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: sourceVisibleTokens,
            sourceRevealTokenIndices: explicitSourceRevealTokens,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        guard displayState?.activeTokenIndices != sourceVisibleTokens
                || displayState?.sourceRevealTokenIndices != explicitSourceRevealTokens
                || displayState?.display != nextState.display
                || textView.string != nextState.display else {
            return false
        }
        let adjustedSourceSelection = normalizedWYSIWYGSourceRevealSelection(
            sourceSelection,
            markup: parsed.markup,
            activeTokenIndices: sourceVisibleTokens
        )
        let containsFence = nextState.display.contains("```")
        let displaySelection = nextState.displayRange(forStorageRange: adjustedSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let safeSelection = NSRange(
            location: min(displaySelection.location, displayLength),
            length: min(displaySelection.length, max(0, displayLength - min(displaySelection.location, displayLength)))
        )
        markdownEditorLogger.debug(
            "WYSIWYG source block refresh applying. visibleTokens=\(sourceVisibleTokens.count, privacy: .public), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), adjustedSourceSelection=(\(adjustedSourceSelection.location, privacy: .public), \(adjustedSourceSelection.length, privacy: .public)), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), safeSelection=(\(safeSelection.location, privacy: .public), \(safeSelection.length, privacy: .public)), displayLength=\(displayLength, privacy: .public), containsFence=\(containsFence, privacy: .public)"
        )

        isProgrammaticEdit = true
        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        textView.setSelectedRange(safeSelection)
        isProgrammaticEdit = false
        markdownEditorLogger.debug(
            "WYSIWYG source block refresh complete. textViewLength=\((textView.string as NSString).length, privacy: .public), textViewContainsFence=\(textView.string.contains("```"), privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public))"
        )
        return true
    }

    private func normalizedWYSIWYGSourceRevealSelection(
        _ sourceSelection: NSRange,
        markup: MarkdownMarkupNode,
        activeTokenIndices: Set<Int>
    ) -> NSRange {
        guard configuration.editingMode == .wysiwyg else { return sourceSelection }

        let matchingNodes = markup.descendants(includingSelf: true).filter { node in
            guard let tokenIndex = node.tokenIndex,
                  activeTokenIndices.contains(tokenIndex),
                  node.isSourceRevealWhenActive else {
                return false
            }

            if sourceSelection.length > 0 {
                return NSIntersectionRange(sourceSelection, node.range).length > 0
            }

            return sourceSelection.location >= node.range.location
                && sourceSelection.location <= NSMaxRange(node.range)
        }

        guard let node = matchingNodes.min(by: { $0.range.length < $1.range.length }) else {
            return sourceSelection
        }

        let isBoundarySelection = sourceSelection.location <= node.range.location
            || sourceSelection.location >= NSMaxRange(node.range)
        guard sourceSelection.length > 0 || isBoundarySelection else {
            return sourceSelection
        }

        guard node.isSourceRevealInlineWhenActive || sourceRevealSelectionUsesContentRange(node.kind) else {
            return sourceSelection
        }

        if sourceSelection.length == 0,
           sourceSelection.location >= NSMaxRange(node.range) {
            return NSRange(location: NSMaxRange(node.range), length: 0)
        }

        return NSRange(
            location: preferredSourceRevealCaretLocation(in: node, fallback: sourceSelection.location),
            length: 0
        )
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
    func activateWYSIWYGTableSourceForEditing(in textView: NSTextView) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let sourceText = currentState.storage
        let parsed = parsedDocument(for: sourceText)
        let mappedSourceSelection = currentState.storageRange(forDisplayRange: textView.selectedRange())
        let tableContext = MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: mappedSourceSelection
        ) ?? lastPublishedTableSelection?.context
        guard let tableContext,
              let tableNode = tableNode(matching: tableContext.tableRange, in: parsed.markup),
              let tokenIndex = tableNode.tokenIndex else {
            return false
        }

        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: mappedSourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        nextActiveTokens.insert(tokenIndex)
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)

        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: parsed.markup
        )
        let explicitSourceRevealTokens: Set<Int> = [tokenIndex]
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: sourceVisibleTokens,
            sourceRevealTokenIndices: explicitSourceRevealTokens,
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
        textView.setSelectedRange(safeSelection)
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
        in textView: NSTextView
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let sourceText = currentState.storage
        let parsed = parsedDocument(for: sourceText)
        var sourceSelection = currentState.storageRange(forDisplayRange: displayRange)
        let sourceRevealNode = sourceRevealNode(
            containingDisplayLocation: displayRange.location,
            displayState: currentState,
            markup: parsed.markup
        )
        if sourceSelection.length == 0,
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
        if let tokenIndex = sourceRevealNode?.tokenIndex {
            nextActiveTokens.insert(tokenIndex)
        }
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)

        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: parsed.markup
        )
        markdownEditorLogger.debug(
            "Activate WYSIWYG source block requested. displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), activeTokens=\(nextActiveTokens.count, privacy: .public), visibleTokens=\(sourceVisibleTokens.count, privacy: .public), currentVisibleTokens=\(currentState.activeTokenIndices.count, privacy: .public)"
        )
        guard !sourceVisibleTokens.isEmpty,
              currentState.activeTokenIndices != sourceVisibleTokens else {
            markdownEditorLogger.debug("Activate WYSIWYG source block rejected before refresh")
            return false
        }

        activeTokenIndices = nextActiveTokens
        guard refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            textView,
            sourceText: sourceText,
            sourceSelection: sourceSelection,
            parsed: parsed,
            activeTokenIndices: nextActiveTokens
        ) else {
            return false
        }

        textView.window?.makeFirstResponder(textView)
        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: (textView.string as NSString).length)],
            tokens: parsed.tokens,
            document: parsed.document
        )
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = textView.selectedRange().location
        updateCodeBlockSelection(textView: textView, tokens: parsed.tokens)
        return true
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

    func applyWYSIWYGStorageEdit(
        _ edit: MarkdownTextEdit,
        to textView: NSTextView,
        checksShouldChange: Bool = true,
        actionName: String? = nil,
        reassertSelectionAsync: Bool = false
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let transaction = dispatchEditorTextEdit(
            edit,
            source: .programmatic,
            storageText: currentState.storage,
            displayState: currentState,
            displaySelection: textView.selectedRange()
        )
        let nextStorage = transaction.state.sourceText
        let nextParsed = parsedDocument(for: nextStorage)
        let nextStorageLength = (nextStorage as NSString).length
        let safeSourceSelection = NSRange(
            location: min(edit.selectedRange.location, nextStorageLength),
            length: min(edit.selectedRange.length, max(0, nextStorageLength - min(edit.selectedRange.location, nextStorageLength)))
        )
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: safeSourceSelection,
            markup: nextParsed.markup,
            in: nextStorage as NSString
        )
        let sourceRevealActiveTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: nextParsed.markup)
        nextActiveTokens.formUnion(sourceRevealActiveTokens)
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        let explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: nextStorage,
            mode: .wysiwyg,
            activeTokenIndices: sourceVisibleTokens,
            sourceRevealTokenIndices: explicitSourceRevealTokens,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let displaySelection = nextState.displayRange(forStorageRange: safeSourceSelection)
        let displayLength = (nextState.display as NSString).length
        let selectionLocation = min(displaySelection.location, displayLength)
        let safeSelection = NSRange(
            location: selectionLocation,
            length: min(displaySelection.length, max(0, displayLength - selectionLocation))
        )
        let fullDisplayRange = NSRange(location: 0, length: (textView.string as NSString).length)

        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        if checksShouldChange,
           !textView.shouldChangeText(in: fullDisplayRange, replacementString: nextState.display) {
            return true
        }

        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        text = nextState.storage
        activeTokenIndices = nextActiveTokens
        AppKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
        textView.setSelectedRange(safeSelection)
        textView.didChangeText()
        restyleTextView(
            textView,
            paragraphCandidates: restyleParagraphCandidates(
                for: transaction,
                displayText: nextState.display,
                fallbackSelection: safeSelection
            ),
            tokens: nextParsed.tokens,
            document: nextParsed.document
        )
        previousActiveTokenIndices = activeTokenIndices
        if let actionName {
            textView.undoManager?.setActionName(actionName)
        }
        syncEditorSession(
            storageText: nextState.storage,
            displayState: nextState,
            displaySelection: safeSelection
        )
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygStorageEdit")
        if reassertSelectionAsync {
            let expectedDisplay = nextState.display
            DispatchQueue.main.async { [weak textView] in
                guard let textView,
                      textView.string == expectedDisplay else {
                    return
                }
                textView.setSelectedRange(safeSelection)
                (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygStorageEdit-reassertSelection")
            }
        }
        return true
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
