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
        if isProgrammaticEdit {
            let rawSelection = tv.selectedRange()
            let fullLength = (tv.string as NSString).length
            previousCaretLocation = min(rawSelection.location, fullLength)
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            (tv as? NativeTextView)?.invalidateLineNumberRuler()
            return
        }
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
        let currentEventType = NSApplication.shared.currentEvent?.type
        if currentEventType == .keyDown {
            selectionEntryOrigin = .keyboard
        } else if currentEventType == .leftMouseDown || currentEventType == .leftMouseUp {
            selectionEntryOrigin = .pointer
        }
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
        if activateTableSourceRevealForKeyboardSelectionIfNeeded(
            textView: tv,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            eventType: currentEventType
        ) {
            return
        }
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
            publishRenderedElementBoxesDebug(from: tv, reason: "selection")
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
            publishRenderedElementBoxesDebug(from: tv, reason: "selection")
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
        publishRenderedElementBoxesDebug(from: tv, reason: "selection")
    }

    private func activateTableSourceRevealForKeyboardSelectionIfNeeded(
        textView: NSTextView,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }
        let origin: SelectionEntryOrigin = eventType == .keyDown ? .keyboard : selectionEntryOrigin
        guard origin == .keyboard || origin == .programmatic || origin == .explicitCommand else {
            return false
        }
        guard let context = MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: sourceSelection
        ) else {
            return false
        }
        guard !tableSourceRevealIsVisible(
            tableRange: context.tableRange,
            displayState: currentState,
            markup: parsed.markup
        ) else {
            return false
        }
        return activateWYSIWYGTableSourceForEditing(
            tableRange: context.tableRange,
            sourceSelection: sourceSelection,
            in: textView
        )
    }

    private func tableSourceRevealIsVisible(
        tableRange: NSRange,
        displayState: MarkdownDisplayState,
        markup: MarkdownMarkupNode
    ) -> Bool {
        guard !displayState.sourceRevealTokenIndices.isEmpty else {
            return false
        }
        return markup.descendants(includingSelf: true).contains { node in
            guard case .table = node.kind,
                  node.range == tableRange,
                  let tokenIndex = node.tokenIndex else {
                return false
            }
            return displayState.sourceRevealTokenIndices.contains(tokenIndex)
        }
    }

    public func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if isProgrammaticEdit { return true }
        if isWritingToolsActive { return true }
        if (textView as? NativeTextView)?.isApplyingMarkedText == true {
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            return true
        }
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
        if configuration.editingMode == .source,
           normalizeSourceTextStorageIfNeeded(textView, reason: "input") {
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            return false
        }
        if configuration.editingMode == .wysiwyg {
            synchronizeVisibleSourceRevealTextIfNeeded(
                textView,
                touchedDisplayRange: affectedCharRange
            )
        }
        let sourceText = styleSourceText(for: textView.string)
        let parsed = parsedDocument(for: sourceText)
        pendingPreEditActiveTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelectionRange(forDisplaySelection: textView.selectedRange()),
            markup: parsed.markup,
            in: sourceText as NSString
        )
        if configuration.editingMode == .wysiwyg {
            let preservesTouchedSourceReveal = shouldPreserveTouchedSourceReveal(
                for: affectedCharRange,
                displayText: textView.string
            )
            if activatePreviousSourceRevealForLineStartBackspace(
                textView: textView,
                affectedCharRange: affectedCharRange,
                replacementString: replacementString
            ) {
                return false
            }
            if let edit = wysiwygLineStartBackspaceEdit(
                textView: textView,
                affectedCharRange: affectedCharRange,
                replacementString: replacementString
            ) {
                _ = applyWYSIWYGStorageEdit(
                    edit,
                    to: textView,
                    checksShouldChange: false,
                    reassertSelectionAsync: true,
                    preservesTouchedSourceReveal: preservesTouchedSourceReveal,
                    suppressesTransientTypingReveal: true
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
                    reassertSelectionAsync: true,
                    preservesTouchedSourceReveal: preservesTouchedSourceReveal,
                    suppressesTransientTypingReveal: true
                )
                return false
            }
            applyNativeTextEdit(
                textView: textView,
                affectedDisplayRange: affectedCharRange,
                replacement: replacementString ?? "",
                reason: "typing",
                preservesTouchedSourceReveal: preservesTouchedSourceReveal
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

    private func activatePreviousSourceRevealForLineStartBackspace(
        textView: NSTextView,
        affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        guard (replacementString ?? "").isEmpty,
              affectedCharRange.length == 1 else {
            return false
        }

        let selection = textView.selectedRange()
        guard selection.length == 0,
              affectedCharRange.location < selection.location,
              selection.location > 0 else {
            return false
        }

        let sourceText = styleSourceText(for: textView.string)
        let nsSourceText = sourceText as NSString
        let sourceSelection = storageSelectionRange(forDisplaySelection: selection)
        let sourceLineStart = lineStart(containing: sourceSelection.location, in: nsSourceText)
        let isVisibleLineStart = isVisibleLineStartBackspace(
            sourceLineStart: sourceLineStart,
            sourceSelection: sourceSelection,
            displaySelection: selection,
            sourceText: nsSourceText
        )
        guard isVisibleLineStart,
              sourceLineStart > 0 else {
            return false
        }
        let parsed = parsedDocument(for: sourceText)
        let previousSourceRange: NSRange
        var forcedSourceRevealTokenIndices: Set<Int> = []
        if let tableRange = previousAdjacentTableRange(
            before: sourceLineStart,
            in: parsed.markup,
            sourceText: nsSourceText
        ) {
            previousSourceRange = tableRange
            if let tokenIndex = parsed.markup.descendants(includingSelf: true).first(where: { node in
                guard case .table = node.kind else { return false }
                return node.range == tableRange
            })?.tokenIndex {
                forcedSourceRevealTokenIndices.insert(tokenIndex)
            }
        } else if let candidate = previousAdjacentSourceRevealCandidate(
            before: sourceLineStart,
            in: parsed,
            sourceText: nsSourceText
        ) {
            previousSourceRange = candidate.range
            if let tokenIndex = candidate.tokenIndex {
                forcedSourceRevealTokenIndices.insert(tokenIndex)
            }
        } else {
            return false
        }

        let newlineRange = NSRange(location: sourceLineStart - 1, length: 1)
        let previousSourceEnd = NSMaxRange(previousSourceRange)
        let newlineFollowsPrevious = newlineRange.location == previousSourceEnd
        let newlineAtPreviousTrailingBoundary = previousSourceEnd == sourceLineStart
            && NSLocationInRange(newlineRange.location, previousSourceRange)
        guard (newlineFollowsPrevious || newlineAtPreviousTrailingBoundary),
              NSMaxRange(newlineRange) <= nsSourceText.length,
              nsSourceText.substring(with: newlineRange) == "\n" else {
            return false
        }
        let nextSourceText = nsSourceText.replacingCharacters(in: newlineRange, with: "")
        let nextParsed = parsedDocument(for: nextSourceText)
        forcedSourceRevealTokenIndices.formUnion(
            previousSourceRevealTokenIndices(
                matching: previousSourceRange,
                in: nextParsed
            )
        )

        let edit = MarkdownTextEdit(
            range: newlineRange,
            replacement: "",
            selectedRange: NSRange(location: newlineRange.location, length: 0)
        )
        return applyWYSIWYGStorageEdit(
            edit,
            to: textView,
            checksShouldChange: false,
            reassertSelectionAsync: true,
            preservesTouchedSourceReveal: true,
            forcedSourceRevealTokenIndices: forcedSourceRevealTokenIndices,
            suppressesForcedSourceRevealPreview: true,
            suppressesTransientTypingReveal: true
        )
    }

    private func previousSourceRevealTokenIndices(
        matching previousSourceRange: NSRange,
        in parsed: MarkdownParsedDocumentSnapshot
    ) -> Set<Int> {
        var tokenIndices: Set<Int> = []
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  shouldRevealPreviousSourceAfterDelete(node.kind),
                  sourceRange(node.range, preservesStartOf: previousSourceRange) else {
                continue
            }
            tokenIndices.insert(tokenIndex)
        }
        for (tokenIndex, token) in parsed.tokens.enumerated() {
            guard shouldRevealPreviousSourceAfterDelete(token.kind),
                  sourceRange(token.range, preservesStartOf: previousSourceRange) else {
                continue
            }
            tokenIndices.insert(tokenIndex)
        }
        return tokenIndices
    }

    private func shouldRevealPreviousSourceAfterDelete(_ kind: MarkdownMarkupKind) -> Bool {
        if case .table = kind {
            return true
        }
        return shouldActivatePreviousSourceRevealOnDelete(kind)
    }

    private func shouldRevealPreviousSourceAfterDelete(_ kind: MarkdownTokenKind) -> Bool {
        if kind == .table {
            return true
        }
        return shouldActivatePreviousSourceRevealOnDelete(kind)
    }

    private func sourceRange(_ range: NSRange, preservesStartOf previousSourceRange: NSRange) -> Bool {
        range.location == previousSourceRange.location
            && NSIntersectionRange(range, previousSourceRange).length > 0
    }

    private func isVisibleLineStartBackspace(
        sourceLineStart: Int,
        sourceSelection: NSRange,
        displaySelection: NSRange,
        sourceText: NSString
    ) -> Bool {
        guard sourceSelection.length == 0 else { return false }
        if sourceSelection.location == sourceLineStart {
            return true
        }
        guard sourceSelection.location > sourceLineStart,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let lineStartDisplayLocation = currentState.displayLocation(
            forStorageLocation: sourceLineStart,
            edge: .start
        )
        let sourceSelectionDisplayLocation = currentState.displayLocation(
            forStorageLocation: sourceSelection.location,
            edge: .start
        )
        if lineStartDisplayLocation == displaySelection.location
            && sourceSelectionDisplayLocation == displaySelection.location
        {
            return true
        }

        let prefixLength = sourceSelection.location - sourceLineStart
        guard prefixLength > 0,
              prefixLength <= 16,
              NSMaxRange(NSRange(location: sourceLineStart, length: prefixLength)) <= sourceText.length else {
            return false
        }
        let prefix = sourceText.substring(with: NSRange(location: sourceLineStart, length: prefixLength))
        return isMarkdownLineStartMarkerPrefix(prefix)
    }

    private func isMarkdownLineStartMarkerPrefix(_ prefix: String) -> Bool {
        let allowedScalars = CharacterSet(charactersIn: "#>*_~`[]()!+-=.:0123456789")
            .union(.whitespaces)
        return !prefix.isEmpty
            && prefix.unicodeScalars.allSatisfy { allowedScalars.contains($0) }
            && prefix.rangeOfCharacter(from: .letters) == nil
    }

    private func lineStart(containing location: Int, in text: NSString) -> Int {
        let safeLocation = min(max(0, location), text.length)
        guard safeLocation > 0 else {
            return 0
        }
        let prefixRange = NSRange(location: 0, length: safeLocation)
        let prefix = text.substring(with: prefixRange) as NSString
        let newlineRange = prefix.range(of: "\n", options: .backwards)
        guard newlineRange.location != NSNotFound else {
            return 0
        }
        return NSMaxRange(newlineRange)
    }

    private func previousAdjacentTableRange(
        before location: Int,
        in markup: MarkdownMarkupNode,
        sourceText: NSString
    ) -> NSRange? {
        var bestRange: NSRange?
        for node in markup.descendants(includingSelf: true) {
            guard case .table = node.kind else {
                continue
            }
            let tableEnd = NSMaxRange(node.range)
            guard tableEnd <= location,
                  tableEnd <= sourceText.length else {
                continue
            }
            let gapRange = NSRange(location: tableEnd, length: max(0, location - tableEnd))
            guard NSMaxRange(gapRange) <= sourceText.length else {
                continue
            }
            let gap = sourceText.substring(with: gapRange)
            guard gap.allSatisfy(\.isWhitespace) else {
                continue
            }
            if bestRange.map({ NSMaxRange($0) < tableEnd }) ?? true {
                bestRange = node.range
            }
        }
        return bestRange
    }

    private func previousAdjacentSourceRevealCandidate(
        before location: Int,
        in parsed: MarkdownParsedDocumentSnapshot,
        sourceText: NSString
    ) -> (range: NSRange, tokenIndex: Int?)? {
        var best: (range: NSRange, tokenIndex: Int?)?

        for node in parsed.markup.descendants(includingSelf: true) {
            guard shouldActivatePreviousSourceRevealOnDelete(node.kind) else {
                continue
            }
            if isAdjacentPreviousSourceRange(node.range, before: location, in: sourceText),
               previousSourceRevealCandidate(
                range: node.range,
                tokenIndex: node.tokenIndex,
                isBetterThan: best
               ) {
                best = (node.range, node.tokenIndex)
            }
        }

        for (index, token) in parsed.tokens.enumerated() {
            guard shouldActivatePreviousSourceRevealOnDelete(token.kind) else {
                continue
            }
            if isAdjacentPreviousSourceRange(token.range, before: location, in: sourceText),
               previousSourceRevealCandidate(
                range: token.range,
                tokenIndex: index,
                isBetterThan: best
               ) {
                best = (token.range, index)
            }
        }

        return best
    }

    private func previousSourceRevealCandidate(
        range: NSRange,
        tokenIndex: Int?,
        isBetterThan current: (range: NSRange, tokenIndex: Int?)?
    ) -> Bool {
        guard let current else { return true }
        let rangeEnd = NSMaxRange(range)
        let currentEnd = NSMaxRange(current.range)
        if rangeEnd != currentEnd {
            return rangeEnd > currentEnd
        }
        return current.tokenIndex == nil && tokenIndex != nil
    }

    private func shouldActivatePreviousSourceRevealOnDelete(_ kind: MarkdownMarkupKind) -> Bool {
        switch kind {
        case .codeBlock, .mermaidBlock, .image, .htmlImage, .imageEmbed, .thematicBreak,
             .htmlBlock, .htmlMedia, .latexBlock:
            return true
        default:
            return false
        }
    }

    private func shouldActivatePreviousSourceRevealOnDelete(_ kind: MarkdownTokenKind) -> Bool {
        switch kind {
        case .codeBlock, .mermaidBlock, .image, .imageEmbed, .horizontalRule,
             .htmlBlock, .htmlMedia, .blockLatex:
            return true
        default:
            return false
        }
    }

    private func isAdjacentPreviousSourceRange(
        _ range: NSRange,
        before location: Int,
        in sourceText: NSString
    ) -> Bool {
        let rangeEnd = NSMaxRange(range)
        guard rangeEnd <= location,
              rangeEnd <= sourceText.length else {
            return false
        }
        let gapRange = NSRange(location: rangeEnd, length: max(0, location - rangeEnd))
        guard NSMaxRange(gapRange) <= sourceText.length else {
            return false
        }
        return sourceText.substring(with: gapRange).allSatisfy(\.isWhitespace)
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

        let sourceText = styleSourceText(for: textView.string) as NSString
        let sourceSelection = storageSelectionRange(forDisplaySelection: selection)
        let sourceLineStart = lineStart(containing: sourceSelection.location, in: sourceText)
        guard sourceSelection.length == 0,
              sourceSelection.location == sourceLineStart,
              sourceLineStart > 0 else {
            return nil
        }

        let storageRange = NSRange(location: sourceLineStart - 1, length: 1)
        guard NSMaxRange(storageRange) <= sourceText.length,
              sourceText.substring(with: storageRange) == "\n" else {
            return nil
        }

        return MarkdownTextEdit(
            range: storageRange,
            replacement: "",
            selectedRange: NSRange(location: storageRange.location, length: 0)
        )
    }

    private func isNewlineCommand(_ commandSelector: Selector) -> Bool {
        commandSelector == #selector(NSResponder.insertNewline(_:))
            || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
            || commandSelector == #selector(NSResponder.insertParagraphSeparator(_:))
    }

    func handleNewlineCommand(in textView: NSTextView) -> Bool {
        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceText = styleSourceText(for: textView.string)
        let sourceSelection = storageSelectionRange(forDisplaySelection: displaySelection)
        guard let edit = MarkdownTypingRules.edit(
            for: sourceText,
            affectedRange: sourceSelection,
            replacement: "\n",
            configuration: configuration.coreConfiguration,
            horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView)
        ) else {
            return false
        }

        if configuration.editingMode == .wysiwyg {
            return applyWYSIWYGStorageEdit(
                edit,
                to: textView,
                checksShouldChange: false,
                reassertSelectionAsync: true,
                preservesTouchedSourceReveal: shouldPreserveTouchedSourceReveal(
                    for: displaySelection,
                    displayText: textView.string
                )
            )
        }
        return applySourceTextEdit(
            edit,
            to: textView,
            checksShouldChange: false
        )
    }

    private enum WYSIWYGSourceMovementCommand {
        case left
        case right
        case lineStart
        case lineEnd
        case documentStart
        case documentEnd
    }

    private func wysiwygSourceMovementCommand(for selector: Selector) -> WYSIWYGSourceMovementCommand? {
        switch selector {
        case #selector(NSResponder.moveLeft(_:)), #selector(NSResponder.moveBackward(_:)):
            return .left
        case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveForward(_:)):
            return .right
        case #selector(NSResponder.moveToBeginningOfLine(_:)):
            return .lineStart
        case #selector(NSResponder.moveToEndOfLine(_:)):
            return .lineEnd
        case #selector(NSResponder.moveToBeginningOfDocument(_:)):
            return .documentStart
        case #selector(NSResponder.moveToEndOfDocument(_:)):
            return .documentEnd
        default:
            return nil
        }
    }

    private func handleWYSIWYGSourceMovement(
        _ command: WYSIWYGSourceMovementCommand,
        in textView: NSTextView
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display == textView.string,
              !textView.hasMarkedText() else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceText = currentState.storage as NSString
        let sourceLength = sourceText.length
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        let currentLocation = min(max(sourceSelection.location, 0), sourceLength)
        let currentEnd = min(max(NSMaxRange(sourceSelection), 0), sourceLength)
        let targetLocation: Int

        switch command {
        case .left:
            targetLocation = displaySelection.length > 0 || sourceSelection.length > 0
                ? currentLocation
                : max(0, currentLocation - 1)
        case .right:
            targetLocation = displaySelection.length > 0 || sourceSelection.length > 0
                ? currentEnd
                : min(sourceLength, currentEnd + 1)
        case .lineStart:
            targetLocation = sourceLineRange(containing: currentLocation, in: sourceText).location
        case .lineEnd:
            targetLocation = sourceLineEnd(containing: currentLocation, in: sourceText)
        case .documentStart:
            targetLocation = 0
        case .documentEnd:
            targetLocation = sourceLength
        }

        selectionEntryOrigin = .keyboard
        return applyWYSIWYGSourceSelection(
            NSRange(location: targetLocation, length: 0),
            entryOrigin: .keyboard,
            to: textView
        )
    }

    private func sourceLineRange(containing location: Int, in text: NSString) -> NSRange {
        guard text.length > 0 else { return NSRange(location: 0, length: 0) }
        let safeLocation = min(max(location, 0), max(0, text.length - 1))
        return text.lineRange(for: NSRange(location: safeLocation, length: 0))
    }

    private func sourceLineEnd(containing location: Int, in text: NSString) -> Int {
        let lineRange = sourceLineRange(containing: location, in: text)
        var end = min(NSMaxRange(lineRange), text.length)
        if end > lineRange.location,
           end <= text.length,
           text.substring(with: NSRange(location: end - 1, length: 1)) == "\n" {
            end -= 1
        }
        return end
    }

    public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if NSApplication.shared.currentEvent?.type == .keyDown {
            selectionEntryOrigin = .keyboard
        }
        if commandSelector == Selector(("undo:")) {
            return performCoreUndo(in: textView)
        }
        if commandSelector == Selector(("redo:")) {
            return performCoreRedo(in: textView)
        }
        if configuration.editingMode == .source,
           normalizeSourceTextStorageIfNeeded(textView, reason: "command") {
            return true
        }
        if commandSelector == #selector(NSText.selectAll(_:)) {
            let displayLength = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: 0, length: displayLength))
            return true
        }
        if let sourceMovementCommand = wysiwygSourceMovementCommand(for: commandSelector),
           handleWYSIWYGSourceMovement(sourceMovementCommand, in: textView) {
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
        if isNewlineCommand(commandSelector),
           handleNewlineCommand(in: textView) {
            return true
        }
        if commandSelector == #selector(NSResponder.deleteBackward(_:))
            || commandSelector == #selector(NSResponder.deleteForward(_:)) {
            let displayLength = (textView.string as NSString).length
            let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
            if commandSelector == #selector(NSResponder.deleteBackward(_:)),
               displaySelection.length == 0,
               configuration.editingMode == .wysiwyg,
               displaySelection.location > 0 {
                let affectedDisplayRange = NSRange(location: displaySelection.location - 1, length: 1)
                if activatePreviousSourceRevealForLineStartBackspace(
                    textView: textView,
                    affectedCharRange: affectedDisplayRange,
                    replacementString: nil
                ) {
                    return true
                }
                if let edit = wysiwygLineStartBackspaceEdit(
                    textView: textView,
                    affectedCharRange: affectedDisplayRange,
                    replacementString: nil
                ) {
                    _ = applyWYSIWYGStorageEdit(
                        edit,
                        to: textView,
                        checksShouldChange: false,
                        reassertSelectionAsync: true,
                        preservesTouchedSourceReveal: shouldPreserveTouchedSourceReveal(
                            for: affectedDisplayRange,
                            displayText: textView.string
                        ),
                        suppressesTransientTypingReveal: true
                    )
                    return true
                }
            }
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
           NSApplication.shared.currentEvent?.modifierFlags.contains(.command) != true {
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

        if let localTarget = localMarkdownLinkTarget(from: link),
           let onLinkClick {
            DispatchQueue.main.async {
                onLinkClick(localTarget)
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

    private func localMarkdownLinkTarget(from link: Any) -> String? {
        let rawTarget: String?
        if let url = link as? URL {
            if let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                return nil
            }
            rawTarget = url.isFileURL ? url.path : url.relativeString
        } else if let url = link as? NSURL {
            let swiftURL = url as URL
            if let scheme = swiftURL.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                return nil
            }
            rawTarget = swiftURL.isFileURL ? swiftURL.path : swiftURL.relativeString
        } else if let string = link as? String {
            rawTarget = string
        } else {
            rawTarget = nil
        }

        guard let target = rawTarget?.removingPercentEncoding ?? rawTarget else {
            return nil
        }
        let pathExtension = (target as NSString).pathExtension.lowercased()
        guard ["md", "markdown", "txt"].contains(pathExtension) else {
            return nil
        }
        return target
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
