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

        if textView.string != displayText {
            textView.string = displayText
        }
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
        textStorage.beginEditing()
        if fullRange.length > 0 {
            textStorage.removeAttribute(.link, range: fullRange)
            textStorage.setAttributes(baseAttrs, range: fullRange)
        }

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
        for (range, attrs) in ranges {
            let safeRange = NSIntersectionRange(range, fullRange)
            guard safeRange.length > 0 else { continue }
            for (key, value) in attrs {
                textStorage.addAttribute(key, value: value, range: safeRange)
            }
        }
        textStorage.endEditing()

        textView.typingAttributes = TextStylingService.makeBaseTypingAttributes(
            font: baseFont,
            paragraphStyle: paragraph,
            theme: configuration.theme
        )

        if let tlm = textView.textLayoutManager {
            if invalidateLayout {
                tlm.invalidateLayout(for: tlm.documentRange)
            }
            tlm.ensureLayout(for: tlm.documentRange)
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
            activeTokenIndices: displayState?.activeTokenIndices ?? []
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
                    previousState: displayState
                )
            }
            return MarkdownDisplayService.makeDisplayState(
                from: displayText,
                mode: .wysiwyg
            )
        }

        let storageState = WikiLinkService.makeStorageState(
            from: displayText,
            existingMetadata: wikiLinkMetadata,
            textStorage: textStorage
        )
        return MarkdownDisplayService.makeDisplayState(
            from: storageState.storage,
            mode: .source
        )
    }

    func styleSourceText(for displayText: String) -> String {
        guard configuration.editingMode == .wysiwyg,
              let displayState else {
            return displayText
        }
        return displayState.storage
    }

    func activeDisplayStateForStyling() -> MarkdownDisplayState? {
        guard configuration.editingMode == .wysiwyg else { return nil }
        return displayState
    }

    func storageSelectionRange(forDisplaySelection selection: NSRange) -> NSRange {
        guard configuration.editingMode == .wysiwyg,
              let displayState else {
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
            && displaySelection.location < NSMaxRange(displayRange)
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
        guard displayState?.activeTokenIndices != sourceVisibleTokens else { return false }

        let nextState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: .wysiwyg,
            activeTokenIndices: sourceVisibleTokens
        )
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
        if textView.string != nextState.display {
            textView.string = nextState.display
        }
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
        let sourceSelection = currentState.storageRange(forDisplayRange: displayRange)
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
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

        let nextStorage = (currentState.storage as NSString).replacingCharacters(
            in: edit.range,
            with: edit.replacement
        )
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
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: nextParsed.markup)
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: nextActiveTokens,
            markup: nextParsed.markup
        )
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: nextStorage,
            mode: .wysiwyg,
            activeTokenIndices: sourceVisibleTokens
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
        textView.textStorage?.replaceCharacters(in: fullDisplayRange, with: nextState.display)
        textView.setSelectedRange(safeSelection)
        textView.didChangeText()
        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: displayLength)],
            tokens: nextParsed.tokens,
            document: nextParsed.document
        )
        previousActiveTokenIndices = activeTokenIndices
        if let actionName {
            textView.undoManager?.setActionName(actionName)
        }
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
        if cachedParsedText == text, let cachedParsedDocument {
            return cachedParsedDocument
        }

        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens
        let markup = document.markup
        var codeTokens: [MarkdownToken] = []
        var latexTokens: [MarkdownToken] = []
        var blockLatexTokens: [MarkdownToken] = []
        var mermaidTokens: [MarkdownToken] = []
        var wikiLinkTokens: [MarkdownToken] = []
        var imageEmbedTokens: [MarkdownToken] = []
        var markdownImageTokens: [MarkdownToken] = []

        codeTokens.reserveCapacity(tokens.count / 2)
        latexTokens.reserveCapacity(tokens.count / 4)
        blockLatexTokens.reserveCapacity(tokens.count / 4)
        mermaidTokens.reserveCapacity(tokens.count / 8)
        wikiLinkTokens.reserveCapacity(tokens.count / 4)

        for token in tokens {
            switch token.kind {
            case .codeBlock, .inlineCode:
                codeTokens.append(token)
            case .mermaidBlock:
                codeTokens.append(token)
                mermaidTokens.append(token)
            case .inlineLatex:
                latexTokens.append(token)
            case .blockLatex:
                blockLatexTokens.append(token)
            case .wikiLink:
                wikiLinkTokens.append(token)
            case .imageEmbed:
                imageEmbedTokens.append(token)
            case .image:
                markdownImageTokens.append(token)
            default:
                break
            }
        }

        let parsed = ParsedDocument(
            document: document,
            tokens: tokens,
            markup: markup,
            codeTokens: codeTokens,
            latexTokens: latexTokens,
            blockLatexTokens: blockLatexTokens,
            mermaidTokens: mermaidTokens,
            wikiLinkTokens: wikiLinkTokens,
            imageEmbedTokens: imageEmbedTokens,
            markdownImageTokens: markdownImageTokens
        )
        cachedParsedText = text
        cachedParsedDocument = parsed
        return parsed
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

        let replacementDisplay: String
        let linkID: String?
        if request.isImageEmbedMode {
            replacementDisplay = request.storageFragment
            linkID = nil
        } else {
            let replacementInfo = WikiLinkService.displayFragmentAndID(from: request.storageFragment)
            replacementDisplay = replacementInfo.display
            linkID = replacementInfo.id
        }

        let undoActionName = request.isImageEmbedMode ? "Insert Image Embed" : "Insert Link"
        textView.breakUndoCoalescing()

        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        guard textView.shouldChangeText(in: range, replacementString: replacementDisplay) else {
            return
        }

        textView.textStorage?.replaceCharacters(in: range, with: replacementDisplay)

        if let linkID, !linkID.isEmpty {
            let contentLength = max(0, (replacementDisplay as NSString).length - 4)
            if contentLength > 0 {
                let contentRange = NSRange(location: range.location + 2, length: contentLength)
                textView.textStorage?.addAttribute(.wikiLinkID, value: linkID, range: contentRange)
            }
        }

        textView.didChangeText()
        textView.undoManager?.setActionName(undoActionName)
        textView.breakUndoCoalescing()

        let caretRange = WikiLinkService.caretRangeAfterReplacing(
            displayRange: range,
            with: request.storageFragment
        )
        let documentLength = (textView.string as NSString).length
        let clampedCaret = NSRange(location: min(max(caretRange.location, 0), documentLength), length: 0)

        if let bottomTextView = textView as? NativeTextView {
            bottomTextView.suppressAutoRevealOnce = true
        }
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(clampedCaret)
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

        let replacementDisplay = MarkdownDisplayService.makeDisplayState(
            from: request.storageFragment,
            mode: .wysiwyg
        ).display
        guard textView.shouldChangeText(in: displayRange, replacementString: replacementDisplay) else {
            return true
        }

        let storageRange = currentState.storageRange(forDisplayRange: displayRange)
        let nextStorage = (currentState.storage as NSString).replacingCharacters(
            in: storageRange,
            with: request.storageFragment
        )
        let nextState = makeDisplayState(fromStorageText: nextStorage)
        let insertedStorageRange = NSRange(
            location: storageRange.location,
            length: (request.storageFragment as NSString).length
        )
        let insertedDisplayRange = nextState.mergedDisplayRange(intersectingStorageRange: insertedStorageRange)
            ?? NSRange(location: displayRange.location, length: (replacementDisplay as NSString).length)
        let caretLocation = min(NSMaxRange(insertedDisplayRange), (nextState.display as NSString).length)

        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        displayState = nextState
        wikiLinkMetadata = nextState.wikiLinkMetadata
        lastSyncedText = nextState.storage
        text = nextState.storage

        textView.textStorage?.replaceCharacters(
            in: NSRange(location: 0, length: currentTextLength(textView)),
            with: nextState.display
        )
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: caretLocation, length: 0))
        let parsed = parsedDocument(for: nextState.storage)
        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: (nextState.display as NSString).length)],
            tokens: parsed.tokens,
            document: parsed.document
        )
        textView.undoManager?.setActionName(request.isImageEmbedMode ? "Insert Image Embed" : "Insert Link")
        textView.breakUndoCoalescing()
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygInlineReplacement")
        return true
    }

    private func currentTextLength(_ textView: NSTextView) -> Int {
        (textView.string as NSString).length
    }
}
