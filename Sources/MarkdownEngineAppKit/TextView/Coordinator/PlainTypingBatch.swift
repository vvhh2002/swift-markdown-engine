//
//  PlainTypingBatch.swift
//  MarkdownEngineAppKit
//
//  Batches ordinary WYSIWYG character insertion so the UI can update
//  immediately and the core editor session can be synchronized once at idle.
//

import AppKit
import Foundation
import MarkdownEngineCore

private struct PlainTypingBatchFlushPrecompute {
    let parsed: MarkdownParsedDocumentSnapshot
    let displayState: MarkdownDisplayState
    let activeTokenIndices: Set<Int>
    let safeSourceSelection: NSRange
    let displaySelection: NSRange
}

private enum PlainTypingFastPathGuardReason: String {
    case notWYSIWYG
    case programmatic
    case writingTools
    case markedText
    case undoRedo
    case invalidRange
    case replacementNotSingleCharacter
    case structureCharacter
    case selectionNotCollapsed
    case appendMismatch
    case missingDisplayState
    case displayMode
    case displayMismatch
    case sessionMismatch
    case sourcePreviewAtInput
    case sourceRevealActive
    case wikiLink
    case nonTextSegment
    case invalidStorageRange
}

struct PendingPlainTypingBatch {
    let id: Int
    let baseEditorRevision: Int
    let baseSourceText: String
    let baseDisplayText: String
    let baseDisplayState: MarkdownDisplayState
    let originalSourceRange: NSRange
    let originalDisplayRange: NSRange
    var replacementStorageText: String
    var replacementDisplayText: String
    var currentSourceText: String
    var currentDisplayText: String
    var selectedStorageRange: NSRange
    var selectedDisplayRange: NSRange
    let startedAt: Date
    var lastInputAt: Date
    var lastTraceID: Int?

    var replacementDisplayLength: Int {
        (replacementDisplayText as NSString).length
    }

    var replacementStorageLength: Int {
        (replacementStorageText as NSString).length
    }

    var displayDelta: Int {
        replacementDisplayLength - originalDisplayRange.length
    }

    var storageDelta: Int {
        replacementStorageLength - originalSourceRange.length
    }

    func canAppend(
        affectedDisplayRange: NSRange,
        selectedDisplayRange currentSelection: NSRange,
        replacement: String,
        textViewString: String
    ) -> Bool {
        guard textViewString == currentDisplayText,
              currentSelection.location == selectedDisplayRange.location,
              currentSelection.length == selectedDisplayRange.length,
              currentSelection.length == 0,
              affectedDisplayRange.location == selectedDisplayRange.location,
              affectedDisplayRange.length == 0,
              (replacement as NSString).length == 1 else {
            return false
        }
        return true
    }

    mutating func append(replacement: String, traceID: Int?) {
        let displayInsertLocation = selectedDisplayRange.location
        let storageInsertLocation = selectedStorageRange.location
        let replacementLength = (replacement as NSString).length

        let display = NSMutableString(string: currentDisplayText)
        display.insert(replacement, at: displayInsertLocation)
        currentDisplayText = display as String

        let source = NSMutableString(string: currentSourceText)
        source.insert(replacement, at: storageInsertLocation)
        currentSourceText = source as String

        replacementDisplayText += replacement
        replacementStorageText += replacement
        selectedDisplayRange = NSRange(location: displayInsertLocation + replacementLength, length: 0)
        selectedStorageRange = NSRange(location: storageInsertLocation + replacementLength, length: 0)
        lastInputAt = Date()
        lastTraceID = traceID
    }

    func coalescedEdit() -> MarkdownTextEdit {
        MarkdownTextEdit(
            range: originalSourceRange,
            replacement: replacementStorageText,
            selectedRange: selectedStorageRange
        )
    }

    func storageRange(forPendingDisplayRange displayRange: NSRange) -> NSRange? {
        guard displayRange.location != NSNotFound,
              displayRange.location >= 0,
              displayRange.length >= 0,
              NSMaxRange(displayRange) <= (currentDisplayText as NSString).length else {
            return nil
        }

        let insertedDisplayRange = NSRange(
            location: originalDisplayRange.location,
            length: replacementDisplayLength
        )
        if displayRange.location >= insertedDisplayRange.location,
           NSMaxRange(displayRange) <= NSMaxRange(insertedDisplayRange) {
            return NSRange(
                location: originalSourceRange.location + (displayRange.location - insertedDisplayRange.location),
                length: displayRange.length
            )
        }

        if NSMaxRange(displayRange) <= originalDisplayRange.location {
            return baseDisplayState.storageRange(forDisplayRange: displayRange)
        }

        if displayRange.location >= NSMaxRange(insertedDisplayRange) {
            let baseDisplayRange = NSRange(
                location: displayRange.location - displayDelta,
                length: displayRange.length
            )
            let baseStorageRange = baseDisplayState.storageRange(forDisplayRange: baseDisplayRange)
            return NSRange(
                location: baseStorageRange.location + storageDelta,
                length: baseStorageRange.length
            )
        }

        return nil
    }
}

