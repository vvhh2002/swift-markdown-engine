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
        selectionStateRevision &+= 1
        lastSelectionFastPathKey = nil
        let diagnosticsTextView = tv as? NativeTextView
        let diagnosticsActive = diagnosticsTextView?.isSourcePasteDiagnosticsActive ?? false
        let diagnosticsStart = CFAbsoluteTimeGetCurrent()
        if diagnosticsActive {
            diagnosticsTextView?.markSourcePasteDiagnostics("textDidChange.begin")
        }
        defer {
            let totalMS = (CFAbsoluteTimeGetCurrent() - diagnosticsStart) * 1_000
            if diagnosticsActive || totalMS > 20 {
                markdownEditorLogger.debug(
                    "Source paste textDidChange end. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), programmatic=\(self.isProgrammaticEdit, privacy: .public), textLength=\((tv.string as NSString).length, privacy: .public), selection=(\(tv.selectedRange().location, privacy: .public), \(tv.selectedRange().length, privacy: .public))"
                )
                if diagnosticsActive {
                    diagnosticsTextView?.markSourcePasteDiagnostics("textDidChange.end")
                }
            }
        }
        if let nativeTextView = tv as? NativeTextView,
           nativeTextView.isApplyingMarkedText
            || nativeTextView.markedTextOriginalDisplayRange != nil
            || nativeTextView.hasMarkedText() {
            let rawSelection = tv.selectedRange()
            let fullLength = (tv.string as NSString).length
            previousCaretLocation = min(rawSelection.location, fullLength)
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            nativeTextView.invalidateLineNumberRuler()
            return
        }
        if isProgrammaticEdit {
            let rawSelection = tv.selectedRange()
            let fullLength = (tv.string as NSString).length
            previousCaretLocation = min(rawSelection.location, fullLength)
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            (tv as? NativeTextView)?.invalidateLineNumberRuler()
            return
        }
        let preservesWYSIWYGPasteFastPath = configuration.editingMode == .wysiwyg
            && wysiwygPasteImmediateSelectionFastPathIsActive()
            && displayState?.display == tv.string
        sourcePasteSelectionFastPathUntil = nil
        if !preservesWYSIWYGPasteFastPath {
            wysiwygPasteSelectionFastPathUntil = nil
            wysiwygPasteImmediateSelectionFastPathUntil = nil
        }
        let wtActive = isWritingToolsActive
        if diagnosticsActive, configuration.editingMode == .wysiwyg {
            let textViewContainsFence = tv.string.contains("```")
            let stateContainsFence = displayState?.display.contains("```") ?? false
            if textViewContainsFence || stateContainsFence {
                markdownEditorLogger.debug(
                    "textDidChange entered. programmatic=\(self.isProgrammaticEdit, privacy: .public), textViewContainsFence=\(textViewContainsFence, privacy: .public), stateContainsFence=\(stateContainsFence, privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public)"
                )
            }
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

        if configuration.editingMode == .wysiwyg, !wtActive {
            lastUserTypingAt = Date()
        }
        let shouldTraceWYSIWYGTyping = configuration.editingMode == .wysiwyg && !wtActive
        var typingTimer = PerformancePhaseTimer(phaseThresholdMS: 2)
        func markTypingPhase(_ name: String) {
            guard shouldTraceWYSIWYGTyping else { return }
            typingTimer.mark(name)
        }
        defer {
            if shouldTraceWYSIWYGTyping,
               typingTimer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 8) {
                let selected = tv.selectedRange()
                markdownEditorLogger.debug(
                    "WYSIWYG typing textDidChange phases. active=\(diagnosticsActive, privacy: .public), totalMS=\(typingTimer.totalMS, privacy: .public), phases=\(typingTimer.phaseSummary(), privacy: .public), textLength=\((tv.string as NSString).length, privacy: .public), selection=(\(selected.location, privacy: .public), \(selected.length, privacy: .public)), interactionState=\(self.wysiwygInteractionState.description, privacy: .public), editState=\(self.wysiwygInteractionState.editStateDescription, privacy: .public), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none", privacy: .public), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue, privacy: .public), sourceRevealRangesCount=\(self.displayState?.sourceRevealRanges.count ?? 0, privacy: .public), sourcePreviewSuppressedTokens=\(self.displayState?.sourcePreviewSuppressedTokenIndices.count ?? 0, privacy: .public)"
                )
            }
        }

        let rawSelRange = tv.selectedRange()
        let fullLength = (tv.string as NSString).length
        invalidateSelectionDerivedWork()
        guard !tv.hasMarkedText() else { return }
        inputSelectionSettleDeadline = Date().addingTimeInterval(0.28)
        let safeLocation = min(rawSelRange.location, fullLength)
        let safeSelRange = NSRange(location: safeLocation, length: 0)
        previousCaretLocation = safeSelRange.location
        let editActiveTokenIndices = pendingPreEditActiveTokenIndices
        let preEditActiveTokenIndices = editActiveTokenIndices ?? previousActiveTokenIndices
        pendingPreEditActiveTokenIndices = nil
        var cachedStorageSourceText: String?
        var cachedParsedStorageState: ParsedDocument?
        var cachedStorageSourceSelection: NSRange?
        if !wtActive {
            var storageState = makeStorageState(
                fromDisplayText: tv.string,
                textStorage: tv.textStorage
            )
            markTypingPhase("makeStorageState")
            if configuration.editingMode == .wysiwyg {
                let parsedStorageState = parsedDocument(for: storageState.storage)
                markTypingPhase("parse")
                let sourceSelection = storageState.storageRange(forDisplayRange: safeSelRange)
                cachedStorageSourceText = storageState.storage
                cachedParsedStorageState = parsedStorageState
                cachedStorageSourceSelection = sourceSelection
                transitionWYSIWYGInteractionState(
                    sourceText: storageState.storage,
                    displaySelection: safeSelRange,
                    sourceSelection: sourceSelection,
                    parsed: parsedStorageState,
                    reason: .textDidChange,
                    entryOrigin: .keyboard
                )
                markTypingPhase("interactionState")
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
                let plan = currentWYSIWYGStateDisplayPlan(
                    parsed: parsedStorageState,
                    activeTokenIndices: retainedActiveTokens,
                    explicitSourceRevealTokenIndices: storageState.sourceRevealTokenIndices,
                    forcedSourcePreviewSuppressedTokenIndices: storageState.sourcePreviewSuppressedTokenIndices
                )
                markTypingPhase("activeTokens")
                if storageState.activeTokenIndices != plan.activeTokenIndices
                    || storageState.sourceRevealTokenIndices != plan.sourceRevealTokenIndices
                    || storageState.sourceRevealRanges != plan.sourceRevealRanges
                    || storageState.sourcePreviewSuppressedTokenIndices != plan.sourcePreviewSuppressedTokenIndices {
                    storageState = MarkdownDisplayService.makeDisplayState(
                        from: storageState.storage,
                        mode: .wysiwyg,
                        activeTokenIndices: plan.activeTokenIndices,
                        sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
                        sourceRevealRanges: plan.sourceRevealRanges,
                        sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
                        configuration: configuration.coreConfiguration,
                        emojiResolver: configuration.services.emoji
                    )
                    markTypingPhase("stateDisplayPlan")
                }
            }
            self.displayState = storageState
            self.wikiLinkMetadata = storageState.wikiLinkMetadata
            syncEditorSession(
                storageText: storageState.storage,
                displayState: storageState,
                displaySelection: tv.selectedRange()
            )
            markTypingPhase("storageSync")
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
                tv.setSelectedRangeIfNeeded(NSRange(
                    location: min(selection.location, displayLength),
                    length: 0
                ))
                isProgrammaticEdit = false
                markTypingPhase("normalizeDisplay")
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
        let sourceSelectionRange: NSRange
        if configuration.editingMode == .wysiwyg,
           sourceText == cachedStorageSourceText,
           currentSelectionRange.location == safeSelRange.location,
           currentSelectionRange.length == safeSelRange.length,
           let cachedStorageSourceSelection {
            sourceSelectionRange = cachedStorageSourceSelection
        } else {
            sourceSelectionRange = storageSelectionRange(forDisplaySelection: currentSelectionRange)
        }
        let backtickCount = markdownFenceCount(in: sourceNSString)
        let codeBlockStructureChanged = backtickCount != previousBacktickCount
        previousBacktickCount = backtickCount

        let parsed: ParsedDocument
        if configuration.editingMode == .wysiwyg,
           sourceText == cachedStorageSourceText,
           let cachedParsedStorageState {
            parsed = cachedParsedStorageState
        } else {
            parsed = parsedDocument(for: sourceText)
            markTypingPhase("parse")
        }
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
        markTypingPhase("activeTokens")
        updateAutocorrectSettings(
            tv,
            caretLocation: sourceSelectionRange.location,
            codeTokens: codeTokens,
            latexTokens: latexTokens,
            allTokens: tokens
        )
        let didRefreshSourceBlocks = refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            tv,
            sourceText: sourceText,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        )
        markTypingPhase("sourceBlockRefreshCheck")
        if didRefreshSourceBlocks {
            restyleTextView(
                tv,
                paragraphCandidates: [NSRange(location: 0, length: (tv.string as NSString).length)],
                tokens: tokens,
                document: parsed.document
            )
            markTypingPhase("restyle")
            updateCodeBlockSelection(textView: tv, tokens: tokens)
            markTypingPhase("updateCodeBlockSelection")
            previousActiveTokenIndices = activeTokenIndices
            (tv as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange-sourceBlockRefresh")
            markTypingPhase("revealSchedule")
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
        markTypingPhase("restyle")
        updateCodeBlockSelection(textView: tv, tokens: tokens)
        markTypingPhase("updateCodeBlockSelection")
        if wtActive {
            previousActiveTokenIndices = activeTokenIndices
            return
        }
        if let bottomTextView = tv as? NativeTextView,
           let scrollView = tv.enclosingScrollView {
            bottomTextView.recalcOverscroll(for: scrollView, debugTag: "textDidChange")
            (scrollView as? ClampedScrollView)?.clampToInsets()
            markTypingPhase("overscroll")
            bottomTextView.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange")
            markTypingPhase("revealSchedule")
        }
        previousActiveTokenIndices = activeTokenIndices
    }

    private func markdownFenceCount(in text: NSString) -> Int {
        var count = 0
        var searchRange = NSRange(location: 0, length: text.length)
        while searchRange.length > 0 {
            let range = text.range(of: "```", options: [], range: searchRange)
            guard range.location != NSNotFound else { break }
            count += 1
            let nextLocation = NSMaxRange(range)
            guard nextLocation < text.length else { break }
            searchRange = NSRange(location: nextLocation, length: text.length - nextLocation)
        }
        return count
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView else { return }
        let diagnosticsTextView = tv as? NativeTextView
        let diagnosticsActive = diagnosticsTextView?.isSourcePasteDiagnosticsActive ?? false
        var selectionTimer = PerformancePhaseTimer(phaseThresholdMS: 5)
        func markSelectionPhase(_ name: String) {
            selectionTimer.mark(name)
        }
        if diagnosticsActive {
            diagnosticsTextView?.markSourcePasteDiagnostics("selectionDidChange.begin")
        }
        defer {
            let phaseRemainderMS = selectionTimer.currentPhaseElapsedMS
            let totalMS = selectionTimer.totalMS
            if selectionTimer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 20) {
                let selRange = tv.selectedRange()
                let currentEvent = NSApplication.shared.currentEvent
                let currentEventType = currentEvent?.type
                let phaseSummary = selectionTimer.phaseSummary()
                markdownEditorLogger.debug(
                    "Source paste selectionDidChange end. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), phaseRemainderMS=\(phaseRemainderMS, privacy: .public), programmatic=\(self.isProgrammaticEdit, privacy: .public), event=\(String(describing: currentEventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(currentEventType), privacy: .public), \(self.keyboardEventDebugFields(event: currentEvent), privacy: .public), textLength=\((tv.string as NSString).length, privacy: .public), selection=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), phases=\(phaseSummary, privacy: .public), interactionState=\(self.wysiwygInteractionState.description, privacy: .public), editState=\(self.wysiwygInteractionState.editStateDescription, privacy: .public), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none", privacy: .public), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue, privacy: .public), sourceRevealRangesCount=\(self.displayState?.sourceRevealRanges.count ?? 0, privacy: .public), sourcePreviewSuppressedTokens=\(self.displayState?.sourcePreviewSuppressedTokenIndices.count ?? 0, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: tv), privacy: .public)"
                )
                if diagnosticsActive {
                    diagnosticsTextView?.markSourcePasteDiagnostics("selectionDidChange.end")
                }
            }
            if NSApplication.shared.currentEvent?.type == .keyDown,
               self.lastKeyboardNavigationTraceID > 0,
               CFAbsoluteTimeGetCurrent() - self.lastKeyboardNavigationTraceStartedAt < 0.75,
               (self.lastKeyboardNavigationTraceBoundary.contains("table")
                    || self.wysiwygInteractionState.description.contains("table")) {
                let selRange = tv.selectedRange()
                markdownEditorLogger.debug(
                    "WYSIWYG keyboard navigation selection snapshot. selection=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), displayStateSourceRevealRangesCount=\(self.displayState?.sourceRevealRanges.count ?? 0, privacy: .public), sourcePreviewSuppressedTokens=\(self.displayState?.sourcePreviewSuppressedTokenIndices.count ?? 0, privacy: .public), interactionState=\(self.wysiwygInteractionState.description, privacy: .public), editState=\(self.wysiwygInteractionState.editStateDescription, privacy: .public), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none", privacy: .public), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: tv), privacy: .public)"
                )
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "selectionDidChange.defer",
                    textView: tv,
                    selection: selRange,
                    force: true
                )
            }
        }
        if isWritingToolsActive { return }
        let selRange = tv.selectedRange()
        let currentEventType = NSApplication.shared.currentEvent?.type
        let hasMarkedText = tv.hasMarkedText()
        switch selectionFastPathDecision(
            textView: tv,
            selection: selRange,
            eventType: currentEventType,
            hasMarkedText: hasMarkedText,
            diagnosticsActive: diagnosticsActive
        ) {
        case .duplicate:
            markSelectionPhase("dedupeReturn")
            return
        case .guarded(let reason):
            let textLength = (tv.string as NSString).length
            if selRange.location != NSNotFound {
                previousCaretLocation = min(selRange.location, textLength)
            }
            markSelectionPhase(selectionGuardPhaseName(reason))
            return
        case .continueProcessing:
            break
        }
        markSelectionPhase("dedupe")
        if diagnosticsActive,
           configuration.editingMode == .wysiwyg {
            let fenceDebug = wysiwygSelectionDebugFenceState(textView: tv)
            if fenceDebug.textViewContainsFence || fenceDebug.stateContainsFence {
                markdownEditorLogger.debug(
                    "selection changed. programmatic=\(self.isProgrammaticEdit, privacy: .public), selected=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), textViewContainsFence=\(fenceDebug.textViewContainsFence, privacy: .public), stateContainsFence=\(fenceDebug.stateContainsFence, privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public)"
                )
            }
        }
        markSelectionPhase("debugFence")
        if isProgrammaticEdit {
            markSelectionPhase("programmaticReturn")
            return
        }
        if let nativeTextView = tv as? NativeTextView,
           let topSelection = nativeTextView.activeInitialWYSIWYGTopLockSelection {
            if currentEventType == .scrollWheel || isInteractiveSelectionEvent(currentEventType) {
                nativeTextView.clearInitialWYSIWYGTopLock(reason: "selectionUserInput", expectedDeadline: nil)
            } else if selRange != topSelection {
                isProgrammaticEdit = true
                tv.setSelectedRangeIfNeeded(topSelection)
                isProgrammaticEdit = false
                selectionEntryOrigin = .programmatic
                previousCaretLocation = topSelection.location
                activeTokenIndices = []
                previousActiveTokenIndices = []
                if let currentDisplayState = displayState,
                   currentDisplayState.mode == .wysiwyg,
                   currentDisplayState.display == tv.string,
                   editorSession.state.sourceText == currentDisplayState.storage {
                    editorSession.replacePresentationState(
                        displayState: currentDisplayState,
                        activeTokenIndices: [],
                        selectedStorageRange: currentDisplayState.storageRange(forDisplayRange: topSelection)
                    )
                }
                _ = nativeTextView.restoreInitialWYSIWYGTopBoundsChangeIfNeeded(currentEvent: NSApplication.shared.currentEvent)
                markdownEditorLogger.debug(
                    "Initial WYSIWYG selection restored. from=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), to=(\(topSelection.location, privacy: .public), \(topSelection.length, privacy: .public)), event=\(String(describing: currentEventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(currentEventType), privacy: .public)"
                )
                markSelectionPhase("topLockRestore")
                return
            }
        }
        if hasMarkedText {
            previousCaretLocation = min(selRange.location, (tv.string as NSString).length)
            markSelectionPhase("markedTextReturn")
            return
        }
        if currentEventType == .keyDown {
            selectionEntryOrigin = .keyboard
        } else if currentEventType == .leftMouseDown || currentEventType == .leftMouseUp {
            selectionEntryOrigin = .pointer
        }
        markSelectionPhase("origin")
        if shouldDeferInputSelectionWork(eventType: currentEventType) {
            previousCaretLocation = min(selRange.location, (tv.string as NSString).length)
            let remainingMS = max(0, inputSelectionSettleDeadline?.timeIntervalSinceNow ?? 0) * 1_000
            markdownEditorLogger.debug(
                "Input selection work deferred. event=\(String(describing: currentEventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(currentEventType), privacy: .public), \(self.keyboardEventDebugFields(event: NSApplication.shared.currentEvent), privacy: .public), entryOrigin=\(String(describing: self.selectionEntryOrigin), privacy: .public), remainingMS=\(remainingMS, privacy: .public), pendingEdit=\((self.pendingEditedRange != nil), privacy: .public), eventChars=\(self.inputSelectionEventCharacterSummary(), privacy: .public), selection=(\(selRange.location, privacy: .public), \(selRange.length, privacy: .public)), textLength=\((tv.string as NSString).length, privacy: .public)"
            )
            scheduleInputSettledSelectionWork(textView: tv)
            markSelectionPhase("deferInput")
            return
        }
        logWYSIWYGSelectionMappingDebug(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        )
        markSelectionPhase("mapping")
        if handleWYSIWYGNonInteractiveSelectionIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("nonInteractive")
            return
        }
        if normalizeSourcePreviewSelectionIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("sourcePreviewNormalize")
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
            markSelectionPhase("linkFocusReturn")
            return
        }
        if useSourcePasteSelectionFastPathIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("sourcePasteFastPath")
            return
        }
        if useWYSIWYGPasteSelectionFastPathIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("wysiwygPasteFastPath")
            return
        }
        if handleWYSIWYGFullDisplaySelectionIfNeeded(
            textView: tv,
            selection: selRange
        ) {
            markSelectionPhase("fullDisplaySelection")
            return
        }
        if handleWYSIWYGPointerSelectionFastPathIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("pointerFastPath")
            return
        }
        if handleWYSIWYGKeyboardSelectionFastPathIfNeeded(
            textView: tv,
            selection: selRange,
            eventType: currentEventType
        ) {
            markSelectionPhase("keyboardFastPath")
            return
        }
        markSelectionPhase("fastPath")

        let sourceText = styleSourceText(for: tv.string)
        let sourceNSString = sourceText as NSString
        let sourceSelectionRange = storageSelectionRange(forDisplaySelection: selRange)
        let parsed = parsedDocument(for: sourceText)
        markSelectionPhase("parse")
        if configuration.editingMode == .wysiwyg {
            transitionWYSIWYGInteractionState(
                sourceText: sourceText,
                displaySelection: selRange,
                sourceSelection: sourceSelectionRange,
                parsed: parsed,
                reason: wysiwygSelectionTransitionReason(eventType: currentEventType, displaySelection: selRange)
            )
            markSelectionPhase("interactionState")
        }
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
        markSelectionPhase("activeTokens")
        let sourceBlockRefreshDecision = pointerSourceBlockRefreshDecision(
            textView: tv,
            sourceText: sourceText,
            displaySelection: selRange,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        )
        lastPointerSourceBlockRefreshDecision = sourceBlockRefreshDecision
        if sourceBlockRefreshDecision == .deferUntilMouseDownEnd {
            recordPendingPointerSourceBlockRefresh(
                textView: tv,
                sourceText: sourceText,
                displaySelection: selRange,
                sourceSelection: sourceSelectionRange,
                reason: "selectionDuringMouseDown"
            )
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = selRange.location
            markSelectionPhase("sourceBlockRefreshDeferred")
            return
        }
        if currentEventType == .keyDown,
           sourceBlockRefreshDecision == .applyImmediately {
            recordPendingKeyboardSourceBlockRefresh(
                textView: tv,
                sourceText: sourceText,
                displaySelection: selRange,
                sourceSelection: sourceSelectionRange,
                reason: "keyboardNavigation"
            )
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = selRange.location
            onSelectionRangeChange?(sourceSelectionRange)
            markSelectionPhase("sourceBlockRefreshKeyboardDeferred")
            return
        }

        let refreshedActiveSourceBlocks = sourceBlockRefreshDecision == .applyImmediately
            && refreshWYSIWYGDisplayStateForActiveSourceBlocks(
                tv,
                sourceText: sourceText,
                sourceSelection: sourceSelectionRange,
                parsed: parsed,
                activeTokenIndices: activeTokenIndices
            )
        markSelectionPhase("sourceRevealCheck")
        if refreshedActiveSourceBlocks {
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
            markSelectionPhase("sourceBlockRefresh")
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
        markSelectionPhase("paragraphs")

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
        markSelectionPhase("restyle")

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
            markSelectionPhase("derived")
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
                    tv.setSelectedRangeIfNeeded(selectRange)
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
        markSelectionPhase("derived")
    }

    private func sourcePasteSelectionFastPathRemainingMilliseconds(now: Date = Date()) -> Double? {
        guard let deadline = sourcePasteSelectionFastPathUntil else {
            return nil
        }
        let remaining = deadline.timeIntervalSince(now)
        guard remaining > 0 else {
            sourcePasteSelectionFastPathUntil = nil
            return nil
        }
        return remaining * 1_000
    }

    private func useSourcePasteSelectionFastPathIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard configuration.editingMode != .wysiwyg else { return false }
        guard eventType == .leftMouseDown || eventType == .leftMouseUp else { return false }
        guard let remainingMS = sourcePasteSelectionFastPathRemainingMilliseconds() else { return false }

        let textLength = (textView.string as NSString).length
        guard textLength >= 8_000,
              selection.location != NSNotFound else {
            return false
        }

        let safeLocation = min(max(0, selection.location), textLength)
        let safeLength = min(max(0, selection.length), max(0, textLength - safeLocation))
        let safeSelection = NSRange(location: safeLocation, length: safeLength)
        previousCaretLocation = safeSelection.location
        scheduleSourcePasteSelectionFastPathRefresh(
            textView: textView,
            selection: safeSelection,
            remainingMS: remainingMS
        )
        return true
    }

    private func scheduleSourcePasteSelectionFastPathRefresh(
        textView: NSTextView,
        selection: NSRange,
        remainingMS: Double
    ) {
        sourcePasteSelectionFastPathGeneration += 1
        let generation = sourcePasteSelectionFastPathGeneration
        let textSnapshot = textView.string
        selectionDerivedWorkGeneration += 1
        selectionDerivedWorkTask?.cancel()
        markdownEditorLogger.debug(
            "Source paste selection fast path. remainingMS=\(remainingMS, privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), textLength=\((textSnapshot as NSString).length, privacy: .public)"
        )

        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self,
                  let textView,
                  generation == self.sourcePasteSelectionFastPathGeneration,
                  textView.string == textSnapshot else {
                return
            }

            let textLength = (textSnapshot as NSString).length
            let currentSelection = textView.selectedRange()
            guard currentSelection.location != NSNotFound else { return }
            let safeLocation = min(max(0, currentSelection.location), textLength)
            let safeLength = min(max(0, currentSelection.length), max(0, textLength - safeLocation))
            let safeSelection = NSRange(location: safeLocation, length: safeLength)
            self.previousCaretLocation = safeSelection.location
            self.onSelectionRangeChange?(safeSelection)

            guard self.editorSession.state.sourceText == textSnapshot else { return }
            let parsed = MarkdownDocumentQuery.snapshot(for: self.editorSession.state.parsedDocument)
            self.scheduleSelectionDerivedWork(
                textView: textView,
                sourceText: textSnapshot,
                displayState: nil,
                selection: EditorSelection(storageRange: safeSelection, displayRange: safeSelection),
                parsed: parsed,
                activeTokenIndices: self.activeTokenIndices,
                includeInlineSelection: false,
                imageEmbedPreviewIsAllowed: false,
                refreshCodeBlockSelections: false
            )
        }
    }

    func armWYSIWYGPasteSelectionFastPath(
        textView: NSTextView,
        replacementLength: Int,
        lineBreakCount: Int
    ) {
        guard configuration.editingMode == .wysiwyg else { return }
        wysiwygPasteSelectionFastPathUntil = Date().addingTimeInterval(30.0)
        wysiwygPasteImmediateSelectionFastPathUntil = Date().addingTimeInterval(2.0)
        wysiwygPasteSelectionFastPathGeneration += 1
        selectionDerivedWorkGeneration += 1
        selectionDerivedWorkTask?.cancel()
        (textView as? NativeTextView)?.suppressPointerStaticClickCorrectionUntil = Date().addingTimeInterval(30.0)
        markdownEditorLogger.debug(
            "WYSIWYG paste selection fast path armed. replacementLength=\(replacementLength, privacy: .public), lineBreaks=\(lineBreakCount, privacy: .public), displayLength=\((textView.string as NSString).length, privacy: .public)"
        )
    }

    private func wysiwygPasteSelectionFastPathRemainingMilliseconds(now: Date = Date()) -> Double? {
        guard let deadline = wysiwygPasteSelectionFastPathUntil else {
            return nil
        }
        let remaining = deadline.timeIntervalSince(now)
        guard remaining > 0 else {
            wysiwygPasteSelectionFastPathUntil = nil
            wysiwygPasteImmediateSelectionFastPathUntil = nil
            return nil
        }
        return remaining * 1_000
    }

    private func wysiwygPasteImmediateSelectionFastPathIsActive(now: Date = Date()) -> Bool {
        guard let deadline = wysiwygPasteImmediateSelectionFastPathUntil else {
            return false
        }
        if deadline.timeIntervalSince(now) > 0 {
            return true
        }
        wysiwygPasteImmediateSelectionFastPathUntil = nil
        return false
    }

    private func useWYSIWYGPasteSelectionFastPathIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg else { return false }
        guard let remainingMS = wysiwygPasteSelectionFastPathRemainingMilliseconds() else { return false }
        let isPointerSelection = eventType == .leftMouseDown || eventType == .leftMouseUp
        guard isPointerSelection || wysiwygPasteImmediateSelectionFastPathIsActive() else { return false }
        guard let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        guard displayLength >= 8_000,
              selection.location != NSNotFound else {
            return false
        }

        let safeLocation = min(max(0, selection.location), displayLength)
        let safeLength = min(max(0, selection.length), max(0, displayLength - safeLocation))
        let safeDisplaySelection = NSRange(location: safeLocation, length: safeLength)
        let sourceSelection = currentDisplayState.storageRange(forDisplayRange: safeDisplaySelection)
        previousCaretLocation = safeDisplaySelection.location
        scheduleWYSIWYGPasteSelectionFastPathRefresh(
            textView: textView,
            displayState: currentDisplayState,
            displaySelection: safeDisplaySelection,
            storageSelection: sourceSelection,
            remainingMS: remainingMS
        )
        return true
    }

    private func scheduleWYSIWYGPasteSelectionFastPathRefresh(
        textView: NSTextView,
        displayState: MarkdownDisplayState,
        displaySelection: NSRange,
        storageSelection: NSRange,
        remainingMS: Double
    ) {
        wysiwygPasteSelectionFastPathGeneration += 1
        let generation = wysiwygPasteSelectionFastPathGeneration
        let displaySnapshot = textView.string
        let sourceSnapshot = displayState.storage
        selectionDerivedWorkGeneration += 1
        selectionDerivedWorkTask?.cancel()
        markdownEditorLogger.debug(
            "WYSIWYG paste selection fast path. remainingMS=\(remainingMS, privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), storageSelection=(\(storageSelection.location, privacy: .public), \(storageSelection.length, privacy: .public)), displayLength=\((displaySnapshot as NSString).length, privacy: .public)"
        )

        DispatchQueue.main.async { [weak self, weak textView, displayState] in
            guard let self,
                  let textView,
                  generation == self.wysiwygPasteSelectionFastPathGeneration,
                  textView.string == displaySnapshot,
                  self.editorSession.state.sourceText == sourceSnapshot else {
                return
            }

            let displayLength = (displaySnapshot as NSString).length
            let currentSelection = textView.selectedRange()
            guard currentSelection.location != NSNotFound else { return }
            let safeLocation = min(max(0, currentSelection.location), displayLength)
            let safeLength = min(max(0, currentSelection.length), max(0, displayLength - safeLocation))
            let safeDisplaySelection = NSRange(location: safeLocation, length: safeLength)
            let safeStorageSelection = displayState.storageRange(forDisplayRange: safeDisplaySelection)
            self.previousCaretLocation = safeDisplaySelection.location
            self.onSelectionRangeChange?(safeStorageSelection)

            let parsed = MarkdownDocumentQuery.snapshot(for: self.editorSession.state.parsedDocument)
            self.scheduleSelectionDerivedWork(
                textView: textView,
                sourceText: sourceSnapshot,
                displayState: displayState,
                selection: EditorSelection(
                    storageRange: safeStorageSelection,
                    displayRange: safeDisplaySelection
                ),
                parsed: parsed,
                activeTokenIndices: self.activeTokenIndices,
                includeInlineSelection: false,
                imageEmbedPreviewIsAllowed: false,
                refreshCodeBlockSelections: false
            )
        }
    }

    private func handleWYSIWYGFullDisplaySelectionIfNeeded(
        textView: NSTextView,
        selection: NSRange
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              selection.location != NSNotFound,
              selection.length > 0,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        guard displayLength > 0,
              selection.location == 0,
              selection.length >= displayLength else {
            return false
        }

        let displaySelection = NSRange(location: 0, length: displayLength)
        let storageSelection = currentDisplayState.storageRange(forDisplayRange: displaySelection)
        previousCaretLocation = displayLength
        onSelectionRangeChange?(storageSelection)
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: currentDisplayState.storage,
            displayState: currentDisplayState,
            selection: EditorSelection(
                storageRange: storageSelection,
                displayRange: displaySelection
            ),
            parsed: MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument),
            activeTokenIndices: activeTokenIndices,
            includeInlineSelection: false,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: false
        )
        return true
    }

    private func logWYSIWYGSelectionMappingDebug(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) {
        guard configuration.editingMode == .wysiwyg,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              textView.string.contains("```") || currentDisplayState.display.contains("```") else {
            return
        }
        let displayLength = (textView.string as NSString).length
        let safeLocation = min(max(0, selection.location), displayLength)
        let safeLength = min(max(0, selection.length), max(0, displayLength - safeLocation))
        let displaySelection = NSRange(location: safeLocation, length: safeLength)
        let storageSelection = currentDisplayState.storageRange(forDisplayRange: displaySelection)
        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        let statePlan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        )
        let tokenSummary = debugTokenSummary(containing: storageSelection.location, in: parsed)
        markdownEditorLogger.debug(
            "WYSIWYG selection mapping. event=\(String(describing: eventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(eventType), privacy: .public), \(self.keyboardEventDebugFields(event: NSApplication.shared.currentEvent), privacy: .public), entryOrigin=\(String(describing: self.selectionEntryOrigin), privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), storageSelection=(\(storageSelection.location, privacy: .public), \(storageSelection.length, privacy: .public)), textLength=\(displayLength, privacy: .public), stateDisplayLength=\((currentDisplayState.display as NSString).length, privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public), stateActiveTokens=\(currentDisplayState.activeTokenIndices.count, privacy: .public), stateSourceRevealTokens=\(currentDisplayState.sourceRevealTokenIndices.count, privacy: .public), displayStateSourceRevealRangesCount=\(currentDisplayState.sourceRevealRanges.count, privacy: .public), stateMachinePlanSourceRevealRangesCount=\(statePlan.sourceRevealRanges.count, privacy: .public), displayMatchesTextView=\(currentDisplayState.display == textView.string, privacy: .public), sourceMatchesSession=\(self.editorSession.state.sourceText == currentDisplayState.storage, privacy: .public), token=\(tokenSummary, privacy: .public)"
        )
    }

    func selectionEventRawValue(_ eventType: NSEvent.EventType?) -> Int {
        guard let eventType else { return -1 }
        return Int(eventType.rawValue)
    }

    func keyboardEventDebugFields(event: NSEvent?) -> String {
        let eventKeyCode = event.flatMap { $0.type == .keyDown || $0.type == .keyUp ? Int($0.keyCode) : nil } ?? -1
        let eventChars = event.flatMap { currentEvent -> String? in
            guard currentEvent.type == .keyDown || currentEvent.type == .keyUp else { return nil }
            return currentEvent.charactersIgnoringModifiers ?? currentEvent.characters
        }
        let selectorName: String = {
            guard CFAbsoluteTimeGetCurrent() - lastKeyboardCommandRecordedAt < 0.35 else {
                return "none"
            }
            return lastKeyboardCommandSelectorName ?? "none"
        }()
        let recordedKeyCode = lastKeyboardCommandKeyCode.map(Int.init) ?? -1
        let recordedChars = lastKeyboardCommandCharacters.map(escapedKeyboardCharacters(_:)) ?? "nil"
        return "keyCode=\(eventKeyCode), keyChars=\(eventChars.map(escapedKeyboardCharacters(_:)) ?? "nil"), selector=\(selectorName), commandKeyCode=\(recordedKeyCode), commandChars=\(recordedChars)"
    }

    func beginWYSIWYGKeyboardNavigationTrace(
        commandSelector: Selector,
        event: NSEvent?,
        textView: NSTextView
    ) {
        guard configuration.editingMode == .wysiwyg,
              recordsKeyboardNavigation(selector: commandSelector),
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return
        }

        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        let parsed: ParsedDocument = editorSession.state.sourceText == currentState.storage
            ? MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
            : parsedDocument(for: currentState.storage)
        let boundary = keyboardNavigationBoundarySummary(
            commandSelector: commandSelector,
            sourceSelection: sourceSelection,
            displaySelection: displaySelection,
            sourceText: currentState.storage,
            parsed: parsed
        )
        let scrollOrigin = textView.enclosingScrollView?.contentView.bounds.origin
        let traceID = keyboardNavigationTraceID + 1
        keyboardNavigationTraceID = traceID
        lastKeyboardNavigationTraceID = traceID
        lastKeyboardNavigationTraceStartedAt = CFAbsoluteTimeGetCurrent()
        lastKeyboardNavigationTraceCommand = NSStringFromSelector(commandSelector)
        lastKeyboardNavigationTraceScrollBefore = scrollOrigin
        lastKeyboardNavigationTraceDisplaySelection = displaySelection
        lastKeyboardNavigationTraceSourceSelection = sourceSelection
        lastKeyboardNavigationTraceBoundary = boundary
        lastKeyboardNavigationTraceState = "interactionState=\(wysiwygInteractionState.description), editState=\(wysiwygInteractionState.editStateDescription), transitionReason=\(lastWYSIWYGTransitionReason?.rawValue ?? "none"), selectionEntryOrigin=\(selectionEntryOrigin.rawValue)"
        if let nativeTextView = textView as? NativeTextView,
           let scrollOrigin,
           currentState.sourceRevealRanges.isEmpty == false
            || currentState.sourceRevealTokenIndices.isEmpty == false
            || boundary.contains("source")
            || boundary.contains("code")
            || boundary.contains("table") {
            nativeTextView.beginTypingViewportAnchor(
                origin: scrollOrigin,
                selection: displaySelection,
                reason: "keyboardNavigation.\(NSStringFromSelector(commandSelector))",
                duration: 0.75
            )
        }

        markdownEditorLogger.debug(
            "WYSIWYG keyboard navigation begin. traceID=\(traceID, privacy: .public), command=\(NSStringFromSelector(commandSelector), privacy: .public), \(self.keyboardEventDebugFields(event: event), privacy: .public), displaySelection=\(self.debugRange(displaySelection), privacy: .public), sourceSelection=\(self.debugRange(sourceSelection), privacy: .public), scrollBefore=\(self.debugPoint(scrollOrigin), privacy: .public), visible=\(self.debugRect(textView.visibleRect), privacy: .public), boundary=\(boundary, privacy: .public), displayStateSourceRevealRangesCount=\(currentState.sourceRevealRanges.count, privacy: .public), sourcePreviewSuppressedTokens=\(currentState.sourcePreviewSuppressedTokenIndices.count, privacy: .public), \(self.lastKeyboardNavigationTraceState, privacy: .public)"
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "commandBegin",
            textView: textView,
            selection: displaySelection,
            sourceSelection: sourceSelection,
            force: true
        )
    }

    func recordScrollBoundsChangeForKeyboardTrace(
        previousOrigin: CGPoint,
        currentOrigin: CGPoint,
        selectedRange: NSRange,
        textView: NSTextView,
        event: NSEvent?
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        let recentKeyboardTrace = lastKeyboardNavigationTraceID > 0
            && now - lastKeyboardNavigationTraceStartedAt < 1.5
        lastScrollBoundsChangeAt = now
        lastScrollBoundsChangeTraceID = recentKeyboardTrace ? lastKeyboardNavigationTraceID : 0
        let delta = CGPoint(x: currentOrigin.x - previousOrigin.x, y: currentOrigin.y - previousOrigin.y)
        lastScrollBoundsChangeSummary = "traceID=\(lastScrollBoundsChangeTraceID), command=\(recentKeyboardTrace ? (lastKeyboardNavigationTraceCommand ?? "none") : "none"), from=\(debugPoint(previousOrigin)), to=\(debugPoint(currentOrigin)), delta=\(debugPoint(delta)), selected=\(debugRange(selectedRange)), \(keyboardEventDebugFields(event: event))"
    }

    func keyboardNavigationTraceDebugFields(
        textView: NSTextView,
        currentScroll explicitCurrentScroll: CGPoint? = nil
    ) -> String {
        guard lastKeyboardNavigationTraceID > 0 else {
            return "keyboardTraceID=0"
        }
        let now = CFAbsoluteTimeGetCurrent()
        let ageMS = (now - lastKeyboardNavigationTraceStartedAt) * 1_000
        let currentScroll = explicitCurrentScroll ?? textView.enclosingScrollView?.contentView.bounds.origin
        let before = lastKeyboardNavigationTraceScrollBefore
        let delta: CGPoint? = {
            guard let before, let currentScroll else { return nil }
            return CGPoint(x: currentScroll.x - before.x, y: currentScroll.y - before.y)
        }()
        let scrollAgeMS = lastScrollBoundsChangeAt > 0 ? (now - lastScrollBoundsChangeAt) * 1_000 : -1
        return "keyboardTraceID=\(lastKeyboardNavigationTraceID), keyboardTraceAgeMS=\(String(format: "%.1f", ageMS)), keyboardTraceCommand=\(lastKeyboardNavigationTraceCommand ?? "none"), keyboardTraceDisplaySelection=\(lastKeyboardNavigationTraceDisplaySelection.map(debugRange) ?? "nil"), keyboardTraceSourceSelection=\(lastKeyboardNavigationTraceSourceSelection.map(debugRange) ?? "nil"), keyboardTraceBoundary=\(lastKeyboardNavigationTraceBoundary), keyboardTraceScrollBefore=\(debugPoint(before)), keyboardTraceScrollNow=\(debugPoint(currentScroll)), keyboardTraceScrollDelta=\(debugPoint(delta)), lastScrollTraceID=\(lastScrollBoundsChangeTraceID), lastScrollAgeMS=\(String(format: "%.1f", scrollAgeMS)), lastScroll=\(lastScrollBoundsChangeSummary)"
    }

    func logKeyboardNavigationVisibilityProbe(
        stage: String,
        textView: NSTextView,
        selection explicitSelection: NSRange? = nil,
        sourceSelection explicitSourceSelection: NSRange? = nil,
        force: Bool = false
    ) {
        guard configuration.editingMode == .wysiwyg else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let recentTrace = lastKeyboardNavigationTraceID > 0
            && now - lastKeyboardNavigationTraceStartedAt < 1.5
        let stateMentionsTable = wysiwygInteractionState.description.contains("table")
        let traceMentionsTable = lastKeyboardNavigationTraceBoundary.contains("table")
            || lastKeyboardNavigationTraceBoundary.contains("stateTable")
        guard force || recentTrace || stateMentionsTable || traceMentionsTable else { return }

        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(
            explicitSelection ?? textView.selectedRange(),
            inLength: displayLength
        )
        let currentState = displayState
        let sourceSelection: NSRange = explicitSourceSelection
            ?? currentState?.storageRange(forDisplayRange: displaySelection)
            ?? NSRange(location: NSNotFound, length: 0)
        let parsed: ParsedDocument? = currentState.map { state in
            editorSession.state.sourceText == state.storage
                ? MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
                : parsedDocument(for: state.storage)
        }
        let currentBoundary = {
            guard let currentState, let parsed else { return "stateUnavailable" }
            return keyboardNavigationBoundarySummary(
                commandSelector: NSSelectorFromString(lastKeyboardNavigationTraceCommand ?? "none:"),
                sourceSelection: sourceSelection,
                displaySelection: displaySelection,
                sourceText: currentState.storage,
                parsed: parsed
            )
        }()
        var ranges: [(String, NSRange)] = [("displaySelection", displaySelection)]
        if let traceDisplay = lastKeyboardNavigationTraceDisplaySelection {
            ranges.append(("traceDisplaySelection", traceDisplay))
        }
        if let currentState,
           sourceSelection.location != NSNotFound {
            ranges.append(("sourceDisplaySelection", currentState.displayRange(forStorageRange: sourceSelection)))
        }
        let visibility = (textView as? NativeTextView)?.keyboardNavigationVisibilitySnapshot(
            reason: stage,
            selection: displaySelection,
            ranges: ranges
        ) ?? "nativeTextView=nil"
        let stateDebugFields = parsed.map { parsed in
            self.wysiwygDebugFields(
                sourceSelection: sourceSelection,
                parsed: parsed,
                plan: nil
            )
        } ?? "interactionState=\(wysiwygInteractionState.description), editState=\(wysiwygInteractionState.editStateDescription), transitionReason=\(lastWYSIWYGTransitionReason?.rawValue ?? "none"), selectionEntryOrigin=\(selectionEntryOrigin.rawValue)"

        markdownEditorLogger.debug(
            "WYSIWYG keyboard navigation visibility. stage=\(stage, privacy: .public), displaySelection=\(self.debugRange(displaySelection), privacy: .public), sourceSelection=\(self.debugRange(sourceSelection), privacy: .public), currentBoundary=\(currentBoundary, privacy: .public), displayStateSourceRevealRangesCount=\(currentState?.sourceRevealRanges.count ?? 0, privacy: .public), sourcePreviewSuppressedTokens=\(currentState?.sourcePreviewSuppressedTokenIndices.count ?? 0, privacy: .public), \(stateDebugFields, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public), visibility={\(visibility, privacy: .public)}"
        )
    }

    private func keyboardNavigationBoundarySummary(
        commandSelector: Selector,
        sourceSelection: NSRange,
        displaySelection: NSRange,
        sourceText: String,
        parsed: ParsedDocument
    ) -> String {
        let sourceLength = (sourceText as NSString).length
        let location = min(max(sourceSelection.location, 0), sourceLength)
        let tokenSummary = debugTokenSummary(containing: location, in: parsed)
        let command = NSStringFromSelector(commandSelector)
        var parts = [
            "command=\(command)",
            "display=\(debugRange(displaySelection))",
            "source=\(debugRange(sourceSelection))",
            "token=\(tokenSummary)"
        ]
        if let tableContext = MarkdownTableEditingRules.context(in: parsed.document, selectedRange: sourceSelection) {
            let cellRange = tableCellRange(
                for: tableContext,
                sourceSelection: sourceSelection,
                sourceText: sourceText,
                parsed: parsed
            )
            let tableRange = tableContext.tableRange
            let sourceEnd = NSMaxRange(sourceSelection)
            let atTableStart = location <= tableRange.location
            let atTableEnd = sourceEnd >= NSMaxRange(tableRange)
            let atCellStart = cellRange.map { location <= $0.location } ?? false
            let atCellEnd = cellRange.map { sourceEnd >= NSMaxRange($0) } ?? false
            parts.append("table=\(debugRange(tableRange))")
            parts.append("cell=\(cellRange.map(debugRange) ?? "nil")")
            parts.append("row=\(tableContext.selectedRowIndex)")
            parts.append("column=\(tableContext.selectedColumnIndex)")
            parts.append("atTableStart=\(atTableStart)")
            parts.append("atTableEnd=\(atTableEnd)")
            parts.append("atCellStart=\(atCellStart)")
            parts.append("atCellEnd=\(atCellEnd)")
        } else if case .editing(.tableCellEditing(let tableRange, let cellRange)) = wysiwygInteractionState {
            parts.append("stateTable=\(debugRange(tableRange))")
            parts.append("stateCell=\(debugRange(cellRange))")
            parts.append("stateAtCellStart=\(location <= cellRange.location)")
            parts.append("stateAtCellEnd=\(location >= NSMaxRange(cellRange))")
        } else if case .editing(.tableSelection(let tableRange, let selectionRange)) = wysiwygInteractionState {
            parts.append("stateTableSelectionTable=\(debugRange(tableRange))")
            parts.append("stateTableSelection=\(debugRange(selectionRange))")
        }
        return parts.joined(separator: "|")
    }

    private func debugRange(_ range: NSRange) -> String {
        if range.location == NSNotFound {
            return "(NSNotFound,\(range.length))"
        }
        return "(\(range.location),\(range.length))"
    }

    private func debugPoint(_ point: CGPoint?) -> String {
        guard let point else { return "nil" }
        return "(\(String(format: "%.1f", point.x)),\(String(format: "%.1f", point.y)))"
    }

    private func debugRect(_ rect: CGRect) -> String {
        "(\(String(format: "%.1f", rect.origin.x)),\(String(format: "%.1f", rect.origin.y)),\(String(format: "%.1f", rect.width)),\(String(format: "%.1f", rect.height)))"
    }

    private func escapedKeyboardCharacters(_ text: String) -> String {
        if text.isEmpty { return "empty" }
        var parts: [String] = []
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09:
                parts.append("tab")
            case 0x0A:
                parts.append("newline")
            case 0x0D:
                parts.append("return")
            case 0x1B:
                parts.append("escape")
            case 0x20...0x7E:
                parts.append(String(scalar))
            default:
                parts.append(String(format: "U+%04X", scalar.value))
            }
        }
        return parts.joined(separator: "+")
    }

    func pointerMouseDownDidEnd(textView: NativeTextView) {
        guard pendingPointerSourceBlockRefresh != nil else { return }
        schedulePendingPointerSourceBlockRefresh(textView: textView)
    }

    private func pointerSourceBlockRefreshDecision(
        textView: NSTextView,
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        activeTokenIndices: Set<Int>
    ) -> PointerSourceBlockRefreshDecision {
        guard configuration.editingMode == .wysiwyg else { return .skipNoChange }
        let tokenState = sourceBlockRefreshTokenState(
            activeTokenIndices: activeTokenIndices,
            parsed: parsed,
            entryOrigin: .pointer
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
        if shouldSkipPointerStickySourceBlockRefresh(
            textView: textView,
            sourceSelection: sourceSelection,
            displaySelection: displaySelection,
            parsed: parsed,
            tokenState: plannedTokenState,
            entryOrigin: .pointer
        ) {
            return .skipStickySameBlock
        }
        guard sourceBlockRefreshWouldChangeDisplayState(
            textView: textView,
            sourceText: sourceText,
            tokenState: plannedTokenState,
            sourceRevealRanges: plan.sourceRevealRanges
        ) else {
            return .skipNoChange
        }
        if let nativeTextView = textView as? NativeTextView,
           nativeTextView.isHandlingPointerMouseDown,
           selectionEntryOrigin == .pointer {
            return .deferUntilMouseDownEnd
        }
        return .applyImmediately
    }

    private func recordPendingPointerSourceBlockRefresh(
        textView: NSTextView,
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        reason: String
    ) {
        pendingPointerSourceBlockRefreshGeneration &+= 1
        pendingPointerSourceBlockRefresh = PendingPointerSourceBlockRefresh(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            selectionRevision: selectionStateRevision,
            sourceLength: (sourceText as NSString).length,
            sourceHash: sourceText.hashValue,
            reason: reason
        )
        markdownEditorLogger.debug(
            "Pointer deferred source block refresh recorded. reason=\(reason, privacy: .public), generation=\(self.pendingPointerSourceBlockRefreshGeneration, privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), textLength=\((textView.string as NSString).length, privacy: .public)"
        )
    }

    private func recordPendingKeyboardSourceBlockRefresh(
        textView: NSTextView,
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        reason: String
    ) {
        pendingKeyboardSourceBlockRefreshGeneration &+= 1
        pendingKeyboardSourceBlockRefresh = PendingPointerSourceBlockRefresh(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            selectionRevision: selectionStateRevision,
            sourceLength: (sourceText as NSString).length,
            sourceHash: sourceText.hashValue,
            reason: reason
        )
        markdownEditorLogger.debug(
            "Keyboard deferred source block refresh recorded. reason=\(reason, privacy: .public), generation=\(self.pendingKeyboardSourceBlockRefreshGeneration, privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), \(self.keyboardEventDebugFields(event: NSApplication.shared.currentEvent), privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public)"
        )
        schedulePendingKeyboardSourceBlockRefresh(textView: textView)
    }

    private func schedulePendingKeyboardSourceBlockRefresh(textView: NSTextView) {
        guard pendingKeyboardSourceBlockRefresh != nil else { return }
        let generation = pendingKeyboardSourceBlockRefreshGeneration
        pendingKeyboardSourceBlockRefreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  self.pendingKeyboardSourceBlockRefreshGeneration == generation else {
                return
            }
            self.performPendingKeyboardSourceBlockRefresh(textView: textView, generation: generation)
        }
        pendingKeyboardSourceBlockRefreshWorkItem = workItem
        markdownEditorLogger.debug(
            "Keyboard deferred source block refresh scheduled. generation=\(generation, privacy: .public), delayMS=120"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120), execute: workItem)
    }

    private func performPendingKeyboardSourceBlockRefresh(
        textView: NSTextView,
        generation: Int
    ) {
        guard let pending = pendingKeyboardSourceBlockRefresh,
              pendingKeyboardSourceBlockRefreshGeneration == generation else {
            return
        }

        let displaySelection = textView.selectedRange()
        let sourceText = styleSourceText(for: textView.string)
        let sourceSelection = storageSelectionRange(forDisplaySelection: displaySelection)
        guard (sourceText as NSString).length == pending.sourceLength,
              sourceText.hashValue == pending.sourceHash,
              displaySelection == pending.displaySelection,
              sourceSelection == pending.sourceSelection else {
            markdownEditorLogger.debug(
                "Keyboard deferred source block refresh cancelled. reason=stale, generation=\(generation, privacy: .public), pendingDisplay=(\(pending.displaySelection.location, privacy: .public), \(pending.displaySelection.length, privacy: .public)), currentDisplay=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), pendingSource=(\(pending.sourceSelection.location, privacy: .public), \(pending.sourceSelection.length, privacy: .public)), currentSource=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public))"
            )
            pendingKeyboardSourceBlockRefresh = nil
            return
        }

        let parsed = parsedDocument(for: sourceText)
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &nextActiveTokens,
            displaySelection: displaySelection,
            markup: parsed.markup
        )
        activeTokenIndices = nextActiveTokens
        pendingKeyboardSourceBlockRefresh = nil

        let refreshStart = CFAbsoluteTimeGetCurrent()
        logKeyboardNavigationVisibilityProbe(
            stage: "keyboardDeferredSourceBlock.beforeRefresh",
            textView: textView,
            selection: displaySelection,
            sourceSelection: sourceSelection,
            force: true
        )
        guard refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            textView,
            sourceText: sourceText,
            sourceSelection: sourceSelection,
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            entryOrigin: .keyboard
        ) else {
            markdownEditorLogger.debug(
                "Keyboard deferred source block refresh skipped. generation=\(generation, privacy: .public), elapsedMS=\((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000, privacy: .public)"
            )
            return
        }
        logKeyboardNavigationVisibilityProbe(
            stage: "keyboardDeferredSourceBlock.afterRefresh",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )

        let restyleCandidates = keyboardDeferredSourceBlockRestyleCandidates(
            textView: textView,
            parsed: parsed,
            displaySelection: textView.selectedRange()
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "keyboardDeferredSourceBlock.beforeRestyle",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )
        restyleTextView(
            textView,
            paragraphCandidates: restyleCandidates,
            tokens: parsed.tokens,
            document: parsed.document
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "keyboardDeferredSourceBlock.afterRestyle",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = textView.selectedRange().location
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: sourceText,
            displayState: displayState,
            selection: currentEditorSelectionForDerivedWork(
                textView: textView,
                sourceSelection: storageSelectionRange(forDisplaySelection: textView.selectedRange())
            ),
            parsed: parsed,
            activeTokenIndices: activeTokenIndices,
            includeInlineSelection: false,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: false
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "keyboardDeferredSourceBlock.afterDerived",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )
        markdownEditorLogger.debug(
            "Keyboard deferred source block refresh applied. generation=\(generation, privacy: .public), elapsedMS=\((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000, privacy: .public), reason=\(pending.reason, privacy: .public), restyleCandidates=\(restyleCandidates.count, privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public))"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.logKeyboardNavigationVisibilityProbe(
                stage: "keyboardDeferredSourceBlock.after80ms",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: sourceSelection,
                force: true
            )
        }
    }

    private func keyboardDeferredSourceBlockRestyleCandidates(
        textView: NSTextView,
        parsed: ParsedDocument,
        displaySelection: NSRange
    ) -> [NSRange] {
        let nsDisplay = textView.string as NSString
        guard nsDisplay.length > 0 else { return [] }
        var candidates = paragraphRanges(in: nsDisplay, intersecting: displaySelection)

        if let state = displayState {
            for sourceRange in state.sourceRevealRanges where sourceRange.location != NSNotFound {
                if let displayRange = state.mergedDisplayRange(intersectingStorageRange: sourceRange) {
                    candidates.append(contentsOf: paragraphRanges(in: nsDisplay, intersecting: displayRange))
                } else {
                    candidates.append(contentsOf: paragraphRanges(
                        in: nsDisplay,
                        intersecting: state.displayRange(forStorageRange: sourceRange)
                    ))
                }
            }
            for index in activeTokenIndices where index >= 0 && index < parsed.tokens.count {
                candidates.append(contentsOf: paragraphRanges(
                    in: nsDisplay,
                    intersecting: state.displayRange(forStorageRange: parsed.tokens[index].range)
                ))
            }
        }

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

    private func schedulePendingPointerSourceBlockRefresh(textView: NativeTextView) {
        guard pendingPointerSourceBlockRefresh != nil else { return }
        let generation = pendingPointerSourceBlockRefreshGeneration
        pendingPointerSourceBlockRefreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  self.pendingPointerSourceBlockRefreshGeneration == generation else {
                return
            }
            self.performPendingPointerSourceBlockRefresh(textView: textView, generation: generation)
        }
        pendingPointerSourceBlockRefreshWorkItem = workItem
        markdownEditorLogger.debug(
            "Pointer deferred source block refresh scheduled. generation=\(generation, privacy: .public), delayMS=35"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(35), execute: workItem)
    }

    private func performPendingPointerSourceBlockRefresh(
        textView: NativeTextView,
        generation: Int
    ) {
        guard let pending = pendingPointerSourceBlockRefresh,
              pendingPointerSourceBlockRefreshGeneration == generation else {
            return
        }

        let displaySelection = textView.selectedRange()
        let sourceText = styleSourceText(for: textView.string)
        let sourceSelection = storageSelectionRange(forDisplaySelection: displaySelection)
        guard (sourceText as NSString).length == pending.sourceLength,
              sourceText.hashValue == pending.sourceHash,
              displaySelection == pending.displaySelection,
              sourceSelection == pending.sourceSelection else {
            markdownEditorLogger.debug(
                "Pointer deferred source block refresh cancelled. reason=stale, generation=\(generation, privacy: .public), pendingDisplay=(\(pending.displaySelection.location, privacy: .public), \(pending.displaySelection.length, privacy: .public)), currentDisplay=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), pendingSource=(\(pending.sourceSelection.location, privacy: .public), \(pending.sourceSelection.length, privacy: .public)), currentSource=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public))"
            )
            pendingPointerSourceBlockRefresh = nil
            return
        }

        let parsed = parsedDocument(for: sourceText)
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &nextActiveTokens,
            displaySelection: displaySelection,
            markup: parsed.markup
        )
        activeTokenIndices = nextActiveTokens
        pendingPointerSourceBlockRefresh = nil

        let refreshStart = CFAbsoluteTimeGetCurrent()
        guard refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            textView,
            sourceText: sourceText,
            sourceSelection: sourceSelection,
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            entryOrigin: .pointer
        ) else {
            markdownEditorLogger.debug(
                "Pointer deferred source block refresh skipped. generation=\(generation, privacy: .public), elapsedMS=\((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000, privacy: .public)"
            )
            return
        }

        restyleTextView(
            textView,
            paragraphCandidates: [NSRange(location: 0, length: (textView.string as NSString).length)],
            tokens: parsed.tokens,
            document: parsed.document
        )
        DispatchQueue.main.async {
            self.isWikiLinkActive = false
            self.isImageEmbedActive = false
            self.onInlineSelectionChange?(nil)
        }
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = textView.selectedRange().location
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: sourceText,
            displayState: displayState,
            selection: currentEditorSelectionForDerivedWork(
                textView: textView,
                sourceSelection: storageSelectionRange(forDisplaySelection: textView.selectedRange())
            ),
            parsed: parsed,
            activeTokenIndices: activeTokenIndices,
            includeInlineSelection: false,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: true
        )
        publishRenderedElementBoxesDebug(from: textView, reason: "pointerDeferredSourceBlockRefresh")
        markdownEditorLogger.debug(
            "Pointer deferred source block refresh applied. generation=\(generation, privacy: .public), elapsedMS=\((CFAbsoluteTimeGetCurrent() - refreshStart) * 1_000, privacy: .public), reason=\(pending.reason, privacy: .public), selected=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public))"
        )
    }

    private func selectionFastPathDecision(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?,
        hasMarkedText: Bool,
        diagnosticsActive: Bool
    ) -> SelectionFastPathDecision {
        if selection.location == NSNotFound {
            recordSelectionFastPathGuard(
                .invalidSelection,
                selection: selection,
                eventType: eventType,
                textView: textView,
                hasMarkedText: hasMarkedText,
                diagnosticsActive: diagnosticsActive
            )
            return .guarded(.invalidSelection)
        }
        if isProgrammaticEdit {
            recordSelectionFastPathGuard(
                .programmatic,
                selection: selection,
                eventType: eventType,
                textView: textView,
                hasMarkedText: hasMarkedText,
                diagnosticsActive: diagnosticsActive
            )
            return .guarded(.programmatic)
        }
        if hasMarkedText {
            recordSelectionFastPathGuard(
                .hasMarkedText,
                selection: selection,
                eventType: eventType,
                textView: textView,
                hasMarkedText: hasMarkedText,
                diagnosticsActive: diagnosticsActive
            )
            return .guarded(.hasMarkedText)
        }
        lastSelectionFastPathGuardReason = nil
        let textLength = (textView.string as NSString).length
        let displayLength = displayState.map { ($0.display as NSString).length } ?? textLength
        let storageLength = displayState.map { ($0.storage as NSString).length } ?? textLength
        let eventRawValue = selectionEventRawValue(eventType)
        let trace = SelectionFastPathTrace(
            location: selection.location,
            length: selection.length,
            revision: selectionStateRevision,
            eventRawValue: eventRawValue,
            entryOrigin: selectionEntryOrigin,
            textLength: textLength,
            displayLength: displayLength,
            storageLength: storageLength,
            activeTokenCount: activeTokenIndices.count,
            pendingEdit: pendingEditedRange != nil
        )
        let notificationKey = SelectionNotificationFastPathKey(
            location: selection.location,
            length: selection.length,
            revision: selectionStateRevision,
            eventRawValue: eventRawValue
        )
        if notificationKey == lastSelectionNotificationFastPathKey {
            previousCaretLocation = min(selection.location, textLength)
            lastSelectionFastPathTrace = trace
            logSelectionFastPathDuplicateIfNeeded(
                selection: selection,
                eventType: eventType,
                eventRawValue: eventRawValue,
                textLength: textLength,
                displayLength: displayLength,
                storageLength: storageLength,
                diagnosticsActive: diagnosticsActive
            )
            return .duplicate
        }
        logSelectionFastPathMissIfNeeded(
            previous: lastSelectionFastPathTrace,
            current: trace,
            diagnosticsActive: diagnosticsActive
        )
        lastSelectionNotificationFastPathKey = notificationKey
        lastSelectionFastPathTrace = trace

        guard pendingEditedRange == nil else {
            return .continueProcessing
        }
        let key = SelectionFastPathKey(
            location: selection.location,
            length: selection.length,
            revision: selectionStateRevision,
            textLength: textLength,
            displayLength: displayLength,
            activeTokenIndices: activeTokenIndices
        )
        if key == lastSelectionFastPathKey {
            previousCaretLocation = min(selection.location, textLength)
            lastSelectionFastPathTrace = trace
            return .duplicate
        }
        lastSelectionFastPathKey = key

        let naturalKey = NaturalSelectionFastPathKey(
            location: selection.location,
            length: selection.length,
            eventRawValue: eventRawValue,
            entryOrigin: selectionEntryOrigin,
            textLength: textLength,
            displayLength: displayLength,
            storageLength: storageLength,
            activeTokenIndices: activeTokenIndices
        )
        if naturalKey == lastNaturalSelectionFastPathKey {
            previousCaretLocation = min(selection.location, textLength)
            lastSelectionFastPathTrace = trace
            return .duplicate
        }
        lastNaturalSelectionFastPathKey = naturalKey
        return .continueProcessing
    }

    private func recordSelectionFastPathGuard(
        _ reason: SelectionFastPathGuardReason,
        selection: NSRange,
        eventType: NSEvent.EventType?,
        textView: NSTextView,
        hasMarkedText: Bool,
        diagnosticsActive: Bool
    ) {
        lastSelectionFastPathGuardReason = reason
        guard diagnosticsActive else { return }
        markdownEditorLogger.debug(
            "Selection fast path guarded. reason=\(reason.rawValue, privacy: .public), programmatic=\(self.isProgrammaticEdit, privacy: .public), hasMarkedText=\(hasMarkedText, privacy: .public), event=\(String(describing: eventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(eventType), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), textLength=\((textView.string as NSString).length, privacy: .public)"
        )
    }

    private func selectionGuardPhaseName(_ reason: SelectionFastPathGuardReason) -> String {
        switch reason {
        case .hasMarkedText:
            return "guardMarkedText"
        case .programmatic:
            return "guardProgrammatic"
        case .invalidSelection:
            return "guardInvalidSelection"
        }
    }

    private func logSelectionFastPathDuplicateIfNeeded(
        selection: NSRange,
        eventType: NSEvent.EventType?,
        eventRawValue: Int,
        textLength: Int,
        displayLength: Int,
        storageLength: Int,
        diagnosticsActive: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        guard diagnosticsActive || now - lastSelectionFastPathDiagnosticLogTime > 0.25 else {
            return
        }
        lastSelectionFastPathDiagnosticLogTime = now
        markdownEditorLogger.debug(
            "Selection duplicate same-revision fast path. event=\(String(describing: eventType), privacy: .public), eventRaw=\(eventRawValue, privacy: .public), entryOrigin=\(String(describing: self.selectionEntryOrigin), privacy: .public), revision=\(self.selectionStateRevision, privacy: .public), pendingEdit=\((self.pendingEditedRange != nil), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), textLength=\(textLength, privacy: .public), displayLength=\(displayLength, privacy: .public), storageLength=\(storageLength, privacy: .public)"
        )
    }

    private func logSelectionFastPathMissIfNeeded(
        previous: SelectionFastPathTrace?,
        current: SelectionFastPathTrace,
        diagnosticsActive: Bool
    ) {
        guard let previous,
              previous.location == current.location,
              previous.length == current.length,
              previous.eventRawValue == current.eventRawValue else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        guard diagnosticsActive || now - lastSelectionFastPathDiagnosticLogTime > 0.25 else {
            return
        }
        lastSelectionFastPathDiagnosticLogTime = now
        markdownEditorLogger.debug(
            "Selection duplicate miss. selection=(\(current.location, privacy: .public), \(current.length, privacy: .public)), eventRaw=\(current.eventRawValue, privacy: .public), prevRevision=\(previous.revision, privacy: .public), revision=\(current.revision, privacy: .public), prevPendingEdit=\(previous.pendingEdit, privacy: .public), pendingEdit=\(current.pendingEdit, privacy: .public), prevOrigin=\(String(describing: previous.entryOrigin), privacy: .public), origin=\(String(describing: current.entryOrigin), privacy: .public), prevLengths=(\(previous.textLength, privacy: .public),\(previous.displayLength, privacy: .public),\(previous.storageLength, privacy: .public)), lengths=(\(current.textLength, privacy: .public),\(current.displayLength, privacy: .public),\(current.storageLength, privacy: .public)), prevActiveTokens=\(previous.activeTokenCount, privacy: .public), activeTokens=\(current.activeTokenCount, privacy: .public)"
        )
    }

    private func wysiwygSelectionDebugFenceState(
        textView: NSTextView
    ) -> (textViewContainsFence: Bool, stateContainsFence: Bool) {
        (
            textViewContainsFence: textView.string.contains("```"),
            stateContainsFence: displayState?.display.contains("```") ?? false
        )
    }

    private func shouldDeferInputSelectionWork(eventType: NSEvent.EventType?) -> Bool {
        let isKeyboardEvent = eventType == .keyDown || eventType == .keyUp
        let isKeyboardOrigin = selectionEntryOrigin == .keyboard
        guard isKeyboardEvent || isKeyboardOrigin else { return false }

        let hasPendingEdit = pendingEditedRange != nil
        let hasRecentInput: Bool
        if let deadline = inputSelectionSettleDeadline,
           deadline.timeIntervalSinceNow > 0 {
            hasRecentInput = true
        } else {
            inputSelectionSettleDeadline = nil
            hasRecentInput = false
        }
        guard hasPendingEdit || hasRecentInput else { return false }

        guard let event = NSApplication.shared.currentEvent else {
            return true
        }
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
            return false
        }
        guard isKeyboardEvent, let characters = inputSelectionEventCharacters(event) else {
            return true
        }
        guard !characters.isEmpty else { return true }
        let isFunctionKey = characters.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0xF700 && scalar.value <= 0xF8FF
        }
        guard !isFunctionKey else { return false }

        return true
    }

    private func inputSelectionEventCharacters(_ event: NSEvent) -> String? {
        guard event.type == .keyDown || event.type == .keyUp else { return nil }
        return event.charactersIgnoringModifiers ?? event.characters
    }

    private func inputSelectionEventCharacterSummary() -> String {
        guard let event = NSApplication.shared.currentEvent else { return "nil" }
        guard let characters = inputSelectionEventCharacters(event) else {
            return "nonKey:\(Int(event.type.rawValue))"
        }
        guard !characters.isEmpty else { return "empty" }
        return characters.unicodeScalars
            .map { String(format: "%04X", $0.value) }
            .joined(separator: ",")
    }

    private func scheduleInputSettledSelectionWork(textView: NSTextView) {
        inputSettledSelectionGeneration += 1
        let generation = inputSettledSelectionGeneration
        inputSettledSelectionWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  generation == self.inputSettledSelectionGeneration,
                  !self.isProgrammaticEdit,
                  !textView.hasMarkedText() else {
                return
            }
            self.inputSelectionSettleDeadline = nil
            self.applyInputSettledSelectionWork(textView: textView)
        }

        inputSettledSelectionWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(280), execute: workItem)
    }

    private func applyInputSettledSelectionWork(textView: NSTextView) {
        let start = CFAbsoluteTimeGetCurrent()
        let displaySelection = textView.selectedRange()
        let sourceText = styleSourceText(for: textView.string)
        let sourceNSString = sourceText as NSString
        let sourceSelectionRange = storageSelectionRange(forDisplaySelection: displaySelection)
        let parsed = parsedDocument(for: sourceText)

        activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: sourceSelectionRange,
            markup: parsed.markup,
            in: sourceNSString
        )
        if configuration.editingMode == .wysiwyg {
            removeWYSIWYGAtomActiveTokens(from: &activeTokenIndices, markup: parsed.markup)
            restoreWYSIWYGSourceRevealActiveTokens(
                from: &activeTokenIndices,
                displaySelection: displaySelection,
                markup: parsed.markup
            )
        } else {
            filterImageEmbedActiveTokens(
                parsed: parsed,
                text: textView.string as NSString,
                selectionLocation: displaySelection.location
            )
        }

        updateAutocorrectSettings(
            textView,
            caretLocation: sourceSelectionRange.location,
            codeTokens: parsed.codeTokens,
            latexTokens: parsed.latexTokens,
            allTokens: parsed.tokens
        )
        let refreshedDisplayState = refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            textView,
            sourceText: sourceText,
            sourceSelection: sourceSelectionRange,
            parsed: parsed,
            activeTokenIndices: activeTokenIndices
        )
        if refreshedDisplayState {
            restyleTextView(
                textView,
                paragraphCandidates: [NSRange(location: 0, length: (textView.string as NSString).length)],
                tokens: parsed.tokens,
                document: parsed.document
            )
            updateCodeBlockSelection(textView: textView, tokens: parsed.tokens)
        }
        let finalDisplaySelection = textView.selectedRange()
        previousActiveTokenIndices = activeTokenIndices
        previousCaretLocation = finalDisplaySelection.location
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: sourceText,
            displayState: displayState,
            selection: currentEditorSelectionForDerivedWork(
                textView: textView,
                sourceSelection: sourceSelectionRange
            ),
            parsed: parsed,
            activeTokenIndices: activeTokenIndices,
            includeInlineSelection: configuration.editingMode != .wysiwyg,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: true
        )
        publishRenderedElementBoxesDebug(from: textView, reason: "inputSettledSelection")
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        if elapsedMS > 20 {
            markdownEditorLogger.debug(
                "Input settled selection work applied. elapsedMS=\(elapsedMS, privacy: .public), displaySelection=(\(finalDisplaySelection.location, privacy: .public), \(finalDisplaySelection.length, privacy: .public)), sourceSelection=(\(sourceSelectionRange.location, privacy: .public), \(sourceSelectionRange.length, privacy: .public)), textLength=\((textView.string as NSString).length, privacy: .public), activeTokens=\(self.activeTokenIndices.count, privacy: .public), refreshedDisplayState=\(refreshedDisplayState, privacy: .public)"
            )
        }
    }

    private func isInteractiveSelectionEvent(_ eventType: NSEvent.EventType?) -> Bool {
        guard let eventType else { return false }
        switch eventType {
        case .keyDown,
             .leftMouseDown,
             .leftMouseUp,
             .leftMouseDragged,
             .rightMouseDown,
             .rightMouseUp,
             .rightMouseDragged,
             .otherMouseDown,
             .otherMouseUp,
             .otherMouseDragged:
            return true
        default:
            return false
        }
    }

    private func debugTokenSummary(containing storageLocation: Int, in parsed: ParsedDocument) -> String {
        let clampedLocation = max(0, storageLocation)
        guard let match = parsed.tokens.enumerated().first(where: { _, token in
            let tokenEnd = NSMaxRange(token.range)
            return clampedLocation >= token.range.location
                && clampedLocation <= tokenEnd
        }) else {
            return "nil@\(clampedLocation)"
        }
        let token = match.element
        return "\(match.offset):\(String(describing: token.kind)) range=\(token.range.location),\(token.range.length) content=\(token.contentRange.location),\(token.contentRange.length)"
    }

    private func selectionTouchesSourceRevealNode(_ selection: NSRange, parsed: ParsedDocument) -> Bool {
        let location = max(0, selection.location)
        return parsed.markup.descendants(includingSelf: true).contains { node in
            guard node.isSourceRevealWhenActive else { return false }
            let range = node.range
            return location >= range.location && location < NSMaxRange(range)
        }
    }

    private func handleWYSIWYGNonInteractiveSelectionIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard !isInteractiveSelectionEvent(eventType),
              selectionEntryOrigin == .programmatic,
              configuration.editingMode == .wysiwyg,
              selection.location != NSNotFound,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string,
              editorSession.state.sourceText == currentDisplayState.storage else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        let safeLocation = min(max(0, selection.location), displayLength)
        let safeLength = min(max(0, selection.length), max(0, displayLength - safeLocation))
        let displaySelection = NSRange(location: safeLocation, length: safeLength)
        let storageSelection = currentDisplayState.storageRange(forDisplayRange: displaySelection)
        let visibleTokenIndices = currentDisplayState.activeTokenIndices
            .union(currentDisplayState.sourceRevealTokenIndices)
        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        if !(textView is NativeTextView) {
            guard currentDisplayState.activeTokenIndices.isEmpty,
                  currentDisplayState.sourceRevealTokenIndices.isEmpty,
                  !selectionTouchesSourceRevealNode(storageSelection, parsed: parsed) else {
                return false
            }
        }

        activeTokenIndices = visibleTokenIndices
        previousActiveTokenIndices = visibleTokenIndices
        previousCaretLocation = displaySelection.location
        updateAutocorrectSettings(
            textView,
            caretLocation: storageSelection.location,
            codeTokens: parsed.codeTokens,
            latexTokens: parsed.latexTokens + parsed.blockLatexTokens,
            allTokens: parsed.tokens
        )
        editorSession.replacePresentationState(
            displayState: currentDisplayState,
            activeTokenIndices: visibleTokenIndices,
            selectedStorageRange: storageSelection
        )
        selectionDerivedWorkGeneration += 1
        selectionDerivedWorkTask?.cancel()
        markdownEditorLogger.debug(
            "WYSIWYG noninteractive selection fast path. event=\(String(describing: eventType), privacy: .public), eventRaw=\(self.selectionEventRawValue(eventType), privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), storageSelection=(\(storageSelection.location, privacy: .public), \(storageSelection.length, privacy: .public)), visibleTokens=\(visibleTokenIndices.count, privacy: .public), skippedCallback=true, skippedRestyle=true, skippedReveal=true, displayLength=\(displayLength, privacy: .public)"
        )
        return true
    }

    private func handleWYSIWYGPointerSelectionFastPathIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        let isPointerEvent = eventType == .leftMouseDown || eventType == .leftMouseUp
        guard eventType != .keyDown,
              isPointerEvent || selectionEntryOrigin == .pointer else { return false }
        guard configuration.editingMode == .wysiwyg,
              selection.location != NSNotFound,
              selection.length == 0,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string,
              editorSession.state.sourceText == currentDisplayState.storage else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        let safeLocation = min(max(0, selection.location), displayLength)
        let displaySelection = NSRange(location: safeLocation, length: 0)
        guard currentDisplayState.sourcePreviewSegment(containingDisplayLocation: displaySelection.location) == nil else {
            return false
        }

        let storageSelection = currentDisplayState.storageRange(forDisplayRange: displaySelection)
        guard storageSelection.length == 0 else { return false }

        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        transitionWYSIWYGInteractionState(
            sourceText: currentDisplayState.storage,
            displaySelection: displaySelection,
            sourceSelection: storageSelection,
            parsed: parsed,
            reason: .pointerClick,
            entryOrigin: .pointer
        )
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelection,
            markup: parsed.markup,
            in: currentDisplayState.storage as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &nextActiveTokens,
            displaySelection: displaySelection,
            markup: parsed.markup
        )
        let tokenState = sourceBlockRefreshTokenState(
            activeTokenIndices: nextActiveTokens,
            parsed: parsed,
            entryOrigin: .pointer
        )
        if sourceBlockRefreshWouldChangeDisplayState(
            textView: textView,
            sourceText: currentDisplayState.storage,
            tokenState: tokenState
        ) {
            activeTokenIndices = nextActiveTokens
            return false
        }
        guard pointerSelectionCanUseWYSIWYGFastPath(
            displaySelection: displaySelection,
            displayState: currentDisplayState,
            parsed: parsed
        ) else {
            return false
        }

        activeTokenIndices = nextActiveTokens
        previousCaretLocation = displaySelection.location
        updateAutocorrectSettings(
            textView,
            caretLocation: storageSelection.location,
            codeTokens: parsed.codeTokens,
            latexTokens: parsed.latexTokens + parsed.blockLatexTokens,
            allTokens: parsed.tokens
        )
        markdownEditorLogger.debug(
            "WYSIWYG pointer selection fast path. displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), storageSelection=(\(storageSelection.location, privacy: .public), \(storageSelection.length, privacy: .public)), visibleTokens=\(currentDisplayState.activeTokenIndices.count + currentDisplayState.sourceRevealTokenIndices.count, privacy: .public), displayLength=\(displayLength, privacy: .public)"
        )
        markdownEditorUITestLog(
            "WYSIWYG pointer selection fast path. displaySelection=(\(displaySelection.location), \(displaySelection.length)), storageSelection=(\(storageSelection.location), \(storageSelection.length)), visibleTokens=\(currentDisplayState.activeTokenIndices.count + currentDisplayState.sourceRevealTokenIndices.count), displayLength=\(displayLength)"
        )
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: currentDisplayState.storage,
            displayState: currentDisplayState,
            selection: EditorSelection(
                storageRange: storageSelection,
                displayRange: displaySelection
            ),
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            includeInlineSelection: false,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: false
        )
        return true
    }

    private func pointerSelectionCanUseWYSIWYGFastPath(
        displaySelection: NSRange,
        displayState: MarkdownDisplayState,
        parsed: ParsedDocument
    ) -> Bool {
        let visibleTokenIndices = displayState.activeTokenIndices.union(displayState.sourceRevealTokenIndices)
        guard !visibleTokenIndices.isEmpty else { return true }

        for tokenIndex in visibleTokenIndices {
            guard parsed.tokens.indices.contains(tokenIndex),
                  let displayRange = displayState.mergedDisplayRange(
                    intersectingStorageRange: parsed.tokens[tokenIndex].range
                  ) else {
                continue
            }
            if displaySelection.location >= displayRange.location,
               displaySelection.location <= NSMaxRange(displayRange) {
                return true
            }
        }
        return false
    }

    private func handleWYSIWYGKeyboardSelectionFastPathIfNeeded(
        textView: NSTextView,
        selection: NSRange,
        eventType: NSEvent.EventType?
    ) -> Bool {
        guard (eventType == .keyDown || eventType == .keyUp),
              configuration.editingMode == .wysiwyg,
              selection.location != NSNotFound,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string,
              editorSession.state.sourceText == currentDisplayState.storage else {
            return false
        }

        let displayLength = (textView.string as NSString).length
        let safeLocation = min(max(0, selection.location), displayLength)
        let safeLength = min(max(0, selection.length), max(0, displayLength - safeLocation))
        let displaySelection = NSRange(location: safeLocation, length: safeLength)
        guard currentDisplayState.sourcePreviewSegment(containingDisplayLocation: displaySelection.location) == nil else {
            return false
        }

        let storageSelection = currentDisplayState.storageRange(forDisplayRange: displaySelection)
        guard displaySelection.length > 0 || storageSelection.length == 0 else {
            return false
        }

        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        transitionWYSIWYGInteractionState(
            sourceText: currentDisplayState.storage,
            displaySelection: displaySelection,
            sourceSelection: storageSelection,
            parsed: parsed,
            reason: wysiwygSelectionTransitionReason(eventType: eventType, displaySelection: displaySelection),
            entryOrigin: eventType == .keyDown ? .keyboard : selectionEntryOrigin
        )
        var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelection,
            markup: parsed.markup,
            in: currentDisplayState.storage as NSString
        )
        removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsed.markup)
        restoreWYSIWYGSourceRevealActiveTokens(
            from: &nextActiveTokens,
            displaySelection: displaySelection,
            markup: parsed.markup
        )
        let statePlan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: nextActiveTokens
        )
        if (!statePlan.sourceRevealRanges.isEmpty || !statePlan.sourceRevealTokenIndices.isEmpty),
           currentDisplayState.sourceRevealRanges != statePlan.sourceRevealRanges
            || currentDisplayState.sourceRevealTokenIndices != statePlan.sourceRevealTokenIndices
            || currentDisplayState.sourcePreviewSuppressedTokenIndices != statePlan.sourcePreviewSuppressedTokenIndices {
            activeTokenIndices = nextActiveTokens
            let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
            if diagnosticsActive || currentDisplayState.sourceRevealRanges.isEmpty {
                markdownEditorLogger.debug(
                    "WYSIWYG keyboard selection fast path rejected display-plan mismatch. \(self.keyboardEventDebugFields(event: NSApplication.shared.currentEvent), privacy: .public), displayStateSourceRevealRangesCount=\(currentDisplayState.sourceRevealRanges.count, privacy: .public), stateMachinePlanSourceRevealRangesCount=\(statePlan.sourceRevealRanges.count, privacy: .public), displayStateSourceRevealTokens=\(currentDisplayState.sourceRevealTokenIndices.count, privacy: .public), stateMachinePlanSourceRevealTokens=\(statePlan.sourceRevealTokenIndices.count, privacy: .public), selection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), storageSelection=(\(storageSelection.location, privacy: .public), \(storageSelection.length, privacy: .public)), \(self.wysiwygDebugFields(sourceSelection: storageSelection, parsed: parsed, plan: statePlan), privacy: .public)"
                )
            }
            logKeyboardNavigationVisibilityProbe(
                stage: "keyboardFastPath.rejectedDisplayPlanMismatch",
                textView: textView,
                selection: displaySelection,
                sourceSelection: storageSelection,
                force: diagnosticsActive
            )
            return false
        }
        if case .editing(.tableCellEditing) = wysiwygInteractionState,
           displaySelection.length == 0,
           currentDisplayState.sourceRevealRanges == statePlan.sourceRevealRanges,
           currentDisplayState.sourceRevealTokenIndices == statePlan.sourceRevealTokenIndices,
           currentDisplayState.sourcePreviewSuppressedTokenIndices == statePlan.sourcePreviewSuppressedTokenIndices {
            activeTokenIndices = nextActiveTokens
            previousActiveTokenIndices = activeTokenIndices
            previousCaretLocation = displaySelection.location
            onSelectionRangeChange?(storageSelection)
            updateAutocorrectSettings(
                textView,
                caretLocation: storageSelection.location,
                codeTokens: parsed.codeTokens,
                latexTokens: parsed.latexTokens + parsed.blockLatexTokens,
                allTokens: parsed.tokens
            )
            if eventType == .keyDown {
                (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                    reason: "keyboardSelectionSameTableCell",
                    selection: displaySelection
                )
                logKeyboardNavigationVisibilityProbe(
                    stage: "keyboardFastPath.sameTableCell",
                    textView: textView,
                    selection: displaySelection,
                    sourceSelection: storageSelection
                )
            }
            return true
        }
        let tokenState = sourceBlockRefreshTokenState(
            activeTokenIndices: nextActiveTokens,
            parsed: parsed,
            entryOrigin: eventType == .keyDown ? .keyboard : selectionEntryOrigin
        )
        if sourceBlockRefreshWouldChangeDisplayState(
            textView: textView,
            sourceText: currentDisplayState.storage,
            tokenState: tokenState
        ) {
            activeTokenIndices = nextActiveTokens
            return false
        }
        activeTokenIndices = nextActiveTokens
        previousCaretLocation = displaySelection.location
        updateAutocorrectSettings(
            textView,
            caretLocation: storageSelection.location,
            codeTokens: parsed.codeTokens,
            latexTokens: parsed.latexTokens + parsed.blockLatexTokens,
            allTokens: parsed.tokens
        )
        scheduleSelectionDerivedWork(
            textView: textView,
            sourceText: currentDisplayState.storage,
            displayState: currentDisplayState,
            selection: EditorSelection(
                storageRange: storageSelection,
                displayRange: displaySelection
            ),
            parsed: parsed,
            activeTokenIndices: nextActiveTokens,
            includeInlineSelection: false,
            imageEmbedPreviewIsAllowed: false,
            refreshCodeBlockSelections: false
        )
        if eventType == .keyDown {
            (textView as? NativeTextView)?.preserveKeyboardScrollIfSelectionIsDistant(
                reason: "keyboardSelectionFastPath",
                selection: displaySelection
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "keyboardFastPath.applied",
                textView: textView,
                selection: displaySelection,
                sourceSelection: storageSelection
            )
        }
        return true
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
        let cellRange = tableCellRange(
            for: context,
            sourceSelection: sourceSelection,
            sourceText: currentState.storage,
            parsed: parsed
        ) ?? context.tableRange
        guard !tableSourceRevealIsVisible(
            tableRange: context.tableRange,
            cellRange: cellRange,
            displayState: currentState,
            markup: parsed.markup
        ) else {
            logKeyboardNavigationVisibilityProbe(
                stage: "tableSourceReveal.sameCellNoop",
                textView: textView,
                selection: textView.selectedRange(),
                sourceSelection: sourceSelection
            )
            return false
        }
        logKeyboardNavigationVisibilityProbe(
            stage: "tableSourceReveal.beforeActivate",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: sourceSelection,
            force: true
        )
        return activateWYSIWYGTableCellSourceEditing(
            tableRange: context.tableRange,
            sourceSelection: sourceSelection,
            in: textView
        )
    }

    private func tableSourceRevealIsVisible(
        tableRange: NSRange,
        cellRange: NSRange,
        displayState: MarkdownDisplayState,
        markup: MarkdownMarkupNode
    ) -> Bool {
        if displayState.sourceRevealRanges.contains(where: { sourceRevealRangeTouchesCell($0, cellRange: cellRange) }) {
            return true
        }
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

    private func sourceRevealRangeTouchesCell(_ revealRange: NSRange, cellRange: NSRange) -> Bool {
        guard revealRange.location != NSNotFound,
              cellRange.location != NSNotFound else {
            return false
        }
        if revealRange.length > 0 {
            return NSIntersectionRange(revealRange, cellRange).length > 0
        }
        return revealRange.location >= cellRange.location
            && revealRange.location <= NSMaxRange(cellRange)
    }

    func shouldRunTypingRules(
        replacement: String,
        affectedRange: NSRange
    ) -> Bool {
        let replacementLength = (replacement as NSString).length
        guard replacementLength == 1,
              affectedRange.length == 0,
              !containsTypingSemanticStructureCharacter(replacement) else {
            return true
        }
        return false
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

        let inputDiagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        let shouldTraceWYSIWYGInputLatency = configuration.editingMode == .wysiwyg
        let inputTraceID: Int?
        if shouldTraceWYSIWYGInputLatency {
            wysiwygInputLatencyTraceID &+= 1
            inputTraceID = wysiwygInputLatencyTraceID
        } else {
            inputTraceID = nil
        }
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        let selectionBefore = textView.selectedRange()
        let replacementLength = ((replacementString ?? "") as NSString).length
        var inputTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
        var inputOutcome = "fallthrough"
        func markInputPhase(_ name: String) {
            guard shouldTraceWYSIWYGInputLatency else { return }
            inputTimer.mark(name)
        }
        defer {
            if shouldTraceWYSIWYGInputLatency {
                let inputTotalMS = inputTimer.totalMS
                if inputTimer.shouldLog(diagnosticsActive: inputDiagnosticsActive, thresholdMS: 8) {
                    let selectedAfter = textView.selectedRange()
                    markdownEditorLogger.debug(
                        "WYSIWYG input shouldChange phases. traceID=\(traceLabel, privacy: .public), active=\(inputDiagnosticsActive, privacy: .public), totalMS=\(inputTotalMS, privacy: .public), phases=\(inputTimer.phaseSummary(), privacy: .public), outcome=\(inputOutcome, privacy: .public), affected=(\(affectedCharRange.location, privacy: .public), \(affectedCharRange.length, privacy: .public)), replacementLength=\(replacementLength, privacy: .public), textLengthBefore=\(currentLen, privacy: .public), textLengthAfter=\((textView.string as NSString).length, privacy: .public), selectionBefore=(\(selectionBefore.location, privacy: .public), \(selectionBefore.length, privacy: .public)), selectionAfter=(\(selectedAfter.location, privacy: .public), \(selectedAfter.length, privacy: .public)), activeTokens=\(self.activeTokenIndices.count, privacy: .public)"
                    )
                }
                let returnAt = CFAbsoluteTimeGetCurrent()
                DispatchQueue.main.async {
                    let postReturnLagMS = (CFAbsoluteTimeGetCurrent() - returnAt) * 1_000
                    guard inputDiagnosticsActive || postReturnLagMS > 16 else { return }
                    markdownEditorLogger.debug(
                        "WYSIWYG input post-return main queue lag. traceID=\(traceLabel, privacy: .public), active=\(inputDiagnosticsActive, privacy: .public), lagMS=\(postReturnLagMS, privacy: .public), shouldChangeMS=\(inputTotalMS, privacy: .public), outcome=\(inputOutcome, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public), selection=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public))"
                    )
                }
            }
        }

        pendingEditedRange = NSRange(location: affectedCharRange.location, length: replacementString?.utf16.count ?? 0)
        inputSelectionSettleDeadline = Date().addingTimeInterval(0.28)
        if textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true {
            flushPendingPlainTypingBatch(reason: "undoRedo", textView: textView)
            pendingPreEditActiveTokenIndices = nil
            inputOutcome = "undoRedoAllow"
            return true
        }
        if configuration.editingMode == .source,
           normalizeSourceTextStorageIfNeeded(textView, reason: "input") {
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            inputOutcome = "sourceNormalize"
            return false
        }
        var affectedCharRange = affectedCharRange
        if configuration.editingMode == .wysiwyg {
            let pending = pendingPlainTypingBatch
            if tryApplyPlainTypingFastPath(
                textView: textView,
                affectedDisplayRange: affectedCharRange,
                replacement: replacementString ?? "",
                inputTraceID: inputTraceID
            ) {
                inputOutcome = "plainTypingFastPath"
                markInputPhase("plainTypingFastPath")
                return false
            }
            markInputPhase("plainTypingFastPathCheck")
            if let pending {
                affectedCharRange = pending.remappedDisplayRange(affectedCharRange, afterFlush: displayState)
            }
            synchronizeVisibleSourceRevealTextIfNeeded(
                textView,
                touchedDisplayRange: affectedCharRange
            )
            markInputPhase("syncVisibleSourceReveal")
        }
        if configuration.editingMode == .source,
           let nativeTextView = textView as? NativeTextView,
           let sourcePasteContext = nativeTextView.pendingSourcePasteFastPath,
           sourcePasteContext.matches(affectedRange: affectedCharRange, replacementString: replacementString) {
            nativeTextView.pendingSourcePasteFastPath = nil
            pendingPreEditActiveTokenIndices = nil
            pendingEditedRange = nil
            if applySourcePasteFastPathEdit(
                textView: textView,
                affectedDisplayRange: affectedCharRange,
                replacement: replacementString ?? "",
                context: sourcePasteContext
            ) {
                inputOutcome = "sourcePasteFastPath"
                return false
            }
        }
        let sourceText = styleSourceText(for: textView.string)
        markInputPhase("styleSourceText")
        let parsed = parsedDocument(for: sourceText)
        markInputPhase("parse")
        pendingPreEditActiveTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: storageSelectionRange(forDisplaySelection: textView.selectedRange()),
            markup: parsed.markup,
            in: sourceText as NSString
        )
        markInputPhase("activeTokens")
        if configuration.editingMode == .wysiwyg {
            let preservesTouchedSourceReveal = shouldPreserveTouchedSourceReveal(
                for: affectedCharRange,
                displayText: textView.string
            )
            markInputPhase("preserveSourceRevealCheck")
            if activatePreviousSourceRevealForLineStartBackspace(
                textView: textView,
                affectedCharRange: affectedCharRange,
                replacementString: replacementString
            ) {
                inputOutcome = "activatePreviousSourceReveal"
                markInputPhase("activatePreviousSourceReveal")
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
                    suppressesTransientTypingReveal: true,
                    inputTraceID: inputTraceID
                )
                inputOutcome = "wysiwygLineStartBackspaceStorageEdit"
                markInputPhase("applyWYSIWYGStorageEdit")
                return false
            }
            let storageRange = storageSelectionRange(forDisplaySelection: affectedCharRange)
            let replacement = replacementString ?? ""
            let typingRuleEdit: MarkdownTextEdit?
            if shouldRunTypingRules(replacement: replacement, affectedRange: storageRange) {
                typingRuleEdit = MarkdownTypingRules.edit(
                    for: sourceText,
                    affectedRange: storageRange,
                    replacement: replacement,
                    configuration: configuration.coreConfiguration,
                    horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView),
                    markup: parsed.markup
                )
                markInputPhase("typingRules")
            } else {
                // The block boundary rule keys off the caret position, not the typed
                // character, so it still has to run for plain characters.
                typingRuleEdit = MarkdownTypingRules.blockBoundaryEdit(
                    for: sourceText,
                    affectedRange: storageRange,
                    replacement: replacement,
                    markup: parsed.markup
                )
                markInputPhase("typingRulesSkipped")
            }
            if let edit = typingRuleEdit {
                _ = applyWYSIWYGStorageEdit(
                    edit,
                    to: textView,
                    checksShouldChange: false,
                    reassertSelectionAsync: true,
                    preservesTouchedSourceReveal: preservesTouchedSourceReveal,
                    suppressesTransientTypingReveal: true,
                    inputTraceID: inputTraceID
                )
                inputOutcome = "wysiwygTypingRuleStorageEdit"
                markInputPhase("applyWYSIWYGStorageEdit")
                return false
            }
            let nativeEditIsPaste = replacementLength > 1 || replacement.contains("\n")
            applyNativeTextEdit(
                textView: textView,
                affectedDisplayRange: affectedCharRange,
                replacement: replacement,
                source: nativeEditIsPaste ? .paste : .typing,
                reason: nativeEditIsPaste ? "paste" : "typing",
                preservesTouchedSourceReveal: preservesTouchedSourceReveal,
                inputTraceID: inputTraceID
            )
            inputOutcome = "wysiwygNativeTextEdit"
            markInputPhase("applyNativeTextEdit")
            return false
        }

        let sourceReplacement = replacementString ?? ""
        let sourceTypingRuleEdit = shouldRunTypingRules(
            replacement: sourceReplacement,
            affectedRange: affectedCharRange
        )
            ? MarkdownTypingRules.edit(
                for: sourceText,
                affectedRange: affectedCharRange,
                replacement: sourceReplacement,
                configuration: configuration.coreConfiguration,
                horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView),
                markup: parsed.markup
            )
            : MarkdownTypingRules.blockBoundaryEdit(
                for: sourceText,
                affectedRange: affectedCharRange,
                replacement: sourceReplacement,
                markup: parsed.markup
            )
        if let edit = sourceTypingRuleEdit {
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

    private func activatePreviousTableCellSourceForLineStartBackspace(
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
        guard let tableRange = previousAdjacentTableRange(
            before: sourceLineStart,
            in: parsed.markup,
            sourceText: nsSourceText
        ),
              let tableSelection = previousTableCellBoundarySelection(
                tableRange: tableRange,
                parsed: parsed,
                sourceText: sourceText
              ) else {
            return false
        }

        selectionEntryOrigin = .keyboard
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        if diagnosticsActive {
            markdownEditorLogger.debug(
                "WYSIWYG line-start Delete activated previous table cell source. displaySelection=\(self.debugRange(selection), privacy: .public), sourceSelection=\(self.debugRange(sourceSelection), privacy: .public), sourceLineStart=\(sourceLineStart, privacy: .public), tableRange=\(self.debugRange(tableRange), privacy: .public), tableCellSelection=\(self.debugRange(tableSelection), privacy: .public), \(self.keyboardEventDebugFields(event: NSApplication.shared.currentEvent), privacy: .public)"
            )
        }
        return activateWYSIWYGTableCellSourceEditing(
            tableRange: tableRange,
            sourceSelection: tableSelection,
            in: textView
        )
    }

    private func previousTableCellBoundarySelection(
        tableRange: NSRange,
        parsed: MarkdownParsedDocumentSnapshot,
        sourceText: String
    ) -> NSRange? {
        guard let tableToken = parsed.tokens.first(where: { token in
            token.kind == .table && token.range == tableRange
        }),
              let structure = MarkdownTokenizer.tableStructure(from: tableToken, in: sourceText),
              let row = structure.rows.last,
              let cell = row.cells.last else {
            return nil
        }
        let sourceLength = (sourceText as NSString).length
        let location = min(max(0, NSMaxRange(cell.contentRange)), sourceLength)
        return NSRange(location: location, length: 0)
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
            return false
        }
        return shouldActivatePreviousSourceRevealOnDelete(kind)
    }

    private func shouldRevealPreviousSourceAfterDelete(_ kind: MarkdownTokenKind) -> Bool {
        if kind == .table {
            return false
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
        if handleWYSIWYGTableCellSoftBreak(in: textView) {
            return true
        }

        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceText = styleSourceText(for: textView.string)
        let sourceSelection = storageSelectionRange(forDisplaySelection: displaySelection)
        guard let edit = MarkdownTypingRules.edit(
            for: sourceText,
            affectedRange: sourceSelection,
            replacement: "\n",
            configuration: configuration.coreConfiguration,
            horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: textView),
            markup: parsedDocument(for: sourceText).markup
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

    private enum WYSIWYGTableCellNavigationDirection {
        case forward
        case backward
    }

    private enum WYSIWYGTableCellVerticalNavigationDirection {
        case up
        case down
    }

    private func handleWYSIWYGTableCellSoftBreak(in textView: NSTextView) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display == textView.string,
              !textView.hasMarkedText() else {
            return false
        }

        flushPendingPlainTypingBatch(reason: "tableCellSoftBreak", textView: textView)
        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        guard let edit = MarkdownTableEditingRules.insertCellSoftBreakEdit(
            for: currentState.storage,
            selectedRange: sourceSelection
        ) else {
            return false
        }

        selectionEntryOrigin = .keyboard
        return applyWYSIWYGStorageEdit(
            edit,
            to: textView,
            checksShouldChange: false,
            actionName: "Insert Table Cell Line Break",
            reassertSelectionAsync: true,
            preservesTouchedSourceReveal: true,
            suppressesTransientTypingReveal: true
        )
    }

    private func handleWYSIWYGTableCellNavigation(
        _ direction: WYSIWYGTableCellNavigationDirection,
        in textView: NSTextView
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg,
              currentState.display == textView.string,
              !textView.hasMarkedText() else {
            return false
        }

        flushPendingPlainTypingBatch(reason: "tableCellNavigation", textView: textView)
        let displayLength = (textView.string as NSString).length
        let displaySelection = clampedCommandRange(textView.selectedRange(), inLength: displayLength)
        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        let edit: MarkdownTextEdit?
        switch direction {
        case .forward:
            edit = MarkdownTableEditingRules.nextCellEdit(
                for: currentState.storage,
                selectedRange: sourceSelection
            )
        case .backward:
            edit = MarkdownTableEditingRules.previousCellEdit(
                for: currentState.storage,
                selectedRange: sourceSelection
            )
        }
        guard let edit else { return false }

        selectionEntryOrigin = .keyboard
        if edit.range.length == 0, edit.replacement.isEmpty {
            return applyWYSIWYGSourceSelection(
                edit.selectedRange,
                entryOrigin: .keyboard,
                to: textView
            )
        }
        return applyWYSIWYGStorageEdit(
            edit,
            to: textView,
            checksShouldChange: false,
            actionName: direction == .forward ? "Move to Next Table Cell" : "Move to Previous Table Cell",
            reassertSelectionAsync: true,
            suppressesTransientTypingReveal: true
        )
    }

    private func handleWYSIWYGTableCellVerticalBoundaryNavigation(
        _ direction: WYSIWYGTableCellVerticalNavigationDirection,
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
        guard displaySelection.length == 0 else { return false }

        let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
        guard sourceSelection.length == 0 else { return false }
        let parsed: ParsedDocument = editorSession.state.sourceText == currentState.storage
            ? MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
            : parsedDocument(for: currentState.storage)
        guard let context = MarkdownTableEditingRules.context(in: parsed.document, selectedRange: sourceSelection),
              let tableToken = parsed.tokens.first(where: { $0.kind == .table && $0.range == context.tableRange }),
              let structure = MarkdownTokenizer.tableStructure(from: tableToken, in: currentState.storage) else {
            return false
        }

        let currentCellRange = tableCellRange(
            for: context,
            sourceSelection: sourceSelection,
            sourceText: currentState.storage,
            parsed: parsed
        )
        let cells = structure.rows.flatMap(\.cells)
        guard let currentCell = cells.first(where: { cell in
            if let currentCellRange, cell.contentRange == currentCellRange {
                return true
            }
            return cell.rowIndex == context.selectedRowIndex
                && cell.columnIndex == context.selectedColumnIndex
        }) else {
            return false
        }

        let layouts = renderedTableLayouts(
            forTableRange: context.tableRange,
            displayState: currentState,
            in: textView
        )
        guard !layouts.isEmpty,
              let currentFrame = renderedTableCellFrame(
                  matchingSourceRange: currentCell.contentRange,
                  in: layouts
              ),
              let currentContentOffset = RenderedTableLayout.contentOffset(
                  forSourceLocation: sourceSelection.location,
                  in: currentFrame.cell,
                  sourceText: currentState.storage
              ) else {
            return false
        }

        let targetSelection: NSRange
        var targetDebug = "none"
        if !renderedTableCellVerticalNavigationIsAtBoundary(
            direction,
            contentOffset: currentContentOffset,
            in: currentFrame
        ) {
            // The cell wraps onto several lines of its own. Those are crossed
            // first, keeping the column the way the row change below does.
            guard let lineSelection = renderedTableCellLineNavigationSelection(
                fromContentOffset: currentContentOffset,
                in: currentFrame,
                sourceText: currentState.storage,
                direction: direction
            ) else {
                return false
            }
            targetSelection = lineSelection
            targetDebug = "sameCellLine"
        } else if let targetCell = renderedTableVerticalNavigationTargetCell(
            from: currentCell,
            in: cells,
            direction: direction
        ) {
            targetSelection = renderedTableVerticalNavigationSelection(
                fromContentOffset: currentContentOffset,
                currentFrame: currentFrame,
                targetCell: targetCell,
                layouts: layouts,
                sourceText: currentState.storage,
                direction: direction
            )
            targetDebug = "row\(targetCell.rowIndex)col\(targetCell.columnIndex) cell=\(debugRange(targetCell.contentRange))"
        } else {
            let sourceLength = (currentState.storage as NSString).length
            switch direction {
            case .up:
                targetSelection = NSRange(location: max(0, context.tableRange.location - 1), length: 0)
                targetDebug = "beforeTable table=\(debugRange(context.tableRange))"
            case .down:
                targetSelection = NSRange(location: min(sourceLength, NSMaxRange(context.tableRange) + 1), length: 0)
                targetDebug = "afterTable table=\(debugRange(context.tableRange))"
            }
        }

        selectionEntryOrigin = .keyboard
        markdownEditorLogger.debug(
            "WYSIWYG table cell vertical navigation. direction=\(direction == .up ? "up" : "down", privacy: .public), displaySelection=\(self.debugRange(displaySelection), privacy: .public), sourceSelection=\(self.debugRange(sourceSelection), privacy: .public), current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(self.debugRange(currentCell.contentRange), privacy: .public), target=\(targetDebug, privacy: .public), targetSelection=\(self.debugRange(targetSelection), privacy: .public), tableLayoutGroupCount=\(layouts.count, privacy: .public), tableLayoutID=\(layouts.map(\.layoutID).joined(separator: "|"), privacy: .public)"
        )
        return applyWYSIWYGSourceSelection(
            targetSelection,
            entryOrigin: .keyboard,
            to: textView
        )
    }

    private func renderedTableCellFrame(
        matchingSourceRange sourceRange: NSRange,
        in layouts: [RenderedTableLayout]
    ) -> RenderedTableLayout.CellFrame? {
        layouts
            .flatMap(\.rowFrames)
            .flatMap(\.cellFrames)
            .first { frame in
                guard let cellSourceRange = frame.cell.sourceRange else { return false }
                return cellSourceRange.location == sourceRange.location
                    && cellSourceRange.length == sourceRange.length
            }
    }

    private func renderedTableCellVerticalNavigationIsAtBoundary(
        _ direction: WYSIWYGTableCellVerticalNavigationDirection,
        contentOffset: Int,
        in cellFrame: RenderedTableLayout.CellFrame
    ) -> Bool {
        let fragments = cellFrame.cell.lineFragments
        guard !fragments.isEmpty else { return true }
        let clampedOffset = min(max(0, contentOffset), cellFrame.cell.content.length)
        let lineIndex = fragments.lastIndex { fragment in
            clampedOffset >= fragment.characterRange.location
                && clampedOffset <= fragment.maxCharacterLocation
        } ?? fragments.indices.last
        guard let lineIndex else { return true }
        switch direction {
        case .up:
            return lineIndex == fragments.startIndex
        case .down:
            return lineIndex == fragments.index(before: fragments.endIndex)
        }
    }

    private func renderedTableCellLineNavigationSelection(
        fromContentOffset currentContentOffset: Int,
        in cellFrame: RenderedTableLayout.CellFrame,
        sourceText: String,
        direction: WYSIWYGTableCellVerticalNavigationDirection
    ) -> NSRange? {
        let fragments = cellFrame.cell.lineFragments
        let clampedOffset = min(max(0, currentContentOffset), cellFrame.cell.content.length)
        let currentIndex = fragments.lastIndex {
            clampedOffset >= $0.characterRange.location && clampedOffset <= $0.maxCharacterLocation
        } ?? fragments.indices.last
        guard let currentIndex,
              fragments.indices.contains(currentIndex),
              let currentCaretRect = RenderedTableLayout.caretRect(
                  forContentOffset: currentContentOffset,
                  in: cellFrame
              ) else {
            return nil
        }
        let targetIndex = direction == .up
            ? fragments.index(before: currentIndex)
            : fragments.index(after: currentIndex)
        guard fragments.indices.contains(targetIndex) else { return nil }
        let targetContentOffset = RenderedTableLayout.characterOffset(
            in: cellFrame,
            at: CGPoint(
                x: currentCaretRect.minX,
                y: cellFrame.drawRect.minY + fragments[targetIndex].lineRect.midY
            )
        )
        guard let targetSourceLocation = RenderedTableLayout.sourceLocation(
            forContentOffset: targetContentOffset,
            in: cellFrame.cell,
            sourceText: sourceText
        ) else {
            return nil
        }
        guard let cellSourceRange = cellFrame.cell.sourceRange else {
            return NSRange(location: targetSourceLocation, length: 0)
        }
        return NSRange(
            location: min(max(cellSourceRange.location, targetSourceLocation), NSMaxRange(cellSourceRange)),
            length: 0
        )
    }

    private func renderedTableVerticalNavigationTargetCell(
        from currentCell: MarkdownTableCell,
        in cells: [MarkdownTableCell],
        direction: WYSIWYGTableCellVerticalNavigationDirection
    ) -> MarkdownTableCell? {
        let sameColumnCells = cells
            .filter { $0.columnIndex == currentCell.columnIndex }
            .sorted {
                if $0.rowIndex != $1.rowIndex {
                    return $0.rowIndex < $1.rowIndex
                }
                return $0.contentRange.location < $1.contentRange.location
            }
        guard let currentIndex = sameColumnCells.firstIndex(where: {
            $0.rowIndex == currentCell.rowIndex
                && $0.columnIndex == currentCell.columnIndex
                && $0.contentRange == currentCell.contentRange
        }) else {
            return nil
        }
        switch direction {
        case .up:
            guard currentIndex > sameColumnCells.startIndex else { return nil }
            return sameColumnCells[sameColumnCells.index(before: currentIndex)]
        case .down:
            let nextIndex = sameColumnCells.index(after: currentIndex)
            guard nextIndex < sameColumnCells.endIndex else { return nil }
            return sameColumnCells[nextIndex]
        }
    }

    private func renderedTableVerticalNavigationSelection(
        fromContentOffset currentContentOffset: Int,
        currentFrame: RenderedTableLayout.CellFrame,
        targetCell: MarkdownTableCell,
        layouts: [RenderedTableLayout],
        sourceText: String,
        direction: WYSIWYGTableCellVerticalNavigationDirection
    ) -> NSRange {
        guard let currentCaretRect = RenderedTableLayout.caretRect(
            forContentOffset: currentContentOffset,
            in: currentFrame
        ),
              let targetFrame = renderedTableCellFrame(
                  matchingSourceRange: targetCell.contentRange,
                  in: layouts
              ),
              let targetLine = direction == .up
                ? targetFrame.cell.lineFragments.last
                : targetFrame.cell.lineFragments.first else {
            let fallbackLocation = direction == .up
                ? NSMaxRange(targetCell.contentRange)
                : targetCell.contentRange.location
            return NSRange(location: fallbackLocation, length: 0)
        }
        let targetPoint = CGPoint(
            x: currentCaretRect.minX,
            y: targetFrame.drawRect.minY + targetLine.lineRect.midY
        )
        let targetContentOffset = RenderedTableLayout.characterOffset(
            in: targetFrame,
            at: targetPoint
        )
        let targetSourceLocation = RenderedTableLayout.sourceLocation(
            forContentOffset: targetContentOffset,
            in: targetFrame.cell,
            sourceText: sourceText
        ) ?? targetCell.contentRange.location
        return NSRange(
            location: min(max(targetCell.contentRange.location, targetSourceLocation), NSMaxRange(targetCell.contentRange)),
            length: 0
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

    private enum WYSIWYGSourceMovementAdjustment {
        case none
        case leftHiddenTableSyntaxToCellContent
        case leftCellStartToPreviousCellEnd
        case leftCellStartToBeforeTable
        case rightCellEndToNextCellStart
        case rightCellEndToAfterTable
    }

    private struct WYSIWYGSourceMovementTarget {
        let selection: NSRange
        let debugSummary: String
        let requiresDisplayRefresh: Bool
        let adjustment: WYSIWYGSourceMovementAdjustment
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

    private func recordsKeyboardNavigation(selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveLeft(_:)),
             #selector(NSResponder.moveBackward(_:)),
             #selector(NSResponder.moveRight(_:)),
             #selector(NSResponder.moveForward(_:)),
             #selector(NSResponder.moveUp(_:)),
             #selector(NSResponder.moveDown(_:)),
             #selector(NSResponder.moveToBeginningOfLine(_:)),
             #selector(NSResponder.moveToEndOfLine(_:)),
             #selector(NSResponder.moveToBeginningOfDocument(_:)),
             #selector(NSResponder.moveToEndOfDocument(_:)):
            return true
        default:
            return false
        }
    }

    private func recordKeyboardCommand(_ selector: Selector, event: NSEvent?) {
        guard event?.type == .keyDown else { return }
        lastKeyboardCommandSelectorName = NSStringFromSelector(selector)
        lastKeyboardCommandKeyCode = event?.keyCode
        lastKeyboardCommandCharacters = event?.charactersIgnoringModifiers ?? event?.characters
        lastKeyboardCommandRecordedAt = CFAbsoluteTimeGetCurrent()
        if recordsKeyboardNavigation(selector: selector) {
            lastKeyboardNavigationAt = Date()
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
        let defaultTargetLocation: Int

        switch command {
        case .left:
            defaultTargetLocation = displaySelection.length > 0 || sourceSelection.length > 0
                ? currentLocation
                : max(0, currentLocation - 1)
        case .right:
            defaultTargetLocation = displaySelection.length > 0 || sourceSelection.length > 0
                ? currentEnd
                : min(sourceLength, currentEnd + 1)
        case .lineStart:
            defaultTargetLocation = sourceLineRange(containing: currentLocation, in: sourceText).location
        case .lineEnd:
            defaultTargetLocation = sourceLineEnd(containing: currentLocation, in: sourceText)
        case .documentStart:
            defaultTargetLocation = 0
        case .documentEnd:
            defaultTargetLocation = sourceLength
        }

        let commandName: String = {
            switch command {
            case .left: return "left"
            case .right: return "right"
            case .lineStart: return "lineStart"
            case .lineEnd: return "lineEnd"
            case .documentStart: return "documentStart"
            case .documentEnd: return "documentEnd"
            }
        }()
        selectionEntryOrigin = .keyboard
        lastKeyboardNavigationAt = Date()
        let defaultTargetSelection = NSRange(location: defaultTargetLocation, length: 0)
        let target = tableBoundaryAdjustedSourceMovementTarget(
            command: command,
            defaultSelection: defaultTargetSelection,
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            sourceText: currentState.storage,
            currentState: currentState
        )
        let targetSourceSelection = target.selection
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceMovement.before.\(commandName)",
            textView: textView,
            selection: displaySelection,
            sourceSelection: sourceSelection,
            force: true
        )
        markdownEditorLogger.debug(
            "WYSIWYG keyboard source movement. command=\(commandName, privacy: .public), displaySelection=\(self.debugRange(displaySelection), privacy: .public), sourceSelection=\(self.debugRange(sourceSelection), privacy: .public), currentLocation=\(currentLocation, privacy: .public), currentEnd=\(currentEnd, privacy: .public), defaultTargetSourceSelection=\(self.debugRange(defaultTargetSelection), privacy: .public), targetSourceSelection=\(self.debugRange(targetSourceSelection), privacy: .public), tableBoundaryAdjustment=\(target.debugSummary, privacy: .public), requiresDisplayRefresh=\(target.requiresDisplayRefresh, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
        )
        if !target.requiresDisplayRefresh,
           let fastDisplaySelection = wysiwygKeyboardMovementDisplaySelectionIfSafe(
            targetSourceSelection,
            currentDisplaySelection: displaySelection,
            displayState: currentState
        ) {
            textView.setSelectedRangeIfNeeded(fastDisplaySelection)
            previousCaretLocation = fastDisplaySelection.location
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceMovement.fastAfterSet.\(commandName)",
                textView: textView,
                selection: fastDisplaySelection,
                sourceSelection: targetSourceSelection,
                force: true
            )
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.logKeyboardNavigationVisibilityProbe(
                    stage: "sourceMovement.fastNextRunLoop.\(commandName)",
                    textView: textView,
                    selection: textView.selectedRange(),
                    force: true
                )
            }
            return true
        }
        if (target.adjustment == .rightCellEndToAfterTable
            || target.adjustment == .leftHiddenTableSyntaxToCellContent),
           let immediateDisplaySelection = wysiwygKeyboardMovementDisplaySelectionIfSafe(
            targetSourceSelection,
            currentDisplaySelection: displaySelection,
            displayState: currentState
           ) {
            (textView as? NativeTextView)?.suppressAutoRevealOnce = true
            isProgrammaticEdit = true
            let setResult = textView.setSelectedRangeIfNeeded(immediateDisplaySelection)
            isProgrammaticEdit = false
            if setResult == .applied {
                previousCaretLocation = immediateDisplaySelection.location
            }
            let parsedForImmediate: ParsedDocument = editorSession.state.sourceText == currentState.storage
                ? MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
                : parsedDocument(for: currentState.storage)
            let immediateInteractionState = transitionWYSIWYGInteractionState(
                sourceText: currentState.storage,
                displaySelection: immediateDisplaySelection,
                sourceSelection: targetSourceSelection,
                parsed: parsedForImmediate,
                reason: .keyboardInput,
                entryOrigin: .keyboard
            )
            markdownEditorLogger.debug(
                "WYSIWYG keyboard source movement immediate display selection. command=\(commandName, privacy: .public), result=\(String(describing: setResult), privacy: .public), displaySelection=\(self.debugRange(immediateDisplaySelection), privacy: .public), sourceSelection=\(self.debugRange(targetSourceSelection), privacy: .public), immediateInteractionState=\(immediateInteractionState.description, privacy: .public), tableBoundaryAdjustment=\(target.debugSummary, privacy: .public), \(self.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public)"
            )
            logKeyboardNavigationVisibilityProbe(
                stage: "sourceMovement.immediateSelection.\(commandName)",
                textView: textView,
                selection: immediateDisplaySelection,
                sourceSelection: targetSourceSelection,
                force: true
            )
        }
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceMovement.fallbackBeforeApply.\(commandName)",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: targetSourceSelection,
            force: true
        )
        let applied = applyWYSIWYGSourceSelection(
            targetSourceSelection,
            entryOrigin: .keyboard,
            to: textView
        )
        logKeyboardNavigationVisibilityProbe(
            stage: "sourceMovement.fallbackAfterApply.\(commandName)",
            textView: textView,
            selection: textView.selectedRange(),
            sourceSelection: targetSourceSelection,
            force: true
        )
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.logKeyboardNavigationVisibilityProbe(
                stage: "sourceMovement.fallbackNextRunLoop.\(commandName)",
                textView: textView,
                selection: textView.selectedRange(),
                force: true
            )
        }
        return applied
    }

    private func tableBoundaryAdjustedSourceMovementTarget(
        command: WYSIWYGSourceMovementCommand,
        defaultSelection: NSRange,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        sourceText: String,
        currentState: MarkdownDisplayState
    ) -> WYSIWYGSourceMovementTarget {
        let noAdjustment = WYSIWYGSourceMovementTarget(
            selection: defaultSelection,
            debugSummary: "none",
            requiresDisplayRefresh: false,
            adjustment: .none
        )
        guard displaySelection.length == 0,
              sourceSelection.length == 0,
              command == .left || command == .right else {
            return noAdjustment
        }

        let parsed: ParsedDocument = editorSession.state.sourceText == currentState.storage
            ? MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
            : parsedDocument(for: sourceText)
        guard let context = MarkdownTableEditingRules.context(in: parsed.document, selectedRange: sourceSelection),
              let tableToken = parsed.tokens.first(where: { $0.kind == .table && $0.range == context.tableRange }),
              let structure = MarkdownTokenizer.tableStructure(from: tableToken, in: sourceText) else {
            return noAdjustment
        }

        let cells = structure.rows.flatMap(\.cells)
            .sorted {
                if $0.contentRange.location != $1.contentRange.location {
                    return $0.contentRange.location < $1.contentRange.location
                }
                return $0.contentRange.length < $1.contentRange.length
            }
        guard !cells.isEmpty else { return noAdjustment }

        let currentCellRange = tableCellRange(
            for: context,
            sourceSelection: sourceSelection,
            sourceText: sourceText,
            parsed: parsed
        )
        let currentCell = cells.first { cell in
            if let currentCellRange, cell.contentRange == currentCellRange {
                return true
            }
            return cell.rowIndex == context.selectedRowIndex
                && cell.columnIndex == context.selectedColumnIndex
        }
        guard let currentCell,
              let currentIndex = cells.firstIndex(where: {
                  $0.rowIndex == currentCell.rowIndex
                      && $0.columnIndex == currentCell.columnIndex
                      && $0.contentRange == currentCell.contentRange
              }) else {
            return noAdjustment
        }

        let sourceLength = (sourceText as NSString).length
        let sourceLocation = sourceSelection.location
        switch command {
        case .left:
            if sourceLocation > NSMaxRange(currentCell.contentRange),
               sourceLocation <= NSMaxRange(context.tableRange) {
                let adjustedLocation = max(
                    currentCell.contentRange.location,
                    NSMaxRange(currentCell.contentRange) - 1
                )
                let adjusted = NSRange(location: adjustedLocation, length: 0)
                return WYSIWYGSourceMovementTarget(
                    selection: adjusted,
                    debugSummary: "leftHiddenTableSyntaxToCellContent current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(debugRange(currentCell.contentRange)) table=\(debugRange(context.tableRange))",
                    requiresDisplayRefresh: true,
                    adjustment: .leftHiddenTableSyntaxToCellContent
                )
            }
            guard sourceLocation <= currentCell.contentRange.location else {
                return noAdjustment
            }
            if currentIndex > cells.startIndex {
                let previousCell = cells[cells.index(before: currentIndex)]
                let adjusted = NSRange(location: NSMaxRange(previousCell.contentRange), length: 0)
                return WYSIWYGSourceMovementTarget(
                    selection: adjusted,
                    debugSummary: "leftCellStartToPreviousCellEnd current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(debugRange(currentCell.contentRange)) adjacent=row\(previousCell.rowIndex)col\(previousCell.columnIndex) adjacentCell=\(debugRange(previousCell.contentRange))",
                    requiresDisplayRefresh: true,
                    adjustment: .leftCellStartToPreviousCellEnd
                )
            }
            let adjusted = NSRange(location: max(0, context.tableRange.location - 1), length: 0)
            return WYSIWYGSourceMovementTarget(
                selection: adjusted,
                debugSummary: "leftCellStartToBeforeTable current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(debugRange(currentCell.contentRange)) table=\(debugRange(context.tableRange))",
                requiresDisplayRefresh: true,
                adjustment: .leftCellStartToBeforeTable
            )
        case .right:
            guard sourceLocation >= NSMaxRange(currentCell.contentRange) else {
                return noAdjustment
            }
            let nextIndex = cells.index(after: currentIndex)
            if nextIndex < cells.endIndex {
                let nextCell = cells[nextIndex]
                let adjusted = NSRange(location: nextCell.contentRange.location, length: 0)
                return WYSIWYGSourceMovementTarget(
                    selection: adjusted,
                    debugSummary: "rightCellEndToNextCellStart current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(debugRange(currentCell.contentRange)) adjacent=row\(nextCell.rowIndex)col\(nextCell.columnIndex) adjacentCell=\(debugRange(nextCell.contentRange))",
                    requiresDisplayRefresh: true,
                    adjustment: .rightCellEndToNextCellStart
                )
            }
            let tableEnd = NSMaxRange(context.tableRange)
            let afterTableLocation = min(sourceLength, max(defaultSelection.location, tableEnd + 1))
            let adjusted = NSRange(location: afterTableLocation, length: 0)
            return WYSIWYGSourceMovementTarget(
                selection: adjusted,
                debugSummary: "rightCellEndToAfterTable current=row\(currentCell.rowIndex)col\(currentCell.columnIndex) cell=\(debugRange(currentCell.contentRange)) table=\(debugRange(context.tableRange)) afterTableLocation=\(afterTableLocation)",
                requiresDisplayRefresh: true,
                adjustment: .rightCellEndToAfterTable
            )
        case .lineStart, .lineEnd, .documentStart, .documentEnd:
            return noAdjustment
        }
    }

    private func wysiwygKeyboardMovementDisplaySelectionIfSafe(
        _ sourceSelection: NSRange,
        currentDisplaySelection: NSRange,
        displayState: MarkdownDisplayState
    ) -> NSRange? {
        let displaySelection = displayState.displayRange(forStorageRange: sourceSelection)
        let displayLength = (displayState.display as NSString).length
        let safeSelection = clampedCommandRange(displaySelection, inLength: displayLength)
        guard safeSelection != currentDisplaySelection else {
            return nil
        }
        guard displayState.sourcePreviewSegment(containingDisplayLocation: safeSelection.location) == nil else {
            return nil
        }
        return safeSelection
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
        guard !textView.hasMarkedText() else { return false }
        let currentEvent = NSApplication.shared.currentEvent
        recordKeyboardCommand(commandSelector, event: currentEvent)
        if currentEvent?.type == .keyDown {
            selectionEntryOrigin = .keyboard
            beginWYSIWYGKeyboardNavigationTrace(
                commandSelector: commandSelector,
                event: currentEvent,
                textView: textView
            )
        }
        if commandSelector == Selector(("undo:")) {
            return performCoreUndo(in: textView)
        }
        if commandSelector == Selector(("redo:")) {
            return performCoreRedo(in: textView)
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            return collapseWYSIWYGEditingState(reason: .escape, textView: textView)
        }
        if configuration.editingMode == .source,
           normalizeSourceTextStorageIfNeeded(textView, reason: "command") {
            return true
        }
        if commandSelector == #selector(NSText.selectAll(_:)) {
            selectionEntryOrigin = .explicitCommand
            let displayLength = (textView.string as NSString).length
            textView.setSelectedRangeIfNeeded(NSRange(location: 0, length: displayLength))
            return true
        }
        if let sourceMovementCommand = wysiwygSourceMovementCommand(for: commandSelector),
           handleWYSIWYGSourceMovement(sourceMovementCommand, in: textView) {
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            if handleWYSIWYGTableCellVerticalBoundaryNavigation(.up, in: textView) {
                return true
            }
            if handleSourcePreviewVerticalMovement(direction: .up, in: textView) {
                return true
            }
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            if handleWYSIWYGTableCellVerticalBoundaryNavigation(.down, in: textView) {
                return true
            }
            if handleSourcePreviewVerticalMovement(direction: .down, in: textView) {
                return true
            }
        }
        if isNewlineCommand(commandSelector),
           handleNewlineCommand(in: textView) {
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)),
           handleWYSIWYGTableCellNavigation(.forward, in: textView) {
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
                if activatePreviousTableCellSourceForLineStartBackspace(
                    textView: textView,
                    affectedCharRange: affectedDisplayRange,
                    replacementString: nil
                ) {
                    return true
                }
                if activatePreviousSourceRevealForLineStartBackspace(
                    textView: textView,
                    affectedCharRange: affectedDisplayRange,
                    replacementString: nil
                ) {
                    return true
                }
                // Backspace at the start of a list item's text outdents or unlists it
                // instead of deleting the marker one character at a time.
                if let storageText = displayState?.storage,
                   let listEdit = MarkdownTypingRules.listItemStartBackspaceEdit(
                       for: storageText,
                       selectedRange: storageSelectionRange(forDisplaySelection: displaySelection),
                       configuration: configuration.coreConfiguration
                   ) {
                    _ = applyWYSIWYGStorageEdit(
                        listEdit,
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
            if handleWYSIWYGTableCellNavigation(.backward, in: textView) {
                return true
            }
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

        textView.setSelectedRangeIfNeeded(clampedCommandRange(adjustedSelection, inLength: displayLength))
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
        textView.setSelectedRangeIfNeeded(adjustedSelection)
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
        textView.setSelectedRangeIfNeeded(NSRange(location: caretLocation, length: 0))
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
        textView.setSelectedRangeIfNeeded(NSRange(location: caretLocation, length: 0))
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
        let selectionContext = editorSession.selectionContext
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
                    textView.setSelectedRangeIfNeeded(NSRange(location: max(0, caretLoc - 1), length: 0))
                    return true
                } else {
                    var removeCount = 0
                    for ch in wsString {
                        if ch == " " && removeCount < 2 { removeCount += 1 } else { break }
                    }
                    if removeCount == 0 { removeCount = min(2, wsRangeLocal.length) }
                    MarkdownLists.performEdit(textView, replace: NSRange(location: wsDocStart, length: removeCount), with: "")
                    textView.setSelectedRangeIfNeeded(NSRange(location: max(0, caretLoc - removeCount), length: 0))
                    return true
                }
            } else {
                return true
            }
        }

        if line.hasPrefix("\t") {
            MarkdownLists.performEdit(textView, replace: NSRange(location: lineRange.location, length: 1), with: "")
            textView.setSelectedRangeIfNeeded(NSRange(location: max(0, caretLoc - 1), length: 0))
            return true
        }
        return false
    }

}
