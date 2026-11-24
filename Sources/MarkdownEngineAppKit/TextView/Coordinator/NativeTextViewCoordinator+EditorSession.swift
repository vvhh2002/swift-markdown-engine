//
//  NativeTextViewCoordinator+EditorSession.swift
//  MarkdownEngineAppKit
//
//  Bridges the legacy NSTextView coordinator to the model-first core
//  EditorSession while the native adapter is being incrementally reduced.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    @discardableResult
    func syncEditorSession(
        storageText: String,
        displayState: MarkdownDisplayState?,
        displaySelection: NSRange?,
        composition: EditorCompositionState? = nil
    ) -> EditorState {
        let effectiveDisplayState = displayState?.storage == storageText ? displayState : nil
        let selection = storageSelection(
            forDisplaySelection: displaySelection,
            displayState: effectiveDisplayState,
            storageLength: (storageText as NSString).length
        )
        let state = editorSession.replaceExternalState(
            documentId: documentId ?? "default",
            text: storageText,
            configuration: configuration.coreConfiguration,
            selectedStorageRange: selection,
            composition: composition
        )
        guard let effectiveDisplayState else {
            return state
        }
        let presentationState = editorSession.replacePresentationState(
            displayState: effectiveDisplayState,
            activeTokenIndices: state.activeTokenIndices,
            selectedStorageRange: selection
        )
        return presentationState
    }

    @discardableResult
    func installPrecomputedEditorPresentationState(
        storageText: String,
        parsedDocument: MarkdownParsedDocument,
        displayState: MarkdownDisplayState,
        selectedStorageRange: NSRange,
        activeTokenIndices: Set<Int>,
        composition: EditorCompositionState? = nil
    ) -> EditorState {
        if editorSession.state.sourceText == storageText {
            return editorSession.replacePresentationState(
                displayState: displayState,
                activeTokenIndices: activeTokenIndices,
                selectedStorageRange: selectedStorageRange
            )
        }

        return editorSession.replacePrecomputedExternalState(
            documentId: documentId ?? editorSession.state.documentId,
            text: storageText,
            parsedDocument: parsedDocument,
            displayState: displayState,
            selectedStorageRange: selectedStorageRange,
            activeTokenIndices: activeTokenIndices,
            composition: composition
        )
    }

    @discardableResult
    func dispatchEditorTextEdit(
        _ edit: MarkdownTextEdit,
        source: EditorCommandSource,
        storageText: String,
        displayState: MarkdownDisplayState?,
        displaySelection: NSRange?
    ) -> EditorTransactionResult {
        let effectiveDisplayState = displayState?.storage == storageText ? displayState : nil
        let selectedStorageRange: NSRange?
        if let displaySelection {
            selectedStorageRange = storageSelection(
                forDisplaySelection: displaySelection,
                displayState: effectiveDisplayState,
                storageLength: (storageText as NSString).length
            )
        } else {
            selectedStorageRange = nil
        }
        if needsEditorSessionSync(storageText: storageText, displayState: effectiveDisplayState)
            || (selectedStorageRange != nil && editorSession.state.selection.storageRange != selectedStorageRange) {
            syncEditorSession(
                storageText: storageText,
                displayState: effectiveDisplayState,
                displaySelection: displaySelection
            )
        }
        return editorSession.dispatch(.applyTextEdit(edit, source: source))
    }

    func nativeTextEdit(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String
    ) -> (edit: MarkdownTextEdit, storageText: String) {
        let sourceText = styleSourceText(for: textView.string)
        let storageRange = storageSelectionRange(forDisplaySelection: affectedDisplayRange)
        let replacementLength = (replacement as NSString).length
        let selectedRange = NSRange(
            location: storageRange.location + replacementLength,
            length: 0
        )
        return (
            MarkdownTextEdit(
                range: storageRange,
                replacement: replacement,
                selectedRange: selectedRange
            ),
            sourceText
        )
    }

    @discardableResult
    func applyNativeTextEdit(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String,
        source: EditorCommandSource = .typing,
        reason: String = "nativeTextEdit",
        preservesTouchedSourceReveal: Bool = false,
        inputTraceID: Int? = nil
    ) -> Bool {
        guard textView.undoManager?.isUndoing != true,
              textView.undoManager?.isRedoing != true else {
            return false
        }
        let shouldTraceNativeEdit = configuration.editingMode == .wysiwyg
            && (inputTraceID != nil || reason == "typing")
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        var nativeTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
        var nativeResult: Bool?
        func markNativePhase(_ name: String) {
            guard shouldTraceNativeEdit else { return }
            nativeTimer.mark(name)
        }
        defer {
            if shouldTraceNativeEdit,
               nativeTimer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 8) {
                markdownEditorLogger.debug(
                    "WYSIWYG native text edit phases. traceID=\(traceLabel, privacy: .public), reason=\(reason, privacy: .public), totalMS=\(nativeTimer.totalMS, privacy: .public), phases=\(nativeTimer.phaseSummary(), privacy: .public), result=\(String(describing: nativeResult), privacy: .public), replacementLength=\((replacement as NSString).length, privacy: .public), affected=(\(affectedDisplayRange.location, privacy: .public), \(affectedDisplayRange.length, privacy: .public)), preservesTouchedSourceReveal=\(preservesTouchedSourceReveal, privacy: .public)"
                )
            }
        }

        let nativeEdit = nativeTextEdit(
            textView: textView,
            affectedDisplayRange: affectedDisplayRange,
            replacement: replacement
        )
        markNativePhase("nativeTextEdit")
        if preservesTouchedSourceReveal,
           configuration.editingMode == .wysiwyg,
           displayState?.mode == .wysiwyg {
            nativeResult = applyWYSIWYGStorageEdit(
                nativeEdit.edit,
                to: textView,
                checksShouldChange: false,
                reassertSelectionAsync: true,
                preservesTouchedSourceReveal: true,
                inputTraceID: inputTraceID
            )
            markNativePhase("applyTouchedSourceRevealStorageEdit")
            return nativeResult ?? false
        }
        let result = dispatchEditorTextEdit(
            nativeEdit.edit,
            source: source,
            storageText: nativeEdit.storageText,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        markNativePhase("dispatchEditorTextEdit")
        let revealPolicy: MarkdownCaretRevealPolicy? = replacement.count > 1 ? .center : nil
        nativeResult = applyEditorSessionResult(
            result,
            to: textView,
            reason: reason,
            revealPolicy: revealPolicy,
            inputTraceID: inputTraceID
        )
        markNativePhase("applyEditorSessionResult")
        return nativeResult ?? false
    }

    @discardableResult
    func updateEditorSessionSelection(
        displaySelection: NSRange,
        storageText: String,
        displayState: MarkdownDisplayState?
    ) -> EditorTransactionResult {
        let effectiveDisplayState = displayState?.storage == storageText ? displayState : nil
        if needsEditorSessionSync(storageText: storageText, displayState: effectiveDisplayState) {
            syncEditorSession(
                storageText: storageText,
                displayState: effectiveDisplayState,
                displaySelection: displaySelection
            )
        }
        let storageSelection = storageSelection(
            forDisplaySelection: displaySelection,
            displayState: effectiveDisplayState,
            storageLength: (storageText as NSString).length
        )
        let selection = EditorSelection.storage(
            storageSelection,
            displayState: editorSession.state.displayState
        )
        return editorSession.dispatch(.setSelection(selection, source: .selection))
    }

    func needsEditorSessionSync(
        storageText: String,
        displayState: MarkdownDisplayState?
    ) -> Bool {
        guard editorSession.state.sourceText == storageText else { return true }
        if let displayState {
            return editorSession.state.displayState != displayState
        }
        return editorSession.state.displayState.mode != configuration.coreConfiguration.editingMode
            || editorSession.state.displayState.storage != storageText
    }

    @discardableResult
    func updateEditorComposition(
        markedText: String,
        replacementDisplayRange: NSRange,
        markedSelection: NSRange,
        textView: NSTextView,
        committing: Bool = false
    ) -> EditorTransactionResult {
        let storageText = displayState?.storage ?? styleSourceText(for: textView.string)
        let state = syncEditorSession(
            storageText: storageText,
            displayState: displayState,
            displaySelection: replacementDisplayRange
        )
        let compositionSession = MarkdownInputCompositionSession(
            displayLength: (state.displayState.display as NSString).length,
            storageLength: (state.sourceText as NSString).length,
            displayState: state.displayState
        )
        var composition = compositionSession.editorCompositionState(
            markedText: markedText,
            replacementDisplayRange: replacementDisplayRange,
            markedSelection: markedSelection,
        )
        composition.isCommitting = committing
        return editorSession.dispatch(.updateComposition(composition))
    }

    func performCoreUndo(in textView: NSTextView) -> Bool {
        guard editorSession.canUndo else { return false }
        syncEditorSession(
            storageText: styleSourceText(for: textView.string),
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        let result = editorSession.undo()
        return applyEditorSessionResult(result, to: textView, reason: "coreUndo")
    }

    func performCoreRedo(in textView: NSTextView) -> Bool {
        guard editorSession.canRedo else { return false }
        syncEditorSession(
            storageText: styleSourceText(for: textView.string),
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        let result = editorSession.redo()
        return applyEditorSessionResult(result, to: textView, reason: "coreRedo")
    }

    @discardableResult
    func applySourcePasteFastPathEdit(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String,
        context: NativeTextView.SourcePasteFastPathContext
    ) -> Bool {
        let totalStart = CFAbsoluteTimeGetCurrent()
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.fastPath.begin")
        guard configuration.editingMode == .source,
              textView.undoManager?.isUndoing != true,
              textView.undoManager?.isRedoing != true else {
            (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.fastPath.rejected.modeOrUndo")
            return false
        }
        let sourceSnapshotStart = CFAbsoluteTimeGetCurrent()
        let sourceText = styleSourceText(for: textView.string)
        let sourceSnapshotMS = (CFAbsoluteTimeGetCurrent() - sourceSnapshotStart) * 1_000
        guard editorSession.state.sourceText == sourceText else {
            (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.fastPath.rejected.staleSession")
            markdownEditorLogger.debug(
                "Source paste fast path rejected. reason=staleSession, sourceSnapshotMS=\(sourceSnapshotMS, privacy: .public), textViewLength=\((textView.string as NSString).length, privacy: .public), sessionLength=\((self.editorSession.state.sourceText as NSString).length, privacy: .public)"
            )
            return false
        }

        let replacementLength = (replacement as NSString).length
        let edit = MarkdownTextEdit(
            range: affectedDisplayRange,
            replacement: replacement,
            selectedRange: NSRange(location: affectedDisplayRange.location + replacementLength, length: 0)
        )
        let sessionStart = CFAbsoluteTimeGetCurrent()
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.session.apply.begin")
        let result = editorSession.applySourceFastPathTextEdit(edit, source: .paste)
        guard result.didChangeDocument || result.didChangeSelection else { return false }
        let sessionMS = (CFAbsoluteTimeGetCurrent() - sessionStart) * 1_000
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.session.apply.end")

        let nextState = result.state
        let nextDisplay = nextState.displayState.display
        let displayLength = (nextDisplay as NSString).length
        let selection = clampedEditorRange(nextState.selection.displayRange, length: displayLength)
        let insertedRange = NSRange(
            location: min(affectedDisplayRange.location, displayLength),
            length: min(replacementLength, max(0, displayLength - min(affectedDisplayRange.location, displayLength)))
        )
        let isLargeSourcePaste = context.replacementLength >= 8_000 || context.lineBreakCount >= 200
        let shouldDeferLargeSourcePasteUI = isLargeSourcePaste && textView.enclosingScrollView != nil
        if shouldDeferLargeSourcePasteUI, let nativeTextView = textView as? NativeTextView {
            nativeTextView.deferSourcePasteFrameRecalc(duration: 1.5)
        }

        let applyResult = {
            let applyStart = CFAbsoluteTimeGetCurrent()
            self.isProgrammaticEdit = true
            defer { self.isProgrammaticEdit = false }
            (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.ui.apply.begin")

            self.displayState = nextState.displayState
            self.lastSyncedText = nextState.sourceText
            if shouldDeferLargeSourcePasteUI {
                self.scheduleDeferredSourcePasteBindingPublish(
                    sourceText: nextState.sourceText,
                    expectedDisplayText: nextDisplay,
                    textView: textView,
                    delay: 1.0
                )
            } else {
                self.pendingSourcePasteBindingText = nil
                self.text = nextState.sourceText
            }
            self.activeTokenIndices = []
            self.previousActiveTokenIndices = []

            let displayTextStart = CFAbsoluteTimeGetCurrent()
            AppKitRenderAdapter.applyDisplayText(nextDisplay, to: textView)
            let displayTextMS = (CFAbsoluteTimeGetCurrent() - displayTextStart) * 1_000
            let selectionStart = CFAbsoluteTimeGetCurrent()
            textView.setSelectedRangeIfNeeded(selection)
            let selectionMS = (CFAbsoluteTimeGetCurrent() - selectionStart) * 1_000
            let displayApplyMS = (CFAbsoluteTimeGetCurrent() - applyStart) * 1_000
            let attrsStart = CFAbsoluteTimeGetCurrent()
            self.applyBaseSourceAttributes(to: textView, range: insertedRange)
            let attrsMS = (CFAbsoluteTimeGetCurrent() - attrsStart) * 1_000
            let rulerStart = CFAbsoluteTimeGetCurrent()
            (textView as? NativeTextView)?.invalidateLineNumberRuler()
            let rulerMS = (CFAbsoluteTimeGetCurrent() - rulerStart) * 1_000
            markdownEditorLogger.debug(
                "Source paste fast path UI applied. displayMS=\(displayApplyMS, privacy: .public), applyDisplayTextMS=\(displayTextMS, privacy: .public), selectionMS=\(selectionMS, privacy: .public), attrsMS=\(attrsMS, privacy: .public), rulerInvalidateMS=\(rulerMS, privacy: .public), insertedRange=(\(insertedRange.location, privacy: .public), \(insertedRange.length, privacy: .public))"
            )
            (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.ui.apply.end")
        }

        if let nativeTextView = textView as? NativeTextView {
            nativeTextView.preserveTypingScrollDuringMutation(
                reason: "sourcePasteFastPath",
                applyResult
            )
        } else {
            applyResult()
        }

        if let nativeTextView = textView as? NativeTextView,
           let scrollView = textView.enclosingScrollView {
            nativeTextView.markSourcePasteDiagnostics("coordinator.postUI.overscroll.begin")
            let recalcStart = CFAbsoluteTimeGetCurrent()
            nativeTextView.recalcOverscroll(for: scrollView, debugTag: "sourcePasteFastPath")
            let recalcMS = (CFAbsoluteTimeGetCurrent() - recalcStart) * 1_000
            let clampStart = CFAbsoluteTimeGetCurrent()
            (scrollView as? ClampedScrollView)?.clampToInsets()
            let clampMS = (CFAbsoluteTimeGetCurrent() - clampStart) * 1_000
            let revealRange = NSRange(location: selection.location, length: 0)
            nativeTextView.suppressPointerStaticClickCorrectionUntil = Date().addingTimeInterval(30.0)
            sourcePasteSelectionFastPathUntil = Date().addingTimeInterval(30.0)
            markdownEditorLogger.debug(
                "Source paste caret reveal skipped. reason=largeSourcePaste, selection=(\(revealRange.location, privacy: .public), \(revealRange.length, privacy: .public)), replacementLength=\(context.replacementLength, privacy: .public), lineBreaks=\(context.lineBreakCount, privacy: .public), recalcMS=\(recalcMS, privacy: .public), clampMS=\(clampMS, privacy: .public), scrollY=\(scrollView.contentView.bounds.origin.y, privacy: .public)"
            )
            nativeTextView.markSourcePasteDiagnostics("coordinator.postUI.overscroll.end")
            DispatchQueue.main.async { [weak nativeTextView] in
                guard let nativeTextView,
                      (nativeTextView.string as NSString).length == displayLength else {
                    return
                }
                let currentSelection = nativeTextView.selectedRange()
                guard currentSelection.length > 0,
                      currentSelection.location <= affectedDisplayRange.location,
                      currentSelection.length >= insertedRange.length else {
                    return
                }
                nativeTextView.setSelectedRangeIfNeeded(revealRange)
                markdownEditorLogger.debug(
                    "Source paste selection reasserted. from=(\(currentSelection.location, privacy: .public), \(currentSelection.length, privacy: .public)), to=(\(revealRange.location, privacy: .public), \(revealRange.length, privacy: .public))"
                )
            }
            if shouldDeferLargeSourcePasteUI {
                scheduleDeferredSourcePasteFrameFlush(
                    textView: textView,
                    expectedDisplayLength: displayLength,
                    delay: 1.5
                )
            }
        }
        let undoStart = CFAbsoluteTimeGetCurrent()
        textView.undoManager?.removeAllActions()
        let undoMS = (CFAbsoluteTimeGetCurrent() - undoStart) * 1_000
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.scheduleDeferred.begin")
        scheduleDeferredSourcePasteRefresh(
            textView: textView,
            sourceText: nextState.sourceText,
            displaySelection: selection
        )
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("coordinator.scheduleDeferred.end")
        let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
        markdownEditorLogger.debug(
            "Source paste fast path applied. totalMS=\(totalMS, privacy: .public), sourceSnapshotMS=\(sourceSnapshotMS, privacy: .public), sessionMS=\(sessionMS, privacy: .public), undoMS=\(undoMS, privacy: .public), replacementLength=\(context.replacementLength, privacy: .public), lineBreaks=\(context.lineBreakCount, privacy: .public), documentLength=\((nextState.sourceText as NSString).length, privacy: .public)"
        )
        return true
    }

    private func scheduleDeferredSourcePasteBindingPublish(
        sourceText: String,
        expectedDisplayText: String,
        textView: NSTextView,
        delay: TimeInterval
    ) {
        pendingSourcePasteBindingGeneration += 1
        let generation = pendingSourcePasteBindingGeneration
        pendingSourcePasteBindingText = sourceText
        let sourceLength = (sourceText as NSString).length
        let displayLength = (expectedDisplayText as NSString).length
        (textView as? NativeTextView)?.markSourcePasteDiagnostics("source.binding.publish.scheduled")
        markdownEditorLogger.debug(
            "Source paste binding publish scheduled. delayMS=\(delay * 1_000, privacy: .public), generation=\(generation, privacy: .public), sourceLength=\(sourceLength, privacy: .public), displayLength=\(displayLength, privacy: .public)"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int(delay * 1_000))) { [weak self, weak textView] in
            guard let self else { return }
            guard self.pendingSourcePasteBindingGeneration == generation,
                  self.pendingSourcePasteBindingText == sourceText else {
                return
            }
            let nativeTextView = textView as? NativeTextView
            nativeTextView?.markSourcePasteDiagnostics("source.binding.publish.begin")
            guard let textView,
                  textView.string == expectedDisplayText else {
                self.pendingSourcePasteBindingText = nil
                markdownEditorLogger.debug(
                    "Source paste binding publish skipped. reason=textViewChanged, generation=\(generation, privacy: .public), expectedDisplayLength=\(displayLength, privacy: .public), actualDisplayLength=\(((textView?.string ?? "") as NSString).length, privacy: .public)"
                )
                nativeTextView?.stopSourcePasteDiagnostics(reason: "bindingPublishSkipped")
                return
            }
            let publishStart = CFAbsoluteTimeGetCurrent()
            self.text = sourceText
            self.pendingSourcePasteBindingText = nil
            let publishMS = (CFAbsoluteTimeGetCurrent() - publishStart) * 1_000
            markdownEditorLogger.debug(
                "Source paste binding publish applied. generation=\(generation, privacy: .public), publishMS=\(publishMS, privacy: .public), sourceLength=\(sourceLength, privacy: .public), displayLength=\(displayLength, privacy: .public)"
            )
            nativeTextView?.markSourcePasteDiagnostics("source.binding.publish.end")
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(700)) { [weak nativeTextView] in
                nativeTextView?.stopSourcePasteDiagnostics(reason: "bindingPublished")
            }
        }
    }

    private func scheduleDeferredSourcePasteFrameFlush(
        textView: NSTextView,
        expectedDisplayLength: Int,
        delay: TimeInterval
    ) {
        guard let nativeTextView = textView as? NativeTextView,
              let scrollView = textView.enclosingScrollView else {
            return
        }
        nativeTextView.markSourcePasteDiagnostics("source.frame.flush.scheduled")
        markdownEditorLogger.debug(
            "Source paste frame flush scheduled. delayMS=\(delay * 1_000, privacy: .public), expectedDisplayLength=\(expectedDisplayLength, privacy: .public)"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int(delay * 1_000))) { [weak nativeTextView, weak scrollView] in
            guard let nativeTextView,
                  let scrollView,
                  (nativeTextView.string as NSString).length == expectedDisplayLength else {
                return
            }
            nativeTextView.markSourcePasteDiagnostics("source.frame.flush.begin")
            let flushStart = CFAbsoluteTimeGetCurrent()
            nativeTextView.flushDeferredSourcePasteFrameRecalc(
                for: scrollView,
                debugTag: "sourcePasteDeferredFrame"
            )
            let clampStart = CFAbsoluteTimeGetCurrent()
            (scrollView as? ClampedScrollView)?.clampToInsets()
            markdownEditorLogger.debug(
                "Source paste frame flush applied. totalMS=\((CFAbsoluteTimeGetCurrent() - flushStart) * 1_000, privacy: .public), clampMS=\((CFAbsoluteTimeGetCurrent() - clampStart) * 1_000, privacy: .public), displayLength=\(expectedDisplayLength, privacy: .public), frame=(\(nativeTextView.frame.size.width, privacy: .public), \(nativeTextView.frame.size.height, privacy: .public))"
            )
            nativeTextView.markSourcePasteDiagnostics("source.frame.flush.end")
        }
    }

    func applyBaseSourceAttributes(to textView: NSTextView, range: NSRange) {
        guard range.location != NSNotFound,
              range.length > 0,
              let textStorage = textView.textStorage else {
            return
        }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let targetRange = NSIntersectionRange(range, fullRange)
        guard targetRange.length > 0 else { return }
        let (baseFont, paragraphStyle) = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName,
            fontSize: fontSize,
            layoutBridge: layoutBridge,
            configuration: configuration
        )
        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: configuration.theme.bodyText,
            .paragraphStyle: paragraphStyle
        ]
        AppKitRenderAdapter.apply(
            styledRanges: [],
            to: textStorage,
            targetRanges: [targetRange],
            baseAttributes: baseAttributes,
            layoutBridge: layoutBridge
        )
        textView.typingAttributes = TextStylingService.makeBaseTypingAttributes(
            font: baseFont,
            paragraphStyle: paragraphStyle,
            theme: configuration.theme
        )
    }

    private func scheduleDeferredSourcePasteRefresh(
        textView: NSTextView,
        sourceText: String,
        displaySelection: NSRange
    ) {
        sourcePasteDeferredRefreshGeneration += 1
        let generation = sourcePasteDeferredRefreshGeneration
        let coreConfiguration = configuration.coreConfiguration
        let targetDocumentId = documentId ?? editorSession.state.documentId
        sourcePasteDeferredRefreshWorkItem?.cancel()
        let documentLength = (sourceText as NSString).length
        let lineBreaks = sourceText.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
        let delay: TimeInterval
        if documentLength >= 100_000 || lineBreaks >= 1_500 {
            delay = 0.75
        } else if documentLength >= 50_000 || lineBreaks >= 750 {
            delay = 0.25
        } else {
            delay = 0.05
        }
        let scheduledAt = CFAbsoluteTimeGetCurrent()
        let sourcePasteProbe = (textView as? NativeTextView)?.sourcePasteMainThreadProbe
        sourcePasteProbe?.mark("deferred.scheduled")
        let workItem = DispatchWorkItem(qos: .utility) { [weak self] in
            guard let self,
                  self.sourcePasteDeferredRefreshGeneration == generation else {
                return
            }
            sourcePasteProbe?.mark("deferred.parse.started")
            let startedAt = CFAbsoluteTimeGetCurrent()
            let waitMS = (startedAt - scheduledAt) * 1_000
            let deadlineLagMS = max(0, waitMS - delay * 1_000)
            markdownEditorLogger.debug(
                "Source paste deferred parse started. waitMS=\(waitMS, privacy: .public), deadlineLagMS=\(deadlineLagMS, privacy: .public), generation=\(generation, privacy: .public), documentLength=\(documentLength, privacy: .public), lineBreaks=\(lineBreaks, privacy: .public)"
            )
            let parseStart = CFAbsoluteTimeGetCurrent()
            let snapshot = MarkdownDisplayService.makeSourceDisplaySnapshot(
                from: sourceText,
                configuration: coreConfiguration
            )
            let parsedSnapshot = MarkdownDocumentQuery.snapshot(for: snapshot.parsedDocument)
            let backtickCount = sourceText.components(separatedBy: "```").count - 1
            let parseMS = (CFAbsoluteTimeGetCurrent() - parseStart) * 1_000
            let mainDispatchAt = CFAbsoluteTimeGetCurrent()
            sourcePasteProbe?.mark("deferred.parse.finished")
            markdownEditorLogger.debug(
                "Source paste deferred parse finished. parseMS=\(parseMS, privacy: .public), generation=\(generation, privacy: .public), tokenCount=\(parsedSnapshot.tokens.count, privacy: .public)"
            )
            sourcePasteProbe?.mark("deferred.apply.scheduled")
            markdownEditorLogger.debug(
                "Source paste deferred parse apply scheduled. scheduler=mainRunLoopCommonModes, generation=\(generation, privacy: .public)"
            )
            RunLoop.main.perform(inModes: [.common]) { [weak self, weak textView] in
                let mainStart = CFAbsoluteTimeGetCurrent()
                let mainWaitMS = (mainStart - mainDispatchAt) * 1_000
                sourcePasteProbe?.mark("deferred.apply.begin")
                guard let self,
                      let textView,
                      self.sourcePasteDeferredRefreshGeneration == generation,
                      self.configuration.editingMode == .source,
                      textView.string == sourceText else {
                    return
                }
                let parsedDocument = parsedSnapshot.document
                let sourceSelection = self.storageSelectionRange(forDisplaySelection: textView.selectedRange())
                let activeTokens: Set<Int> = []
                let refreshedDisplayState = snapshot.displayState.withActiveTokenIndices(activeTokens)
                self.editorSession.replacePrecomputedExternalState(
                    documentId: targetDocumentId,
                    text: sourceText,
                    parsedDocument: parsedDocument,
                    displayState: refreshedDisplayState,
                    selectedStorageRange: sourceSelection,
                    activeTokenIndices: activeTokens
                )
                self.activeTokenIndices = activeTokens
                self.previousActiveTokenIndices = activeTokens
                self.previousBacktickCount = backtickCount
                self.updateAutocorrectSettings(
                    textView,
                    caretLocation: sourceSelection.location,
                    codeTokens: parsedSnapshot.codeTokens,
                    latexTokens: parsedSnapshot.latexTokens,
                    allTokens: parsedSnapshot.tokens
                )
                self.updateCodeBlockSelection(textView: textView, tokens: parsedSnapshot.tokens)
                (textView as? NativeTextView)?.suppressPointerStaticClickCorrectionUntil = nil
                let mainMS = (CFAbsoluteTimeGetCurrent() - mainStart) * 1_000
                let elapsedMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
                let codeBlockCount = parsedSnapshot.codeTokens.filter { $0.kind == .codeBlock }.count
                markdownEditorLogger.debug(
                    "Source paste deferred parse applied. scheduler=mainRunLoopCommonModes, elapsedMS=\(elapsedMS, privacy: .public), waitMS=\(waitMS, privacy: .public), deadlineLagMS=\(deadlineLagMS, privacy: .public), parseMS=\(parseMS, privacy: .public), mainWaitMS=\(mainWaitMS, privacy: .public), mainMS=\(mainMS, privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), tokenCount=\(parsedSnapshot.tokens.count, privacy: .public), codeBlocks=\(codeBlockCount, privacy: .public)"
                )
                sourcePasteProbe?.mark("deferred.apply.end")
                if self.pendingSourcePasteBindingText == nil {
                    (textView as? NativeTextView)?.stopSourcePasteDiagnostics(reason: "deferredParseApplied")
                } else {
                    sourcePasteProbe?.mark("deferred.apply.end.pendingBinding")
                }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        sourcePasteDeferredRefreshWorkItem = workItem
        markdownEditorLogger.debug(
            "Source paste deferred parse scheduled. delayMS=\(delay * 1_000, privacy: .public), generation=\(generation, privacy: .public), documentLength=\(documentLength, privacy: .public), lineBreaks=\(lineBreaks, privacy: .public)"
        )
        for probeMS in [100, 500, 1_000, 5_000, 15_000] {
            let timer = Timer(timeInterval: Double(probeMS) / 1_000, repeats: false) { [weak self] _ in
                guard let self,
                      self.sourcePasteDeferredRefreshGeneration == generation else {
                    return
                }
                let elapsedMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
                let lagMS = elapsedMS - Double(probeMS)
                guard lagMS > 100 else { return }
                markdownEditorLogger.debug(
                    "Source paste main runloop probe delayed. targetMS=\(probeMS, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), lagMS=\(lagMS, privacy: .public), generation=\(generation, privacy: .public)"
                )
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        for probeMS in [100, 500, 1_000, 5_000, 15_000] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(probeMS)) { [weak self] in
                guard let self,
                      self.sourcePasteDeferredRefreshGeneration == generation else {
                    return
                }
                let elapsedMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
                let lagMS = elapsedMS - Double(probeMS)
                guard lagMS > 100 else { return }
                markdownEditorLogger.debug(
                    "Source paste main queue probe delayed. targetMS=\(probeMS, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), lagMS=\(lagMS, privacy: .public), generation=\(generation, privacy: .public)"
                )
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    @discardableResult
    func applyEditorSessionResult(
        _ result: EditorTransactionResult,
        to textView: NSTextView,
        reason: String,
        revealPolicy: MarkdownCaretRevealPolicy? = nil,
        inputTraceID: Int? = nil
    ) -> Bool {
        guard result.didChangeDocument || result.didChangeSelection else { return false }
        if result.didChangeDocument {
            invalidateSelectionDerivedWork()
        }
        var adjustedResult = result
        var nextState = result.state
        var typingDisplayPlan: WYSIWYGStateDisplayPlan?
        var typingParsedSnapshot: ParsedDocument?
        var typingStateDisplayPlanMS: Double = 0
        let typingOriginalDisplaySourceRevealRangeCount = nextState.displayState.sourceRevealRanges.count
        let shouldTraceTypingApply = reason == "typing" && configuration.editingMode == .wysiwyg
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        if shouldTraceTypingApply {
            lastUserTypingAt = Date()
        }
        if reason == "typing", configuration.editingMode == .wysiwyg {
            let displayPlanStart = CFAbsoluteTimeGetCurrent()
            let parsed = MarkdownDocumentQuery.snapshot(for: nextState.parsedDocument)
            let sourceSelection = nextState.selection.storageRange
            transitionWYSIWYGInteractionState(
                sourceText: nextState.sourceText,
                displaySelection: nextState.selection.displayRange,
                sourceSelection: sourceSelection,
                parsed: parsed,
                reason: .keyboardInput,
                entryOrigin: .keyboard
            )
            var semanticActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: sourceSelection,
                markup: parsed.markup,
                in: nextState.sourceText as NSString
            )
            semanticActiveTokens.formUnion(nextState.activeTokenIndices)
            removeWYSIWYGAtomActiveTokens(from: &semanticActiveTokens, markup: parsed.markup)
            let plan = currentWYSIWYGStateDisplayPlan(
                parsed: parsed,
                activeTokenIndices: semanticActiveTokens
            )
            let needsDisplayPlan = nextState.displayState.mode != .wysiwyg
                || nextState.displayState.storage != nextState.sourceText
                || nextState.displayState.activeTokenIndices != plan.activeTokenIndices
                || nextState.displayState.sourceRevealTokenIndices != plan.sourceRevealTokenIndices
                || nextState.displayState.sourceRevealRanges != plan.sourceRevealRanges
                || nextState.displayState.sourcePreviewSuppressedTokenIndices != plan.sourcePreviewSuppressedTokenIndices
            if needsDisplayPlan {
                let plannedDisplayState = MarkdownDisplayService.makeDisplayState(
                    from: nextState.parsedDocument,
                    mode: .wysiwyg,
                    activeTokenIndices: plan.activeTokenIndices,
                    sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
                    sourceRevealRanges: plan.sourceRevealRanges,
                    sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
                    configuration: configuration.coreConfiguration,
                    emojiResolver: configuration.services.emoji
                )
                nextState.displayState = plannedDisplayState
                nextState.selection = .storage(sourceSelection, displayState: plannedDisplayState)
            }
            nextState.activeTokenIndices = semanticActiveTokens
            adjustedResult.state = nextState
            _ = editorSession.replacePresentationState(
                displayState: nextState.displayState,
                activeTokenIndices: semanticActiveTokens,
                selectedStorageRange: sourceSelection
            )
            typingDisplayPlan = plan
            typingParsedSnapshot = parsed
            typingStateDisplayPlanMS = (CFAbsoluteTimeGetCurrent() - displayPlanStart) * 1_000
        }
        let nextDisplay = nextState.displayState.display
        let displayLength = (nextDisplay as NSString).length
        let selection = clampedEditorRange(nextState.selection.displayRange, length: displayLength)
        let shouldDeferTypingSemantic = shouldDeferTypingSemanticRefresh(
            for: adjustedResult,
            reason: reason,
            textView: textView
        )

        let applyResult = {
            var applyTimer = PerformancePhaseTimer(phaseThresholdMS: 1)
            let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
            var didApplyDisplayText = false
            var selectionSetResult: SelectionSetResult?
            var paragraphCandidateCount = 0
            func markApplyPhase(_ name: String) {
                guard shouldTraceTypingApply else { return }
                applyTimer.mark(name)
            }
            defer {
                if shouldTraceTypingApply,
                   applyTimer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 8) {
                    let selected = textView.selectedRange()
                    let planRangeCount = typingDisplayPlan?.sourceRevealRangesCount ?? -1
                    let planSuppressedCount = typingDisplayPlan?.sourcePreviewSuppressedTokenIndices.count ?? -1
                    let debugFields = typingParsedSnapshot.map {
                        self.wysiwygDebugFields(
                            sourceSelection: nextState.selection.storageRange,
                            parsed: $0,
                            plan: typingDisplayPlan
                        )
                    } ?? "interactionState=\(self.wysiwygInteractionState.description), editState=\(self.wysiwygInteractionState.editStateDescription), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none"), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue)"
                    markdownEditorLogger.debug(
                        "WYSIWYG typing apply phases. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), totalMS=\(applyTimer.totalMS, privacy: .public), phases=\(applyTimer.phaseSummary(), privacy: .public), stateDisplayPlanMS=\(typingStateDisplayPlanMS, privacy: .public), didApplyDisplayText=\(didApplyDisplayText, privacy: .public), selectionResult=\(String(describing: selectionSetResult), privacy: .public), paragraphs=\(paragraphCandidateCount, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public), selection=(\(selected.location, privacy: .public), \(selected.length, privacy: .public)), originalDisplayStateSourceRevealRangesCount=\(typingOriginalDisplaySourceRevealRangeCount, privacy: .public), displayStateSourceRevealRangesCount=\(self.displayState?.sourceRevealRanges.count ?? -1, privacy: .public), stateMachinePlanSourceRevealRangesCount=\(planRangeCount, privacy: .public), stateMachinePlanSuppressedTokens=\(planSuppressedCount, privacy: .public), \(debugFields, privacy: .public)"
                    )
                }
            }

            self.isProgrammaticEdit = true
            defer { self.isProgrammaticEdit = false }

            self.displayState = nextState.displayState
            self.wikiLinkMetadata = nextState.displayState.wikiLinkMetadata
            self.lastSyncedText = nextState.sourceText
            self.text = nextState.sourceText
            self.activeTokenIndices = nextState.activeTokenIndices
            markApplyPhase("displayStateAssign")

            didApplyDisplayText = AppKitRenderAdapter.applyDisplayText(nextDisplay, to: textView)
            markApplyPhase("applyDisplayText")
            selectionSetResult = textView.setSelectedRangeIfNeeded(selection)
            markApplyPhase("setSelectedRange")
            let paragraphCandidates = self.restyleParagraphCandidates(
                for: adjustedResult,
                displayText: nextDisplay,
                fallbackSelection: selection
            )
            paragraphCandidateCount = paragraphCandidates.count
            if shouldDeferTypingSemantic {
                for range in paragraphCandidates {
                    self.applyBaseSourceAttributes(to: textView, range: range)
                }
                markApplyPhase("baseAttrs")
                self.scheduleTypingCodeBlockSelectionRefresh(
                    textView: textView,
                    tokens: nextState.parsedDocument.tokens,
                    sourceText: nextState.sourceText,
                    displayText: nextDisplay,
                    inputTraceID: inputTraceID
                )
                markApplyPhase("scheduleCodeBlockSelection")
                self.scheduleDeferredTypingSemanticRefresh(
                    textView: textView,
                    sourceText: nextState.sourceText,
                    displayText: nextDisplay,
                    paragraphCandidates: paragraphCandidates,
                    tokens: nextState.parsedDocument.tokens,
                    document: nextState.parsedDocument,
                    inputTraceID: inputTraceID
                )
                markApplyPhase("scheduleSemanticRefresh")
            } else {
                self.cancelDeferredTypingSemanticRefresh()
                self.restyleTextView(
                    textView,
                    paragraphCandidates: paragraphCandidates,
                    tokens: nextState.parsedDocument.tokens,
                    document: nextState.parsedDocument
                )
                markApplyPhase("restyle")
                self.updateCodeBlockSelection(textView: textView, tokens: nextState.parsedDocument.tokens)
                markApplyPhase("updateCodeBlockSelection")
            }
        }
        if reason == "typing",
           let nativeTextView = textView as? NativeTextView {
            nativeTextView.preserveTypingScrollDuringMutation(
                reason: reason,
                applyResult
            )
        } else {
            applyResult()
        }
        if let revealPolicy {
            (textView as? NativeTextView)?.scheduleRevealSelectionInVisibleRect(policy: revealPolicy, reason: reason)
        } else {
            (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: reason)
        }
        textView.undoManager?.removeAllActions()
        return true
    }

    private func shouldDeferTypingSemanticRefresh(
        for result: EditorTransactionResult,
        reason: String,
        textView: NSTextView
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              reason == "typing",
              result.didChangeDocument,
              !textView.hasMarkedText(),
              let transaction = result.transaction,
              transaction.operations.count == 1,
              let operation = transaction.operations.first else {
            return false
        }

        guard result.state.displayState.sourceRevealTokenIndices.isEmpty,
              result.state.displayState.sourcePreviewSuppressedTokenIndices.isEmpty else {
            return false
        }

        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: result.state.activeTokenIndices,
            markup: result.state.parsedDocument.markup
        )
        guard sourceVisibleTokens.isEmpty else { return false }

        let replacementLength = (operation.replacement as NSString).length
        guard replacementLength <= 1,
              operation.range.length <= 1,
              !containsTypingSemanticStructureCharacter(operation.replacement) else {
            return false
        }

        let beforeText = transaction.before.sourceText as NSString
        guard operation.range.location >= 0,
              operation.range.length >= 0,
              NSMaxRange(operation.range) <= beforeText.length else {
            return false
        }

        let removedText = operation.range.length > 0
            ? beforeText.substring(with: operation.range)
            : ""
        return !containsTypingSemanticStructureCharacter(removedText)
    }

    func containsTypingSemanticStructureCharacter(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let structureCharacters = CharacterSet(charactersIn: "`*_$[]()!#>-+=|~^:@<>\n\t\\")
        return text.rangeOfCharacter(from: structureCharacters) != nil
    }

    func cancelDeferredTypingSemanticRefresh() {
        typingSemanticRefreshGeneration &+= 1
        typingSemanticRefreshWorkItem?.cancel()
        typingSemanticRefreshWorkItem = nil
        typingCodeBlockSelectionRefreshGeneration &+= 1
        typingCodeBlockSelectionRefreshWorkItem?.cancel()
        typingCodeBlockSelectionRefreshWorkItem = nil
    }

    func scheduleTypingCodeBlockSelectionRefresh(
        textView: NSTextView,
        tokens: [MarkdownToken],
        sourceText: String,
        displayText: String,
        delay: TimeInterval = 0.32,
        inputTraceID: Int? = nil
    ) {
        typingCodeBlockSelectionRefreshGeneration &+= 1
        let generation = typingCodeBlockSelectionRefreshGeneration
        typingCodeBlockSelectionRefreshWorkItem?.cancel()
        let scheduledAt = CFAbsoluteTimeGetCurrent()
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  generation == self.typingCodeBlockSelectionRefreshGeneration,
                  self.editorSession.state.sourceText == sourceText,
                  textView.string == displayText else {
                return
            }
            if let lastNavigation = self.lastKeyboardNavigationAt {
                let idleWindow: TimeInterval = 0.25
                let elapsed = Date().timeIntervalSince(lastNavigation)
                if elapsed < idleWindow {
                    self.scheduleTypingCodeBlockSelectionRefresh(
                        textView: textView,
                        tokens: tokens,
                        sourceText: sourceText,
                        displayText: displayText,
                        delay: max(0.12, idleWindow - elapsed + 0.05),
                        inputTraceID: inputTraceID
                    )
                    return
                }
            }

            let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
            let start = CFAbsoluteTimeGetCurrent()
            self.updateCodeBlockSelection(
                textView: textView,
                tokens: tokens,
                reason: "typingIdle",
                inputTraceID: inputTraceID
            )
            let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
            let delayMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
            if diagnosticsActive || elapsedMS > 8 {
                markdownEditorLogger.debug(
                    "WYSIWYG typing code block selection refresh. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), delayMS=\(delayMS, privacy: .public), tokenCount=\(tokens.count, privacy: .public)"
                )
            }
        }
        typingCodeBlockSelectionRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    func scheduleDeferredTypingSemanticRefresh(
        textView: NSTextView,
        sourceText: String,
        displayText: String,
        paragraphCandidates: [NSRange],
        tokens: [MarkdownToken],
        document: MarkdownParsedDocument,
        delay: TimeInterval = 0.36,
        inputTraceID: Int? = nil
    ) {
        typingSemanticRefreshGeneration &+= 1
        let generation = typingSemanticRefreshGeneration
        typingSemanticRefreshWorkItem?.cancel()
        let scheduledAt = CFAbsoluteTimeGetCurrent()
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  generation == self.typingSemanticRefreshGeneration,
                  self.editorSession.state.sourceText == sourceText,
                  textView.string == displayText else {
                return
            }

            let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
            var timer = PerformancePhaseTimer(phaseThresholdMS: 1)
            self.restyleTextView(
                textView,
                paragraphCandidates: paragraphCandidates,
                tokens: tokens,
                document: document
            )
            timer.mark("restyle")
            let delayMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
            if timer.shouldLog(diagnosticsActive: diagnosticsActive, thresholdMS: 8) {
                markdownEditorLogger.debug(
                    "WYSIWYG deferred typing semantic refresh. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), totalMS=\(timer.totalMS, privacy: .public), phases=\(timer.phaseSummary(), privacy: .public), delayMS=\(delayMS, privacy: .public), paragraphs=\(paragraphCandidates.count, privacy: .public), tokenCount=\(tokens.count, privacy: .public)"
                )
            }
        }
        typingSemanticRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    func restyleParagraphCandidates(
        for result: EditorTransactionResult,
        displayText: String,
        fallbackSelection: NSRange
    ) -> [NSRange] {
        let nsDisplay = displayText as NSString
        let fullRange = NSRange(location: 0, length: nsDisplay.length)
        guard fullRange.length > 0 else { return [] }

        switch result.renderPatch.invalidation {
        case .full:
            return [fullRange]
        case .none:
            return result.didChangeSelection
                ? paragraphRanges(in: nsDisplay, intersecting: fallbackSelection)
                : []
        case .displayRanges(let displayRanges):
            return normalizedParagraphCandidates(
                from: displayRanges,
                in: nsDisplay,
                fallbackSelection: fallbackSelection,
                needsFallback: result.didChangeDocument || result.didChangeSelection
            )
        case .storageRanges(let storageRanges):
            let displayRanges = storageRanges.flatMap {
                result.state.displayState.displayRanges(intersectingStorageRange: $0)
            }
            return normalizedParagraphCandidates(
                from: displayRanges,
                in: nsDisplay,
                fallbackSelection: fallbackSelection,
                needsFallback: result.didChangeDocument || result.didChangeSelection
            )
        }
    }

    private func normalizedParagraphCandidates(
        from displayRanges: [NSRange],
        in displayText: NSString,
        fallbackSelection: NSRange,
        needsFallback: Bool
    ) -> [NSRange] {
        var paragraphs = displayRanges.flatMap {
            paragraphRanges(in: displayText, intersecting: $0)
        }
        if paragraphs.isEmpty, needsFallback {
            paragraphs = paragraphRanges(in: displayText, intersecting: fallbackSelection)
        }

        var seen: Set<String> = []
        return paragraphs.filter { range in
            let key = "\(range.location):\(range.length)"
            guard !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    private func storageSelection(
        forDisplaySelection displaySelection: NSRange?,
        displayState: MarkdownDisplayState?,
        storageLength: Int
    ) -> NSRange {
        guard let displaySelection else {
            return clampedEditorRange(editorSession.state.selection.storageRange, length: storageLength)
        }
        guard let displayState else {
            return clampedEditorRange(displaySelection, length: storageLength)
        }
        return clampedEditorRange(
            displayState.storageRange(forDisplayRange: displaySelection),
            length: storageLength
        )
    }

    private func clampedEditorRange(_ range: NSRange, length: Int) -> NSRange {
        guard range.location != NSNotFound else { return NSRange(location: 0, length: 0) }
        let location = min(max(0, range.location), length)
        let end = min(max(location, NSMaxRange(range)), length)
        return NSRange(location: location, length: end - location)
    }
}