extension NativeTextViewCoordinator {
    func tryApplyPlainTypingFastPath(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String,
        inputTraceID: Int? = nil
    ) -> Bool {
        let start = CFAbsoluteTimeGetCurrent()
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        let traceLabel = inputTraceID.map(String.init) ?? "nil"
        var appendedToExistingBatch = pendingPlainTypingBatch != nil
        func reject(
            _ reason: PlainTypingFastPathGuardReason,
            shouldFlushPending: Bool = false
        ) -> Bool {
            if shouldFlushPending {
                flushPendingPlainTypingBatch(reason: "fastPathGuard.\(reason.rawValue)", textView: textView)
            }
            logPlainTypingFastPathGuardIfNeeded(
                reason: reason,
                textView: textView,
                affectedDisplayRange: affectedDisplayRange,
                replacement: replacement,
                start: start,
                diagnosticsActive: diagnosticsActive,
                traceLabel: traceLabel
            )
            return false
        }

        guard configuration.editingMode == .wysiwyg else {
            return reject(.notWYSIWYG)
        }

        if let guardReason = plainTypingFastPathGuardReason(
            textView: textView,
            affectedDisplayRange: affectedDisplayRange,
            replacement: replacement
        ) {
            return reject(guardReason, shouldFlushPending: pendingPlainTypingBatch != nil)
        }

        if var pending = pendingPlainTypingBatch {
            guard pending.canAppend(
                affectedDisplayRange: affectedDisplayRange,
                selectedDisplayRange: textView.selectedRange(),
                replacement: replacement,
                textViewString: textView.string
            ) else {
                return reject(.appendMismatch, shouldFlushPending: true)
            }
            pending.append(replacement: replacement, traceID: inputTraceID)
            pendingPlainTypingBatch = pending
            applyPlainTypingFastPathDisplayMutation(
                textView: textView,
                affectedDisplayRange: affectedDisplayRange,
                replacement: replacement,
                pending: pending
            )
        } else {
            appendedToExistingBatch = false
            guard let state = displayState else {
                return reject(.missingDisplayState)
            }
            guard state.mode == .wysiwyg else {
                return reject(.displayMode)
            }
            guard state.display == textView.string else {
                return reject(.displayMismatch)
            }
            guard state.storage == editorSession.state.sourceText else {
                return reject(.sessionMismatch)
            }
            if activeWYSIWYGSourceVisibleTokenIndices(
                from: activeTokenIndices,
                markup: editorSession.state.parsedDocument.markup
            ).isEmpty == false {
                return reject(.sourceRevealActive)
            }
            if displayRangeTouchesActiveSourceReveal(affectedDisplayRange, in: state) {
                return reject(.sourceRevealActive)
            }
            if let segment = plainTypingDisplaySegment(at: affectedDisplayRange.location, in: state) {
                switch segment.kind {
                case .text:
                    break
                case .sourcePreview:
                    return reject(.sourcePreviewAtInput)
                case .atom:
                    return reject(.nonTextSegment)
                }
            } else if !state.segments.isEmpty || (state.display as NSString).length > 0 {
                return reject(.nonTextSegment)
            }
            if plainTypingTouchesWikiLink(affectedDisplayRange, in: state) {
                return reject(.wikiLink)
            }

            let sourceRange = state.storageRange(forDisplayRange: affectedDisplayRange)
            guard sourceRange.location != NSNotFound,
                  sourceRange.length == 0,
                  sourceRange.location >= 0,
                  sourceRange.location <= (state.storage as NSString).length else {
                return reject(.invalidStorageRange)
            }

            let replacementLength = (replacement as NSString).length
            let source = NSMutableString(string: state.storage)
            source.insert(replacement, at: sourceRange.location)
            let display = NSMutableString(string: state.display)
            display.insert(replacement, at: affectedDisplayRange.location)
            let selectedSourceRange = NSRange(location: sourceRange.location + replacementLength, length: 0)
            let selectedDisplayRange = NSRange(location: affectedDisplayRange.location + replacementLength, length: 0)
            plainTypingBatchID &+= 1
            let pending = PendingPlainTypingBatch(
                id: plainTypingBatchID,
                baseEditorRevision: editorSession.state.revision,
                baseSourceText: state.storage,
                baseDisplayText: state.display,
                baseDisplayState: state,
                originalSourceRange: sourceRange,
                originalDisplayRange: affectedDisplayRange,
                replacementStorageText: replacement,
                replacementDisplayText: replacement,
                currentSourceText: source as String,
                currentDisplayText: display as String,
                selectedStorageRange: selectedSourceRange,
                selectedDisplayRange: selectedDisplayRange,
                startedAt: Date(),
                lastInputAt: Date(),
                lastTraceID: inputTraceID
            )
            pendingPlainTypingBatch = pending
            applyPlainTypingFastPathDisplayMutation(
                textView: textView,
                affectedDisplayRange: affectedDisplayRange,
                replacement: replacement,
                pending: pending
            )
        }

        schedulePendingPlainTypingFlush(textView: textView)
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        if diagnosticsActive || elapsedMS > 8 {
            let pending = pendingPlainTypingBatch
            let displayLength = ((pending?.currentDisplayText ?? textView.string) as NSString).length
            let sourceLength = ((pending?.currentSourceText ?? text) as NSString).length
            markdownEditorLogger.debug(
                "WYSIWYG plain typing fast path. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), appended=\(appendedToExistingBatch, privacy: .public), batchID=\(pending?.id ?? -1, privacy: .public), displayLength=\(displayLength, privacy: .public), sourceLength=\(sourceLength, privacy: .public)"
            )
        }
        return true
    }

