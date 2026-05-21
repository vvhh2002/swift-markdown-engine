//
//  NativeTextViewCoordinator+TextDelegate.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  The hot NSTextViewDelegate path: keystroke handling, selection-change
//  reaction, link-click forwarding, and the typing-attributes shim that
//  prevents AppKit from leaking heading paragraphStyle into the trailing
//  extra-line fragment. Restyle scoping (which paragraphs to re-tokenize on
//  each event) lives here too — it sets up the inputs that
//  `+Restyling.swift` then consumes.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {

    /// Force base typingAttributes on every change so AppKit's auto-inheritance
    /// can't bleed a heading paragraphStyle into the trailing extra-line
    /// fragment's metrics.
    public func textView(
        _ textView: NSTextView,
        shouldChangeTypingAttributes oldTypingAttributes: [String: Any],
        toAttributes newTypingAttributes: [NSAttributedString.Key: Any]
    ) -> [NSAttributedString.Key: Any] {
        let (baseFont, baseParagraphStyle) = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            configuration: configuration
        )
        var result = newTypingAttributes
        result[.paragraphStyle] = baseParagraphStyle
        result[.font] = baseFont
        result[.foregroundColor] = configuration.theme.bodyText
        return result
    }

    public func textDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView else { return }
        let wtActive = isWritingToolsActive
        if configuration.editingMode == .wysiwyg,
           tv.string.contains("```") || displayState?.display.contains("```") == true {
            markdownEditorLogger.debug(
                "textDidChange entered. programmatic=\(self.isProgrammaticEdit, privacy: .public), textViewContainsFence=\(tv.string.contains("```"), privacy: .public), stateContainsFence=\((self.displayState?.display.contains("```") ?? false), privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public)"
            )
        }
        if wtActive, wtDetectedMode == .unknown {
            let firstEditLen = tv.textStorage?.editedRange.length ?? 0
            if let sel = wtInitialSelectionRange, sel.length > 0 {
                let threshold = max(10, Int(Double(sel.length) * 0.6))
                wtDetectedMode = firstEditLen >= threshold ? .rewrite : .proofread
            } else {
                wtDetectedMode = .rewrite
            }
        }
        if wtActive && wtDetectedMode == .proofread { return }


        let rawSelRange = tv.selectedRange()
        let fullLength = (tv.string as NSString).length
        invalidateSelectionDerivedWork()
        guard !tv.hasMarkedText() else { return }
        let safeLocation = min(rawSelRange.location, fullLength)
        let safeSelRange = NSRange(location: safeLocation, length: 0)
        previousCaretLocation = safeSelRange.location
        let editActiveTokenIndices = pendingPreEditActiveTokenIndices
        let preEditActiveTokenIndices = editActiveTokenIndices ?? previousActiveTokenIndices
        pendingPreEditActiveTokenIndices = nil
        if !wtActive {
            var storageState = makeStorageState(
                fromDisplayText: tv.string,
                textStorage: tv.textStorage
            )
            if configuration.editingMode == .wysiwyg {
                let parsedStorageState = parsedDocument(for: storageState.storage)
                let sourceSelection = storageState.storageRange(forDisplayRange: safeSelRange)
                var retainedActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                    selectionRange: sourceSelection,
                    markup: parsedStorageState.markup,
                    in: storageState.storage as NSString
                )
                retainedActiveTokens.formUnion(storageState.activeTokenIndices)
                if let editActiveTokenIndices {
                    retainedActiveTokens.formUnion(editActiveTokenIndices)
                }
                removeWYSIWYGAtomActiveTokens(from: &retainedActiveTokens, markup: parsedStorageState.markup)
                let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                    from: retainedActiveTokens,
                    markup: parsedStorageState.markup
                )
                if !sourceVisibleTokens.isEmpty,
                   storageState.activeTokenIndices != sourceVisibleTokens {
                    storageState = MarkdownDisplayService.makeDisplayState(
                        from: storageState.storage,
                        mode: .wysiwyg,
                        activeTokenIndices: sourceVisibleTokens,
                        configuration: configuration.coreConfiguration,
                        emojiResolver: configuration.services.emoji
                    )
                }
            }
            self.displayState = storageState
            self.wikiLinkMetadata = storageState.wikiLinkMetadata
            syncEditorSession(
                storageText: storageState.storage,
                displayState: storageState,
                displaySelection: tv.selectedRange()
            )
            if storageState.storage != self.lastSyncedText {
                DispatchQueue.main.async {
                    self.lastSyncedText = storageState.storage
                    self.text = storageState.storage
                }
            }
            if configuration.editingMode == .wysiwyg,
               tv.string != storageState.display {
                let selection = tv.selectedRange()
                let displayLength = (storageState.display as NSString).length
                markdownEditorLogger.debug(
                    "textDidChange normalizing WYSIWYG display. textViewContainsFence=\(tv.string.contains("```"), privacy: .public), storageStateContainsFence=\(storageState.display.contains("```"), privacy: .public), selected=(\(selection.location, privacy: .public), \(selection.length, privacy: .public))"
                )
                isProgrammaticEdit = true
                AppKitRenderAdapter.applyDisplayText(storageState.display, to: tv)
                tv.setSelectedRange(NSRange(
                    location: min(selection.location, displayLength),
                    length: 0
                ))
                isProgrammaticEdit = false
            }
        }

        let fullText = tv.string as NSString
        let currentSelectionRange = NSRange(
            location: min(tv.selectedRange().location, fullText.length),
            length: 0
        )
        previousCaretLocation = currentSelectionRange.location
        let paragraphRange = safeParagraphRange(in: fullText, for: currentSelectionRange)
            ?? NSRange(location: 0, length: fullText.length)
        let documentLength = fullText.length
        let nextLocation = min(documentLength, NSMaxRange(paragraphRange))
        let previousParagraph = paragraphRange.location > 0
            ? safeParagraphRange(in: fullText, for: NSRange(location: max(0, paragraphRange.location - 1), length: 0))
                ?? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: NSNotFound, length: 0)
        let nextParagraph = nextLocation < documentLength
            ? safeParagraphRange(in: fullText, for: NSRange(location: nextLocation, length: 0))
                ?? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: NSNotFound, length: 0)
        let editedRange = pendingEditedRange ?? tv.textStorage?.editedRange ?? currentSelectionRange
        pendingEditedRange = nil
        let wtEditedFallback: NSRange? = {
            guard wtActive, let sel = wtInitialSelectionRange else { return nil }
            let docLength = fullText.length
            let loc = min(sel.location, docLength)
            let len = min(sel.length, docLength - loc)
            return NSRange(location: loc, length: len)
        }()
        let safeEditedRange: NSRange = {
            if let wtRange = wtEditedFallback { return wtRange }
            return editedRange.location == NSNotFound ? currentSelectionRange : editedRange
        }()
        let editedParagraphs = paragraphRanges(in: fullText, intersecting: safeEditedRange)
        let paragraphCandidates: [NSRange] = [
            previousParagraph,
            paragraphRange,
            nextParagraph
        ] + editedParagraphs

        let sourceText = styleSourceText(for: tv.string)
        let sourceNSString = sourceText as NSString
        let sourceSelectionRange = storageSelectionRange(forDisplaySelection: currentSelectionRange)
        let backtickCount = sourceText.components(separatedBy: "```").count - 1
        let codeBlockStructureChanged = backtickCount != previousBacktickCount
        previousBacktickCount = backtickCount

        let parsed = parsedDocument(for: sourceText)
        let tokens = parsed.tokens
        let codeTokens = parsed.codeTokens
        let latexTokens = parsed.latexTokens
        let blockLatexTokens = parsed.blockLatexTokens
        let shouldUseScopedWYSIWYGRestyling = configuration.editingMode == .wysiwyg

        activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelectionRange,
            markup: parsed.markup,
            in: sourceNSString
        )
        if configuration.editingMode == .wysiwyg {
            removeWYSIWYGAtomActiveTokens(from: &activeTokenIndices, markup: parsed.markup)
            restoreWYSIWYGSourceRevealActiveTokens(
                from: &activeTokenIndices,
                displaySelection: currentSelectionRange,
                markup: parsed.markup
            )
        } else {
            filterImageEmbedActiveTokens(parsed: parsed, text: fullText, selectionLocation: currentSelectionRange.location)
        }
        updateAutocorrectSettings(
            tv,
            caretLocation: sourceSelectionRange.location,
            codeTokens: codeTokens,
            latexTokens: latexTokens,
            allTokens: tokens
        )
        if refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            tv,
            sourceText: sourceText,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        ) {
            restyleTextView(
                tv,
                paragraphCandidates: [NSRange(location: 0, length: (tv.string as NSString).length)],
                tokens: tokens,
                document: parsed.document
            )
            updateCodeBlockSelection(textView: tv, tokens: tokens)
            previousActiveTokenIndices = activeTokenIndices
            (tv as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange-sourceBlockRefresh")
            return
        }

        var effectiveParagraphCandidates = paragraphCandidates
        if codeBlockStructureChanged {
            effectiveParagraphCandidates = [NSRange(location: 0, length: fullText.length)]
        }
        // Always restyle paragraphs containing rendered block tokens to avoid stale raw text.
        let activeDisplayState = configuration.editingMode == .wysiwyg ? displayState : nil
        let renderedParagraphs = (latexTokens + blockLatexTokens + parsed.mermaidTokens + parsed.imageEmbedTokens + parsed.markdownImageTokens).compactMap {
            if let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: $0.range) {
                return safeParagraphRange(in: fullText, for: displayRange)
            }
            guard configuration.editingMode != .wysiwyg else { return nil }
            return safeParagraphRange(in: fullText, for: $0.range)
        }.filter { paragraph in
            !shouldUseScopedWYSIWYGRestyling
                || paragraphCandidates.contains { NSIntersectionRange($0, paragraph).length > 0 }
        }
        effectiveParagraphCandidates.append(contentsOf: renderedParagraphs)
        if configuration.editingMode == .wysiwyg {
            if !shouldUseScopedWYSIWYGRestyling {
                effectiveParagraphCandidates.append(NSRange(location: 0, length: fullText.length))
            }
        } else {
            effectiveParagraphCandidates.append(contentsOf: tokenRestyleParagraphs(
                in: fullText,
                tokens: tokens,
                currentActiveTokenIndices: activeTokenIndices,
                previousActiveTokenIndices: preEditActiveTokenIndices
            ))
        }

        restyleTextView(
            tv,
            paragraphCandidates: effectiveParagraphCandidates,
            tokens: tokens,
            document: parsed.document
        )
        updateCodeBlockSelection(textView: tv, tokens: tokens)
        if wtActive {
            previousActiveTokenIndices = activeTokenIndices
            return
        }
        if let bottomTextView = tv as? NativeTextView,
           let scrollView = tv.enclosingScrollView {
            bottomTextView.recalcOverscroll(for: scrollView, debugTag: "textDidChange")
            (scrollView as? ClampedScrollView)?.clampToInsets()
            bottomTextView.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange")
        }
        previousActiveTokenIndices = activeTokenIndices
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView else { return }
        if isWritingToolsActive { return }
        let selRange = tv.selectedRange()
        if configuration.editingMode == .wysiwyg,
           tv.string.contains("```") || displayState?.display.contains("```") == true {
            markdownEditorLogger.debug(
                "selection changed. programmatic=\(self.isProgrammaticEdit, privacy: .public), selected=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), textViewContainsFence=\(tv.string.contains("```"), privacy: .public), stateContainsFence=\((self.displayState?.display.contains("```") ?? false), privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public)"
            )
        }
        if isProgrammaticEdit { return }
        if tv.hasMarkedText() {
            previousCaretLocation = min(selRange.location, (tv.string as NSString).length)
            return
        }
        let currentEventType = NSApp.currentEvent?.type
        if normalizeSourcePreviewSelectionIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            return
        }
        // Mouse-/Wake-Fokus auf Link: kein Preview, erst Navigation. Gilt für alle Nicht-Key-Events.
        if configuration.editingMode != .wysiwyg,
           currentEventType != .keyDown,
           selRange.location < (tv.string as NSString).length,
           tv.textStorage?.attribute(.link, at: selRange.location, effectiveRange: nil) != nil {
            isImageEmbedActive = false
            isWikiLinkActive = false
            onInlineSelectionChange?(nil)
            return
        }

        let sourceText = styleSourceText(for: tv.string)
        let sourceNSString = sourceText as NSString
        let sourceSelectionRange = storageSelectionRange(forDisplaySelection: selRange)
        let parsed = parsedDocument(for: sourceText)
        let tokens = parsed.tokens
        let codeTokens = parsed.codeTokens
        let latexTokens = parsed.latexTokens
        let blockLatexTokens = parsed.blockLatexTokens
        let nsText = tv.string as NSString
        let shouldUseScopedWYSIWYGRestyling = configuration.editingMode == .wysiwyg

        let prevActive = activeTokenIndices
        activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelectionRange,
            markup: parsed.markup,
            in: sourceNSString
        )
        if configuration.editingMode == .wysiwyg {
            removeWYSIWYGAtomActiveTokens(from: &activeTokenIndices, markup: parsed.markup)
            restoreWYSIWYGSourceRevealActiveTokens(
                from: &activeTokenIndices,
                displaySelection: selRange,
                markup: parsed.markup
            )
        } else {
            filterImageEmbedActiveTokens(parsed: parsed, text: nsText, selectionLocation: selRange.location)
        }
        updateAutocorrectSettings(
            tv,
            caretLocation: sourceSelectionRange.location,
            codeTokens: codeTokens,
            latexTokens: latexTokens,
            allTokens: tokens
        )
        if refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            tv,
            sourceText: sourceText,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        ) {
            restyleTextView(
                tv,
                paragraphCandidates: [NSRange(location: 0, length: (tv.string as NSString).length)],
                tokens: tokens,
                document: parsed.document
            )
            DispatchQueue.main.async {
                self.isWikiLinkActive = false
                self.isImageEmbedActive = false
                self.onInlineSelectionChange?(nil)
            }
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = tv.selectedRange().location
            scheduleSelectionDerivedWork(
                textView: tv,
                sourceText: sourceText,
                displayState: displayState,
                selection: currentEditorSelectionForDerivedWork(
                    textView: tv,
                    sourceSelection: storageSelectionRange(forDisplaySelection: tv.selectedRange())
                ),
                parsed: parsed,
                activeTokenIndices: activeTokenIndices,
                includeInlineSelection: false,
                imageEmbedPreviewIsAllowed: false,
                refreshCodeBlockSelections: true
            )
            return
        }
        let caretLoc = selRange.location
        let paragraphRange = safeParagraphRange(in: nsText, for: NSRange(location: caretLoc, length: 0))
            ?? NSRange(location: 0, length: nsText.length)

        var paragraphCandidates: [NSRange] = [paragraphRange]
        if paragraphRange.length == 0 && caretLoc > 0 {
            if let previousParagraph = safeParagraphRange(in: nsText, for: NSRange(location: max(0, caretLoc - 1), length: 0)) {
                paragraphCandidates.append(previousParagraph)
            }
        }
        if let prevLoc = previousCaretLocation, prevLoc != caretLoc {
            let safePrev = min(prevLoc, nsText.length)
            if let prevPara = safeParagraphRange(in: nsText, for: NSRange(location: safePrev, length: 0)) {
                paragraphCandidates.append(prevPara)
            }
        }
        // Also restyle paragraphs containing rendered block tokens to refresh rendering.
        let activeDisplayState = configuration.editingMode == .wysiwyg ? displayState : nil
        let renderedParagraphs = (latexTokens + blockLatexTokens + parsed.mermaidTokens + parsed.imageEmbedTokens + parsed.markdownImageTokens).compactMap {
            if let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: $0.range) {
                return safeParagraphRange(in: nsText, for: displayRange)
            }
            guard configuration.editingMode != .wysiwyg else { return nil }
            return safeParagraphRange(in: nsText, for: $0.range)
        }.filter { paragraph in
            !shouldUseScopedWYSIWYGRestyling
                || paragraphCandidates.contains { NSIntersectionRange($0, paragraph).length > 0 }
        }
        paragraphCandidates.append(contentsOf: renderedParagraphs)
        if configuration.editingMode == .wysiwyg {
            if !shouldUseScopedWYSIWYGRestyling {
                paragraphCandidates.append(NSRange(location: 0, length: nsText.length))
            }
        } else {
            paragraphCandidates.append(contentsOf: tokenRestyleParagraphs(
                in: nsText,
                tokens: tokens,
                currentActiveTokenIndices: activeTokenIndices,
                previousActiveTokenIndices: previousActiveTokenIndices
            ))
        }

        let shouldSkipSelectionRestyle = pendingEditedRange != nil
        let tokensChanged = activeTokenIndices != prevActive
        if shouldSkipSelectionRestyle {
            // textDidChange performs the pending restyle for this edit cycle.
        } else if tokensChanged {
            restyleTextView(
                tv,
                paragraphCandidates: paragraphCandidates,
                tokens: tokens,
                document: parsed.document
            )
        }

        if configuration.editingMode == .wysiwyg {
            self.previousActiveTokenIndices = self.activeTokenIndices
            self.previousCaretLocation = caretLoc
            scheduleSelectionDerivedWork(
                textView: tv,
                sourceText: sourceText,
                displayState: displayState,
                selection: currentEditorSelectionForDerivedWork(
                    textView: tv,
                    sourceSelection: sourceSelectionRange
                ),
                parsed: parsed,
                activeTokenIndices: activeTokenIndices,
                includeInlineSelection: false,
                imageEmbedPreviewIsAllowed: false,
                refreshCodeBlockSelections: !shouldSkipSelectionRestyle
            )
            updateTableSelection(textView: tv)
            return
        }

        // Auto-select content when clicking (mouse) into a rendered (previously inactive) latex or image embed
        if selRange.length == 0,
           let eventType = currentEventType,
           eventType == .leftMouseUp || eventType == .leftMouseDown {
            let newlyActive = activeTokenIndices.subtracting(previousActiveTokenIndices)
            for idx in newlyActive {
                let token = tokens[idx]
                guard token.kind == .inlineLatex
                    || token.kind == .blockLatex
                    || token.kind == .mermaidBlock
                    || token.kind == .image
                    || token.kind == .imageEmbed else {
                    continue
                }
                let selectRange = token.contentRange
                if selectRange.length > 0 {
                    tv.setSelectedRange(selectRange)
                    break
                }
            }
        }

        self.previousActiveTokenIndices = self.activeTokenIndices
        self.previousCaretLocation = caretLoc

        // Skip during a pending edit — viewRect is stale until textDidChange's restyle runs; otherwise the overlay flashes to the old Y before settling.
        scheduleSelectionDerivedWork(
            textView: tv,
            sourceText: sourceText,
            displayState: displayState,
            selection: currentEditorSelectionForDerivedWork(
                textView: tv,
                sourceSelection: storageSelectionRange(forDisplaySelection: tv.selectedRange())
            ),
            parsed: parsed,
            activeTokenIndices: activeTokenIndices,
            includeInlineSelection: true,
            imageEmbedPreviewIsAllowed: currentEventType == .keyDown,
            refreshCodeBlockSelections: !shouldSkipSelectionRestyle
        )
        updateTableSelection(textView: tv)
    }

    public func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if isProgrammaticEdit { return true }
        if isWritingToolsActive { return true }
        let currentLen = (textView.string as NSString).length
        guard affectedCharRange.location != NSNotFound,
              affectedCharRange.location >= 0,
              affectedCharRange.length >= 0,
              affectedCharRange.location <= currentLen,
              affectedCharRange.length <= currentLen - affectedCharRange.location else {
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            return false
        }
        pendingEditedRange = NSRange(location: affectedCharRange.location, length: replacementString?.utf16.count ?? 0)
        if textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true {
            pendingPreEditActiveTokenIndices = nil
            return true
        }
        let sourceText = styleSourceText(for: textView.string)
        let parsed = parsedDocument(for: sourceText)
        pendingPreEditActiveTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelectionRange(forDisplaySelection: textView.selectedRange()),
            markup: parsed.markup,
            in: sourceText as NSString
        )
        if configuration.editingMode == .wysiwyg {
            if let edit = wysiwygLineStartBackspaceEdit(
                textView: textView,
                affectedCharRange: affectedCharRange,
                replacementString: replacementString
            ) {
                _ = applyWYSIWYGStorageEdit(
                    edit,
                    to: textView,
                    checksShouldChange: false,
                    reassertSelectionAsync: true
                )
                return false
            }
            let storageRange = storageSelectionRange(forDisplaySelection: affectedCharRange)
            if let edit = MarkdownTypingRules.edit(
                for: sourceText,
                affectedRange: storageRange,
                replacement: replacementString ?? "",
                configuration: configuration.coreConfiguration,
                horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView)
            ) {
                _ = applyWYSIWYGStorageEdit(
                    edit,
                    to: textView,
                    checksShouldChange: false,
                    reassertSelectionAsync: true
                )
                return false
            }
            applyNativeTextEdit(
                textView: textView,
                affectedDisplayRange: affectedCharRange,
                replacement: replacementString ?? "",
                reason: "typing"
            )
            return false
        }

        if let edit = MarkdownTypingRules.edit(
            for: sourceText,
            affectedRange: affectedCharRange,
            replacement: replacementString ?? "",
            configuration: configuration.coreConfiguration,
            horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView)
        ) {
            _ = applySourceTextEdit(
                edit,
                to: textView,
                checksShouldChange: false
            )
            return false
        }

        // Block LaTeX auto-wrap: insert newlines to keep $$ on its own line
        if MarkdownInputHandler.handleBlockLatexAutoWrap(
            textView: textView,
            affectedCharRange: affectedCharRange,
            replacementString: replacementString,
            blockLatexTokens: parsed.blockLatexTokens
        ) {
            return false
        }

        if MarkdownInputHandler.handleImageEmbedAutoWrap(
            textView: textView,
            affectedCharRange: affectedCharRange,
            replacementString: replacementString,
            imageEmbedTokens: parsed.imageEmbedTokens
        ) {
            return false
        }

        let didHandleListInsertion = !MarkdownInputHandler.handleListInsertion(
            textView: textView,
            affectedCharRange: affectedCharRange,
            replacementString: replacementString
        )
        if didHandleListInsertion {
            return false
        }
        applyNativeTextEdit(
            textView: textView,
            affectedDisplayRange: affectedCharRange,
            replacement: replacementString ?? "",
            reason: "typing"
        )
        return false
    }

    private func wysiwygLineStartBackspaceEdit(
        textView: NSTextView,
        affectedCharRange: NSRange,
        replacementString: String?
    ) -> MarkdownTextEdit? {
        guard (replacementString ?? "").isEmpty,
              affectedCharRange.length == 1 else {
            return nil
        }

        let selection = textView.selectedRange()
        guard selection.length == 0,
              affectedCharRange.location < selection.location,
              selection.location > 0 else {
            return nil
        }

        let displayText = textView.string as NSString
        let previousDisplayRange = NSRange(location: selection.location - 1, length: 1)
        guard NSMaxRange(previousDisplayRange) <= displayText.length,
              displayText.substring(with: previousDisplayRange) == "\n" else {
            return nil
        }

        let storageRange = storageSelectionRange(forDisplaySelection: previousDisplayRange)
        let sourceText = styleSourceText(for: textView.string) as NSString
        guard storageRange.length > 0,
              NSMaxRange(storageRange) <= sourceText.length,
              sourceText.substring(with: storageRange) == "\n" else {
            return nil
        }

        return MarkdownTextEdit(
            range: storageRange,
            replacement: "",
            selectedRange: NSRange(location: storageRange.location, length: 0)
        )
    }

    public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == Selector(("undo:")) {
            return performCoreUndo(in: textView)
        }
        if commandSelector == Selector(("redo:")) {
            return performCoreRedo(in: textView)
        }
        if commandSelector == #selector(NSText.selectAll(_:)) {
            let displayLength = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: 0, length: displayLength))
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            if handleSourcePreviewVerticalMovement(direction: .up, in: textView) {
                return true
            }
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            if handleSourcePreviewVerticalMovement(direction: .down, in: textView) {
                return true
            }
        }
        if commandSelector == #selector(NSResponder.deleteBackward(_:))
            || commandSelector == #selector(NSResponder.deleteForward(_:)) {
            let displayLength = (textView.string as NSString).length
            let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
            if displaySelection.length > 0 {
                if configuration.editingMode == .wysiwyg {
                    let storageSelection: NSRange
                    if displaySelection.location == 0,
                       NSMaxRange(displaySelection) >= displayLength,
                       let storageText = displayState?.storage {
                        storageSelection = NSRange(location: 0, length: (storageText as NSString).length)
                    } else {
                        storageSelection = storageSelectionRange(forDisplaySelection: displaySelection)
                    }
                    return applyWYSIWYGStorageEdit(
                        MarkdownTextEdit(
                            range: storageSelection,
                            replacement: "",
                            selectedRange: NSRange(location: storageSelection.location, length: 0)
                        ),
                        to: textView,
                        checksShouldChange: false,
                        actionName: "Delete Selection"
                    )
                }

                let sourceSelection = storageSelectionRange(forDisplaySelection: displaySelection)
                return applySourceTextEdit(
                    MarkdownTextEdit(
                        range: sourceSelection,
                        replacement: "",
                        selectedRange: NSRange(location: sourceSelection.location, length: 0)
                    ),
                    to: textView,
                    checksShouldChange: false,
                    actionName: "Delete Selection"
                )
            }
        }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            let sourceText = configuration.editingMode == .wysiwyg
                ? displayState?.storage ?? styleSourceText(for: textView.string)
                : styleSourceText(for: textView.string)
            let sourceSelection = storageSelectionRange(forDisplaySelection: textView.selectedRange())
            if let edit = MarkdownTypingRules.backtabEdit(
                for: sourceText,
                selectedRange: sourceSelection,
                configuration: configuration.coreConfiguration
            ) {
                if configuration.editingMode == .wysiwyg {
                    return applyWYSIWYGStorageEdit(
                        edit,
                        to: textView,
                        checksShouldChange: false
                    )
                }
                return applySourceTextEdit(
                    edit,
                    to: textView,
                    checksShouldChange: false
                )
            }
            return handleBacktab(textView)
        }
        return false
    }

    private func handleSourcePreviewVerticalMovement(
        direction: MarkdownSelectionNavigationDirection,
        in textView: NSTextView
    ) -> Bool {
        guard let currentState = displayState,
              currentState.containsSourcePreviews,
              currentState.display == textView.string,
              let bridge = layoutBridge,
              !textView.hasMarkedText() else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        let currentSelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        guard currentSelection.length == 0 else { return false }

        textView.layoutSubtreeIfNeeded()
        let baseFont = (textView as? NativeTextView)?.baseFont
            ?? textView.font
            ?? NSFont.systemFont(ofSize: fontSize)
        let lineAdvance = max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), 1)
        guard let navigation = MarkdownTextSelectionNavigator.verticalMovement(
            from: currentSelection,
            direction: direction,
            lineAdvance: lineAdvance,
            documentLength: displayLength,
            layoutBridge: bridge
        ) else {
            return false
        }

        let targetSelection = clampedCommandRange(navigation.selection, inLength: displayLength)
        let adjustedSelection = currentState.displaySelectionAvoidingSourcePreview(
            targetSelection,
            direction: direction
        )
        let currentIsInPreview = currentState.sourcePreviewSegment(
            containingDisplayLocation: currentSelection.location
        ) != nil
        guard adjustedSelection != targetSelection || currentIsInPreview else {
            return false
        }

        textView.setSelectedRange(clampedCommandRange(adjustedSelection, inLength: displayLength))
        previousCaretLocation = textView.selectedRange().location
        return true
    }

    private func normalizeSourcePreviewSelectionIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard eventType == .keyDown,
              let currentState = displayState,
              currentState.containsSourcePreviews,
              currentState.display == textView.string,
              currentState.sourcePreviewSegment(containingDisplayLocation: selection.location) != nil else {
            return false
        }

        let direction: MarkdownSelectionNavigationDirection = {
            guard let previousCaretLocation else { return .down }
            return selection.location < previousCaretLocation ? .up : .down
        }()
        let displayLength = (textView.string as NSString).length
        let adjustedSelection = clampedCommandRange(
            currentState.displaySelectionAvoidingSourcePreview(selection, direction: direction),
            inLength: displayLength
        )
        guard adjustedSelection != selection else { return false }
        textView.setSelectedRange(adjustedSelection)
        previousCaretLocation = adjustedSelection.location
        return true
    }

    private func clampedCommandRange(_ range: NSRange, inLength length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        let maxLength = max(0, length - location)
        return NSRange(location: location, length: min(max(range.length, 0), maxLength))
    }

    public func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if configuration.editingMode == .wysiwyg,
           NSApp.currentEvent?.modifierFlags.contains(.command) != true {
            focusClickedLinkForEditing(in: textView, at: charIndex)
            return true
        }

        if let destination = internalHeadingDestination(from: link),
           displayState?.outline.item(forInternalLinkDestination: destination) != nil {
            DispatchQueue.main.async {
                self.onLinkClick?(destination)
            }
            return true
        }

        guard let target = WikiLinkService.resolveIdentifier(link: link, textView: textView, at: charIndex) else {
            return false
        }
        focusAndRevealClickedWikiLink(in: textView, at: charIndex)
        self.isWikiLinkActive = false
        self.onInlineSelectionChange?(nil)
        DispatchQueue.main.async {
            self.onLinkClick?(target)
        }
        return true
    }

    private func internalHeadingDestination(from link: Any) -> String? {
        if let url = link as? URL {
            return MarkdownInternalLinkTarget.destination(from: url)
        }
        if let url = link as? NSURL {
            return MarkdownInternalLinkTarget.destination(from: url as URL)
        }
        if let string = link as? String {
            return MarkdownInternalLinkTarget.url(for: string).flatMap {
                MarkdownInternalLinkTarget.destination(from: $0)
            }
        }
        return nil
    }

    private func focusClickedLinkForEditing(in textView: NSTextView, at charIndex: Int) {
        let documentLength = (textView.string as NSString).length
        let caretLocation = min(max(charIndex, 0), documentLength)
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: caretLocation, length: 0))
    }

    private func focusAndRevealClickedWikiLink(in textView: NSTextView, at charIndex: Int) {
        let documentLength = (textView.string as NSString).length

        let revealRange: NSRange
        if documentLength > 0,
           let storage = textView.textStorage {
            let safeIndex = min(max(charIndex, 0), documentLength - 1)
            var effectiveRange = NSRange(location: NSNotFound, length: 0)
            let hasWikiID = storage.attribute(.wikiLinkID, at: safeIndex, effectiveRange: &effectiveRange) != nil
            if !hasWikiID {
                effectiveRange = NSRange(location: NSNotFound, length: 0)
                let hasLink = storage.attribute(.link, at: safeIndex, effectiveRange: &effectiveRange) != nil
                if !hasLink {
                    effectiveRange = NSRange(location: NSNotFound, length: 0)
                }
            }
            if effectiveRange.location != NSNotFound, effectiveRange.length > 0 {
                revealRange = effectiveRange
            } else {
                revealRange = NSRange(location: min(max(charIndex, 0), documentLength), length: 0)
            }
        } else {
            revealRange = NSRange(location: 0, length: 0)
        }

        let caretLocation = min(max(NSMaxRange(revealRange), 0), documentLength)
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: caretLocation, length: 0))
        if let nativeTextView = textView as? NativeTextView {
            nativeTextView.scheduleCenterSelectionInVisibleRect(reason: "wikiLinkClick")
        } else {
            textView.scrollRangeToVisible(revealRange)
        }
    }

    func updateSelectionStates(_ tv: NSTextView) {
        let currentDisplayState = displayState?.display == tv.string ? displayState : nil
        syncEditorSession(
            storageText: currentDisplayState?.storage ?? styleSourceText(for: tv.string),
            displayState: currentDisplayState,
            displaySelection: tv.selectedRange()
        )
        let selectionContext = editorSession.viewSnapshot.selectionContext
        postSelectionStates(selectionContext)
    }

    func postSelectionStates(_ selectionContext: EditorSelectionContext) {
        let bus = configuration.services.bus
        let center = NotificationCenter.default
        if let name = bus.selectionBoldDidChange {
            let state = selectionContext.bold
            center.post(
                name: name, object: nil,
                userInfo: [
                    MarkdownBoldSelectionState.notificationUserInfoKey: state,
                    MarkdownBoldSelectionState.isBoldUserInfoKey: state.isBold
                ]
            )
        }
        if let name = bus.selectionItalicDidChange {
            let state = selectionContext.italic
            center.post(
                name: name, object: nil,
                userInfo: [
                    MarkdownItalicSelectionState.notificationUserInfoKey: state,
                    MarkdownItalicSelectionState.isItalicUserInfoKey: state.isItalic
                ]
            )
        }
        if let name = bus.selectionInlineCodeDidChange {
            let state = selectionContext.inlineCode
            center.post(
                name: name, object: nil,
                userInfo: [
                    MarkdownInlineCodeSelectionState.notificationUserInfoKey: state,
                    MarkdownInlineCodeSelectionState.isInlineCodeUserInfoKey: state.isInlineCode
                ]
            )
        }
        if let name = bus.selectionCodeBlockDidChange {
            let state = selectionContext.codeBlock
            var userInfo: [AnyHashable: Any] = [
                MarkdownCodeBlockSelectionState.notificationUserInfoKey: state,
                MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey: state.isCodeBlock
            ]
            if let language = state.language {
                userInfo[MarkdownCodeBlockSelectionState.languageUserInfoKey] = language
            }
            center.post(name: name, object: nil, userInfo: userInfo)
        }
        if let name = bus.selectionLinkDidChange {
            let state = selectionContext.link
            var userInfo: [AnyHashable: Any] = [
                MarkdownLinkSelectionState.notificationUserInfoKey: state,
                MarkdownLinkSelectionState.isLinkUserInfoKey: state.isLink
            ]
            if let url = state.url {
                userInfo[MarkdownLinkSelectionState.urlUserInfoKey] = url
            }
            if let text = state.text {
                userInfo[MarkdownLinkSelectionState.textUserInfoKey] = text
            }
            center.post(name: name, object: nil, userInfo: userInfo)
        }
        if let name = bus.selectionWikiLinkDidChange {
            let state = selectionContext.wikiLink
            var userInfo: [AnyHashable: Any] = [
                MarkdownWikiLinkSelectionState.notificationUserInfoKey: state,
                MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey: state.isWikiLink
            ]
            if let displayName = state.displayName {
                userInfo[MarkdownWikiLinkSelectionState.displayNameUserInfoKey] = displayName
            }
            if let id = state.id {
                userInfo[MarkdownWikiLinkSelectionState.idUserInfoKey] = id
            }
            center.post(name: name, object: nil, userInfo: userInfo)
        }
        if let name = bus.selectionHeadingDidChange {
            let state = selectionContext.heading
            var userInfo: [AnyHashable: Any] = [
                MarkdownHeadingSelectionState.notificationUserInfoKey: state,
                MarkdownHeadingSelectionState.isHeadingUserInfoKey: state.isHeading
            ]
            if let level = state.level {
                userInfo[MarkdownHeadingSelectionState.levelUserInfoKey] = level
            }
            center.post(
                name: name,
                object: nil,
                userInfo: userInfo
            )
        }
        if let name = bus.selectionListDidChange {
            let state = selectionContext.list
            var userInfo: [AnyHashable: Any] = [
                MarkdownListSelectionState.notificationUserInfoKey: state,
                MarkdownListSelectionState.isListUserInfoKey: state.isList
            ]
            if let kind = state.kindRawValue {
                userInfo[MarkdownListSelectionState.kindUserInfoKey] = kind
            }
            center.post(
                name: name,
                object: nil,
                userInfo: userInfo
            )
        }
        if let name = bus.selectionTaskCheckboxAvailabilityDidChange {
            let availability = selectionContext.taskCheckbox
            var userInfo: [AnyHashable: Any] = [
                MarkdownTaskCheckboxAvailability.notificationUserInfoKey: availability,
                MarkdownTaskCheckboxAvailability.canToggleUserInfoKey: availability.canToggle
            ]
            if let isChecked = availability.isChecked {
                userInfo[MarkdownTaskCheckboxAvailability.isCheckedUserInfoKey] = isChecked
            }
            center.post(
                name: name,
                object: nil,
                userInfo: userInfo
            )
        }
        if let name = bus.selectionTableEditAvailabilityDidChange {
            let availability = selectionContext.tableEdit
            var userInfo: [AnyHashable: Any] = [
                MarkdownTableEditAvailability.notificationUserInfoKey: availability,
                MarkdownTableEditAvailability.availableCommandsUserInfoKey: availability.availableCommandRawValues,
                MarkdownTableEditAvailability.isInTableUserInfoKey: availability.isInTable
            ]
            if let currentAlignment = availability.currentColumnAlignmentRawValue {
                userInfo[MarkdownTableEditAvailability.currentColumnAlignmentUserInfoKey] = currentAlignment
            }
            center.post(
                name: name,
                object: nil,
                userInfo: userInfo
            )
        }
    }

    func handleBacktab(_ textView: NSTextView) -> Bool {
        let nsText = textView.string as NSString
        let caretLoc = textView.selectedRange().location
        let lineRange = nsText.lineRange(for: NSRange(location: caretLoc, length: 0))
        let line = nsText.substring(with: lineRange)

        let pattern = #"^([\t ]*)((\d+)\.|[-+*•◦▪])\s"#
        let regex = try? NSRegularExpression(pattern: pattern)
        if let regex = regex,
           let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) {
            let wsRangeLocal = match.range(at: 1)
            let wsString = (line as NSString).substring(with: wsRangeLocal)
            let wsDocStart = lineRange.location + wsRangeLocal.location
            let depth = MarkdownLists.indentLevel(from: wsString)
            if depth <= 1 {
                return true
            }

            if wsRangeLocal.length > 0 {
                if wsString.hasPrefix("\t") {
                    MarkdownLists.performEdit(textView, replace: NSRange(location: wsDocStart, length: 1), with: "")
                    textView.setSelectedRange(NSRange(location: max(0, caretLoc - 1), length: 0))
                    return true
                } else {
                    var removeCount = 0
                    for ch in wsString {
                        if ch == " " && removeCount < 2 { removeCount += 1 } else { break }
                    }
                    if removeCount == 0 { removeCount = min(2, wsRangeLocal.length) }
                    MarkdownLists.performEdit(textView, replace: NSRange(location: wsDocStart, length: removeCount), with: "")
                    textView.setSelectedRange(NSRange(location: max(0, caretLoc - removeCount), length: 0))
                    return true
                }
            } else {
                return true
            }
        }

        if line.hasPrefix("\t") {
            MarkdownLists.performEdit(textView, replace: NSRange(location: lineRange.location, length: 1), with: "")
            textView.setSelectedRange(NSRange(location: max(0, caretLoc - 1), length: 0))
            return true
        }
        return false
    }

}