    @discardableResult
    func flushPendingPlainTypingBatch(reason: String, textView: NSTextView?) -> Bool {
        pendingPlainTypingFlushGeneration &+= 1
        pendingPlainTypingFlushWorkItem?.cancel()
        pendingPlainTypingFlushWorkItem = nil
        guard let batch = pendingPlainTypingBatch else { return false }
        if let textView, textView.string != batch.currentDisplayText {
            pendingPlainTypingBatch = nil
            return false
        }
        guard editorSession.state.sourceText == batch.baseSourceText else {
            pendingPlainTypingBatch = nil
            return false
        }
        let start = CFAbsoluteTimeGetCurrent()
        let precomputeStart = CFAbsoluteTimeGetCurrent()
        let precompute = precomputePlainTypingBatchFlush(batch)
        let precomputeMS = (CFAbsoluteTimeGetCurrent() - precomputeStart) * 1_000
        return applyPlainTypingBatchFlush(
            batch,
            precompute: precompute,
            textView: textView,
            reason: reason,
            precomputeMS: precomputeMS,
            scheduledAt: start
        )
    }

    private func plainTypingFastPathGuardReason(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String
    ) -> PlainTypingFastPathGuardReason? {
        if isProgrammaticEdit { return .programmatic }
        if isWritingToolsActive { return .writingTools }
        if (textView as? NativeTextView)?.isApplyingMarkedText == true || textView.hasMarkedText() {
            return .markedText
        }
        if textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true {
            return .undoRedo
        }
        if affectedDisplayRange.location == NSNotFound
            || affectedDisplayRange.location < 0
            || affectedDisplayRange.length != 0 {
            return .invalidRange
        }
        if (replacement as NSString).length != 1 {
            return .replacementNotSingleCharacter
        }
        if containsTypingSemanticStructureCharacter(replacement) {
            return .structureCharacter
        }
        let selection = textView.selectedRange()
        if selection.length != 0 || selection.location != affectedDisplayRange.location {
            return .selectionNotCollapsed
        }
        return nil
    }

    private func plainTypingDisplaySegment(
        at location: Int,
        in state: MarkdownDisplayState
    ) -> MarkdownDisplaySegment? {
        let displayLength = (state.display as NSString).length
        guard location >= 0, location <= displayLength else {
            return nil
        }

        for segment in state.segments {
            let start = segment.displayRange.location
            let end = NSMaxRange(segment.displayRange)
            guard location >= start, location <= end else {
                continue
            }
            return segment
        }
        return nil
    }

    private func plainTypingTouchesWikiLink(
        _ range: NSRange,
        in state: MarkdownDisplayState
    ) -> Bool {
        state.wikiLinkMetadata.keys.contains { key in
            range.location >= key.location && range.location <= key.location + key.length
        }
    }

    private func displayRangeTouchesActiveSourceReveal(
        _ displayRange: NSRange,
        in state: MarkdownDisplayState
    ) -> Bool {
        guard !state.sourceRevealTokenIndices.isEmpty else { return false }
        let storageRange = state.storageRange(forDisplayRange: displayRange)
        guard storageRange.location != NSNotFound else { return true }
        for node in editorSession.state.parsedDocument.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  state.sourceRevealTokenIndices.contains(tokenIndex),
                  sourceEdit(storageRange, touches: node.range) else {
                continue
            }
            return true
        }
        return false
    }

    private func logPlainTypingFastPathGuardIfNeeded(
        reason: PlainTypingFastPathGuardReason,
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String,
        start: CFAbsoluteTime,
        diagnosticsActive: Bool,
        traceLabel: String
    ) {
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        guard diagnosticsActive || elapsedMS > 8 else { return }
        markdownEditorLogger.debug(
            "WYSIWYG plain typing fast path guarded. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), reason=\(reason.rawValue, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), affected=(\(affectedDisplayRange.location, privacy: .public), \(affectedDisplayRange.length, privacy: .public)), replacementLength=\((replacement as NSString).length, privacy: .public), textLength=\((textView.string as NSString).length, privacy: .public), selection=(\(textView.selectedRange().location, privacy: .public), \(textView.selectedRange().length, privacy: .public)), pendingBatch=\(self.pendingPlainTypingBatch?.id ?? -1, privacy: .public)"
        )
    }

    private func applyPlainTypingFastPathDisplayMutation(
        textView: NSTextView,
        affectedDisplayRange: NSRange,
        replacement: String,
        pending: PendingPlainTypingBatch
    ) {
        let replacementLength = (replacement as NSString).length
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        text = pending.currentSourceText
        lastUserTypingAt = Date()
        previousCaretLocation = pending.selectedDisplayRange.location
        pendingEditedRange = NSRange(location: affectedDisplayRange.location, length: replacementLength)
        inputSelectionSettleDeadline = Date().addingTimeInterval(0.28)
        invalidateSelectionDerivedWork()

        textView.textStorage?.replaceCharacters(in: affectedDisplayRange, with: replacement)
        textView.setSelectedRangeIfNeeded(pending.selectedDisplayRange)
        textView.didChangeText()

        let insertedRange = NSRange(location: affectedDisplayRange.location, length: replacementLength)
        let paragraphCandidates = paragraphRanges(in: textView.string as NSString, intersecting: insertedRange)
        for range in paragraphCandidates {
            applyBaseSourceAttributes(to: textView, range: range)
        }
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "plainTypingFastPath")
        textView.undoManager?.removeAllActions()
    }

    private func schedulePendingPlainTypingFlush(textView: NSTextView) {
        guard let batch = pendingPlainTypingBatch else { return }
        pendingPlainTypingFlushGeneration &+= 1
        let generation = pendingPlainTypingFlushGeneration
        pendingPlainTypingFlushWorkItem?.cancel()
        let scheduledAt = CFAbsoluteTimeGetCurrent()
        let workItem = DispatchWorkItem { [weak self, weak textView] in
            guard let self,
                  let textView,
                  self.pendingPlainTypingFlushGeneration == generation,
                  self.pendingPlainTypingBatch?.id == batch.id else {
                return
            }
            guard textView.string == batch.currentDisplayText,
                  self.editorSession.state.sourceText == batch.baseSourceText else {
                self.pendingPlainTypingBatch = nil
                self.pendingPlainTypingFlushWorkItem = nil
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self, weak textView] in
                guard let self else { return }
                let precomputeStart = CFAbsoluteTimeGetCurrent()
                let precompute = self.precomputePlainTypingBatchFlush(batch)
                let precomputeMS = (CFAbsoluteTimeGetCurrent() - precomputeStart) * 1_000
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self,
                          let textView,
                          self.pendingPlainTypingFlushGeneration == generation,
                          self.pendingPlainTypingBatch?.id == batch.id else {
                        return
                    }
                    _ = self.applyPlainTypingBatchFlush(
                        batch,
                        precompute: precompute,
                        textView: textView,
                        reason: "idle",
                        precomputeMS: precomputeMS,
                        scheduledAt: scheduledAt
                    )
                }
            }
        }
        pendingPlainTypingFlushWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: workItem)
    }

    private func precomputePlainTypingBatchFlush(
        _ batch: PendingPlainTypingBatch
    ) -> PlainTypingBatchFlushPrecompute {
        let parsed = MarkdownDocumentQuery.snapshot(
            for: batch.currentSourceText,
            configuration: configuration.coreConfiguration
        )
        let sourceLength = (batch.currentSourceText as NSString).length
        let selectionLocation = min(batch.selectedStorageRange.location, sourceLength)
        let safeSourceSelection = NSRange(
            location: selectionLocation,
            length: min(batch.selectedStorageRange.length, max(0, sourceLength - selectionLocation))
        )
        let activeTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: safeSourceSelection,
            markup: parsed.markup,
            in: batch.currentSourceText as NSString
        )
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: activeTokens,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let displaySelection = displayState.displayRange(forStorageRange: safeSourceSelection)
        return PlainTypingBatchFlushPrecompute(
            parsed: parsed,
            displayState: displayState,
            activeTokenIndices: activeTokens,
            safeSourceSelection: safeSourceSelection,
            displaySelection: displaySelection
        )
    }

    private func applyPlainTypingBatchFlush(
        _ batch: PendingPlainTypingBatch,
        precompute: PlainTypingBatchFlushPrecompute,
        textView: NSTextView?,
        reason: String,
        precomputeMS: Double,
        scheduledAt: CFAbsoluteTime
    ) -> Bool {
        guard let current = pendingPlainTypingBatch,
              current.id == batch.id,
              current.currentSourceText == batch.currentSourceText,
              current.currentDisplayText == batch.currentDisplayText else {
            return false
        }
        if let textView, textView.string != batch.currentDisplayText {
            return false
        }
        guard editorSession.state.sourceText == batch.baseSourceText else {
            return false
        }

        let applyStart = CFAbsoluteTimeGetCurrent()
        let result = editorSession.applyPrecomputedTextEdit(
            batch.coalescedEdit(),
            parsedDocument: precompute.parsed.document,
            displayState: precompute.displayState,
            activeTokenIndices: precompute.activeTokenIndices,
            source: .typing
        )
        displayState = result.state.displayState
        wikiLinkMetadata = result.state.displayState.wikiLinkMetadata
        activeTokenIndices = result.state.activeTokenIndices
        previousActiveTokenIndices = result.state.activeTokenIndices
        text = result.state.sourceText
        lastSyncedText = result.state.sourceText
        pendingPlainTypingBatch = nil
        pendingPreEditActiveTokenIndices = nil
        pendingEditedRange = nil

        if let textView {
            isProgrammaticEdit = true
            defer { isProgrammaticEdit = false }

            if textView.string != result.state.displayState.display {
                _ = AppKitRenderAdapter.applyDisplayText(result.state.displayState.display, to: textView)
            }
            let displayLength = (result.state.displayState.display as NSString).length
            let safeDisplaySelection = NSRange(
                location: min(precompute.displaySelection.location, displayLength),
                length: min(precompute.displaySelection.length, max(0, displayLength - min(precompute.displaySelection.location, displayLength)))
            )
            textView.setSelectedRangeIfNeeded(safeDisplaySelection)
            textView.didChangeText()
            let paragraphCandidates = restyleParagraphCandidates(
                for: result,
                displayText: result.state.displayState.display,
                fallbackSelection: safeDisplaySelection
            )
            scheduleTypingCodeBlockSelectionRefresh(
                textView: textView,
                tokens: precompute.parsed.tokens,
                sourceText: result.state.sourceText,
                displayText: result.state.displayState.display,
                inputTraceID: batch.lastTraceID
            )
            scheduleDeferredTypingSemanticRefresh(
                textView: textView,
                sourceText: result.state.sourceText,
                displayText: result.state.displayState.display,
                paragraphCandidates: paragraphCandidates,
                tokens: precompute.parsed.tokens,
                document: precompute.parsed.document,
                inputTraceID: batch.lastTraceID
            )
            textView.undoManager?.removeAllActions()
        }

        let applyMS = (CFAbsoluteTimeGetCurrent() - applyStart) * 1_000
        let totalMS = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        if diagnosticsActive || applyMS > 8 || precomputeMS > 12 {
            markdownEditorLogger.debug(
                "Plain typing batch flush. reason=\(reason, privacy: .public), active=\(diagnosticsActive, privacy: .public), batchID=\(batch.id, privacy: .public), totalMS=\(totalMS, privacy: .public), precomputeMS=\(precomputeMS, privacy: .public), applyMS=\(applyMS, privacy: .public), replacementLength=\(batch.replacementStorageLength, privacy: .public), sourceLength=\((batch.currentSourceText as NSString).length, privacy: .public), displayLength=\((batch.currentDisplayText as NSString).length, privacy: .public)"
            )
        }
        return true
    }
}
