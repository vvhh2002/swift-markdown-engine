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
    case replacementTooLarge
    case emptyEdit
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

    private func pendingDisplayReplacementRangeContains(_ range: NSRange) -> Bool {
        let replacementRange = NSRange(
            location: originalDisplayRange.location,
            length: replacementDisplayLength
        )
        if replacementRange.length == 0 {
            return range.location == replacementRange.location && range.length == 0
        }
        return range.location >= replacementRange.location
            && NSMaxRange(range) <= NSMaxRange(replacementRange)
    }

    private func pendingStorageReplacementRangeContains(_ range: NSRange) -> Bool {
        let replacementRange = NSRange(
            location: originalSourceRange.location,
            length: replacementStorageLength
        )
        if replacementRange.length == 0 {
            return range.location == replacementRange.location && range.length == 0
        }
        return range.location >= replacementRange.location
            && NSMaxRange(range) <= NSMaxRange(replacementRange)
    }

    func canApply(
        affectedDisplayRange: NSRange,
        affectedSourceRange: NSRange,
        selectedDisplayRange currentSelection: NSRange,
        replacement: String,
        textViewString: String
    ) -> Bool {
        let replacementLength = (replacement as NSString).length
        guard textViewString == currentDisplayText,
              currentSelection.length == 0,
              (currentSelection.location == affectedDisplayRange.location
                || currentSelection.location == NSMaxRange(affectedDisplayRange)),
              affectedDisplayRange.location != NSNotFound,
              affectedDisplayRange.length >= 0,
              NSMaxRange(affectedDisplayRange) <= (currentDisplayText as NSString).length,
              affectedSourceRange.location != NSNotFound,
              affectedSourceRange.length >= 0,
              NSMaxRange(affectedSourceRange) <= (currentSourceText as NSString).length,
              replacementLength <= 4,
              affectedDisplayRange.length > 0 || replacementLength > 0,
              pendingDisplayReplacementRangeContains(affectedDisplayRange),
              pendingStorageReplacementRangeContains(affectedSourceRange) else {
            return false
        }
        return true
    }

    mutating func apply(
        replacement: String,
        affectedDisplayRange: NSRange,
        affectedSourceRange: NSRange,
        traceID: Int?
    ) {
        let replacementLength = (replacement as NSString).length

        let display = NSMutableString(string: currentDisplayText)
        display.replaceCharacters(in: affectedDisplayRange, with: replacement)
        currentDisplayText = display as String

        let source = NSMutableString(string: currentSourceText)
        source.replaceCharacters(in: affectedSourceRange, with: replacement)
        currentSourceText = source as String

        let relativeDisplayRange = NSRange(
            location: affectedDisplayRange.location - originalDisplayRange.location,
            length: affectedDisplayRange.length
        )
        let pendingDisplay = NSMutableString(string: replacementDisplayText)
        pendingDisplay.replaceCharacters(in: relativeDisplayRange, with: replacement)
        replacementDisplayText = pendingDisplay as String

        let relativeSourceRange = NSRange(
            location: affectedSourceRange.location - originalSourceRange.location,
            length: affectedSourceRange.length
        )
        let pendingSource = NSMutableString(string: replacementStorageText)
        pendingSource.replaceCharacters(in: relativeSourceRange, with: replacement)
        replacementStorageText = pendingSource as String

        selectedDisplayRange = NSRange(location: affectedDisplayRange.location + replacementLength, length: 0)
        selectedStorageRange = NSRange(location: affectedSourceRange.location + replacementLength, length: 0)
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

        // A selection can straddle either edge of the newly inserted text.
        // Map its endpoints separately; only the suffix has moved in the base.
        let start = displayRange.location < insertedDisplayRange.location
            ? baseDisplayState.storageLocation(forDisplayLocation: displayRange.location, edge: .start)
            : originalSourceRange.location + displayRange.location - insertedDisplayRange.location
        let end = NSMaxRange(displayRange) > NSMaxRange(insertedDisplayRange)
            ? baseDisplayState.storageLocation(forDisplayLocation: NSMaxRange(displayRange) - displayDelta, edge: .end) + storageDelta
            : originalSourceRange.location + NSMaxRange(displayRange) - insertedDisplayRange.location
        guard end >= start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    func remappedDisplayRange(_ range: NSRange, afterFlush state: MarkdownDisplayState?) -> NSRange {
        guard let state, state.storage == currentSourceText, state.display != currentDisplayText,
              let sourceRange = storageRange(forPendingDisplayRange: range) else {
            return range
        }
        return state.displayRange(forStorageRange: sourceRange)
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
        let appendedToExistingBatch = pendingPlainTypingBatch != nil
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
            // Only the first edit touches the parsed document. Subsequent edits
            // must stay inside the plain text inserted by this batch, whose
            // offsets can already extend past the end of the base snapshot.
            guard pending.baseEditorRevision == editorSession.state.revision,
                  let pendingSourceRange = pending.storageRange(forPendingDisplayRange: affectedDisplayRange),
                  pending.canApply(
                    affectedDisplayRange: affectedDisplayRange,
                    affectedSourceRange: pendingSourceRange,
                    selectedDisplayRange: textView.selectedRange(),
                    replacement: replacement,
                    textViewString: textView.string
                  ) else {
                return reject(.appendMismatch, shouldFlushPending: true)
            }
            pending.apply(
                replacement: replacement,
                affectedDisplayRange: affectedDisplayRange,
                affectedSourceRange: pendingSourceRange,
                traceID: inputTraceID
            )
            pendingPlainTypingBatch = pending
            applyPlainTypingFastPathDisplayMutation(
                textView: textView,
                affectedDisplayRange: affectedDisplayRange,
                replacement: replacement,
                pending: pending
            )
        } else {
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
                  sourceRange.location >= 0,
                  NSMaxRange(sourceRange) <= (state.storage as NSString).length else {
                return reject(.invalidStorageRange)
            }
            let touchesSourceReveal = displayRangeTouchesActiveSourceReveal(
                affectedDisplayRange,
                sourceRange: sourceRange,
                in: state
            )
            guard plainTypingEditIsSemanticallyCheap(
                sourceRange: sourceRange,
                displayRange: affectedDisplayRange,
                replacement: replacement,
                state: state,
                requireSourceRevealContent: touchesSourceReveal
            ) else {
                return touchesSourceReveal ? reject(.sourceRevealActive) : reject(.invalidStorageRange)
            }

            let replacementLength = (replacement as NSString).length
            let source = NSMutableString(string: state.storage)
            source.replaceCharacters(in: sourceRange, with: replacement)
            let display = NSMutableString(string: state.display)
            display.replaceCharacters(in: affectedDisplayRange, with: replacement)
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

        if !appendedToExistingBatch, let pending = pendingPlainTypingBatch {
            recordPlainTypingInteractionState(pending, textView: textView)
        }
        schedulePendingPlainTypingFlush(textView: textView)
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        if diagnosticsActive || elapsedMS > 8 {
            let pending = pendingPlainTypingBatch
            let displayLength = ((pending?.currentDisplayText ?? textView.string) as NSString).length
            let sourceLength = ((pending?.currentSourceText ?? text) as NSString).length
            markdownEditorLogger.debug(
                "WYSIWYG plain typing fast path. traceID=\(traceLabel, privacy: .public), active=\(diagnosticsActive, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), appended=\(appendedToExistingBatch, privacy: .public), batchID=\(pending?.id ?? -1, privacy: .public), displayLength=\(displayLength, privacy: .public), sourceLength=\(sourceLength, privacy: .public), interactionState=\(self.wysiwygInteractionState.description, privacy: .public), editState=\(self.wysiwygInteractionState.editStateDescription, privacy: .public), transitionReason=\(self.lastWYSIWYGTransitionReason?.rawValue ?? "none", privacy: .public), selectionEntryOrigin=\(self.selectionEntryOrigin.rawValue, privacy: .public)"
            )
        }
        return true
    }

    func flushAndRemapDisplayRange(_ range: NSRange, in textView: NSTextView, reason: String) -> NSRange {
        guard let batch = pendingPlainTypingBatch,
              flushPendingPlainTypingBatch(reason: reason, textView: textView) else { return range }
        return batch.remappedDisplayRange(range, afterFlush: displayState)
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
        let parsed = MarkdownDocumentQuery.snapshot(for: batch.currentSourceText, configuration: configuration.coreConfiguration)
        return applyPlainTypingBatchFlush(
            batch,
            parsed: parsed,
            textView: textView,
            reason: reason,
            parseMS: (CFAbsoluteTimeGetCurrent() - start) * 1_000,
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
            || affectedDisplayRange.length < 0 {
            return .invalidRange
        }
        let replacementLength = (replacement as NSString).length
        if replacementLength > 4 {
            return .replacementTooLarge
        }
        if affectedDisplayRange.length == 0 && replacementLength == 0 {
            return .emptyEdit
        }
        if containsTypingSemanticStructureCharacter(replacement) {
            return .structureCharacter
        }
        let selection = textView.selectedRange()
        if selection.length != 0
            || (selection.location != affectedDisplayRange.location
                && selection.location != NSMaxRange(affectedDisplayRange)) {
            return .selectionNotCollapsed
        }
        return nil
    }

    private func recordPlainTypingInteractionState(
        _ pending: PendingPlainTypingBatch,
        textView: NSTextView
    ) {
        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        let anchor = NSRange(location: pending.originalSourceRange.location, length: 0)
        if let context = MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: anchor
        ) {
            let cellRange = tableCellRange(
                for: context,
                sourceSelection: anchor,
                sourceText: pending.baseSourceText,
                parsed: parsed
            ) ?? context.tableRange
            setWYSIWYGInteractionState(
                .editing(.tableCellEditing(tableRange: context.tableRange, cellRange: cellRange)),
                reason: .plainTypingFastPath,
                displaySelection: textView.selectedRange(),
                sourceSelection: pending.selectedStorageRange
            )
            return
        }

        let targetRange = wysiwygEditingTargetRange(
            sourceSelection: anchor,
            parsed: parsed,
            sourceText: pending.baseSourceText,
            reason: .plainTypingFastPath
        )
        setWYSIWYGInteractionState(
            .editing(.nonTableEditing(targetRange: targetRange)),
            reason: .plainTypingFastPath,
            displaySelection: textView.selectedRange(),
            sourceSelection: pending.selectedStorageRange
        )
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
        sourceRange: NSRange,
        in state: MarkdownDisplayState
    ) -> Bool {
        if sourceRevealRangesContain(sourceRange, in: state.sourceRevealRanges) {
            return true
        }
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: activeTokenIndices,
            markup: editorSession.state.parsedDocument.markup
        )
        let sourceRevealTokens = state.sourceRevealTokenIndices.union(sourceVisibleTokens)
        guard !sourceRevealTokens.isEmpty else { return false }
        guard sourceRange.location != NSNotFound else { return true }
        for node in editorSession.state.parsedDocument.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  sourceRevealTokens.contains(tokenIndex),
                  sourceEdit(sourceRange, touches: node.range) else {
                continue
            }
            return true
        }
        return false
    }

    private func plainTypingEditIsSemanticallyCheap(
        sourceRange: NSRange,
        displayRange: NSRange,
        replacement: String,
        state: MarkdownDisplayState,
        requireSourceRevealContent: Bool
    ) -> Bool {
        guard sourceRange.location != NSNotFound,
              displayRange.location != NSNotFound,
              sourceRange.length == displayRange.length,
              sourceRange.location >= 0,
              NSMaxRange(sourceRange) <= (state.storage as NSString).length,
              displayRange.location >= 0,
              NSMaxRange(displayRange) <= (state.display as NSString).length,
              !containsTypingSemanticStructureCharacter(replacement) else {
            return false
        }
        if sourceRange.length > 0 {
            let removed = (state.storage as NSString).substring(with: sourceRange)
            guard !containsTypingSemanticStructureCharacter(removed) else { return false }
        }
        guard requireSourceRevealContent else { return true }
        return sourceRevealContentContains(
            sourceRange,
            in: editorSession.state.parsedDocument.markup,
            state: state
        )
    }

    private func sourceRevealContentContains(
        _ sourceRange: NSRange,
        in markup: MarkdownMarkupNode,
        state: MarkdownDisplayState
    ) -> Bool {
        if sourceRevealRangesContain(sourceRange, in: state.sourceRevealRanges) {
            return true
        }
        let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
            from: activeTokenIndices,
            markup: markup
        )
        let revealTokens = (displayState?.sourceRevealTokenIndices ?? []).union(sourceVisibleTokens)
        guard !revealTokens.isEmpty else { return false }
        for node in markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  revealTokens.contains(tokenIndex),
                  let contentRange = node.contentRange else {
                continue
            }
            if sourceRange.length == 0 {
                if sourceRange.location >= contentRange.location
                    && sourceRange.location <= NSMaxRange(contentRange) {
                    return true
                }
            } else if sourceRange.location >= contentRange.location
                        && NSMaxRange(sourceRange) <= NSMaxRange(contentRange) {
                return true
            }
        }
        return false
    }

    private func sourceRevealRangesContain(
        _ sourceRange: NSRange,
        in revealRanges: [NSRange]
    ) -> Bool {
        guard sourceRange.location != NSNotFound else { return false }
        return revealRanges.contains { revealRange in
            guard revealRange.location != NSNotFound,
                  revealRange.length > 0 else {
                return false
            }
            if sourceRange.length == 0 {
                return sourceRange.location >= revealRange.location
                    && sourceRange.location <= NSMaxRange(revealRange)
            }
            return sourceRange.location >= revealRange.location
                && NSMaxRange(sourceRange) <= NSMaxRange(revealRange)
        }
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
        let mutation = {
            self.isProgrammaticEdit = true
            defer { self.isProgrammaticEdit = false }

            self.text = pending.currentSourceText
            self.lastUserTypingAt = Date()
            self.previousCaretLocation = pending.selectedDisplayRange.location
            self.pendingEditedRange = NSRange(location: affectedDisplayRange.location, length: max(replacementLength, 0))
            self.inputSelectionSettleDeadline = Date().addingTimeInterval(0.28)
            self.invalidateSelectionDerivedWork()

            self.replacePlainTypingCharacters(in: textView, range: affectedDisplayRange, with: replacement)
            textView.setSelectedRangeIfNeeded(pending.selectedDisplayRange)
            textView.didChangeText()
            (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "plainTypingFastPath")
            textView.undoManager?.removeAllActions()
        }
        if let nativeTextView = textView as? NativeTextView {
            nativeTextView.preserveTypingScrollDuringMutation(reason: "plainTypingFastPath", mutation)
        } else {
            mutation()
        }
    }

    private func replacePlainTypingCharacters(in textView: NSTextView, range: NSRange, with replacement: String) {
        guard let storage = textView.textStorage else { return }
        let display = storage.string as NSString
        let newlines = CharacterSet.newlines as NSCharacterSet
        let location = range.location
        // NSTextStorage normally inherits the preceding run. At a paragraph
        // start use this line's typography, never the previous line's metadata.
        if !replacement.isEmpty, location == 0 || newlines.characterIsMember(display.character(at: location - 1)) {
            if location < storage.length, !newlines.characterIsMember(display.character(at: location)),
               storage.attribute(.attachment, at: location, effectiveRange: nil) == nil,
               storage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor != .clear,
               let font = storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont, font.pointSize >= 1 {
                var attributes: [NSAttributedString.Key: Any] = [.font: font]
                attributes[.paragraphStyle] = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil)
                attributes[.foregroundColor] = storage.attribute(.foregroundColor, at: location, effectiveRange: nil)
                storage.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: attributes))
            } else {
                storage.replaceCharacters(in: range, with: replacement)
                applyBaseSourceAttributes(to: textView, range: NSRange(location: location, length: replacement.utf16.count))
            }
        } else {
            storage.replaceCharacters(in: range, with: replacement)
        }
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
            let configuration = self.configuration.coreConfiguration
            DispatchQueue.global(qos: .utility).async { [weak self, weak textView] in
                let parseStart = CFAbsoluteTimeGetCurrent()
                let parsed = MarkdownDocumentQuery.snapshot(for: batch.currentSourceText, configuration: configuration)
                let parseMS = (CFAbsoluteTimeGetCurrent() - parseStart) * 1_000
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self,
                          let textView,
                          self.pendingPlainTypingFlushGeneration == generation,
                          self.pendingPlainTypingBatch?.id == batch.id else {
                        return
                    }
                    _ = self.applyPlainTypingBatchFlush(
                        batch,
                        parsed: parsed,
                        textView: textView,
                        reason: "idle",
                        parseMS: parseMS,
                        scheduledAt: scheduledAt
                    )
                }
            }
        }
        pendingPlainTypingFlushWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + pendingPlainTypingFlushDelay(for: batch), execute: workItem)
    }

    private func pendingPlainTypingFlushDelay(for batch: PendingPlainTypingBatch) -> TimeInterval {
        batch.replacementStorageLength <= 2 ? 0.45 : 0.32
    }

    private func precomputePlainTypingBatchFlush(
        _ batch: PendingPlainTypingBatch,
        parsed: MarkdownParsedDocumentSnapshot
    ) -> PlainTypingBatchFlushPrecompute {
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
        let interactionState = proposedWYSIWYGInteractionState(
            sourceText: batch.currentSourceText,
            displaySelection: batch.selectedDisplayRange,
            sourceSelection: safeSourceSelection,
            parsed: parsed,
            reason: .idleFlush,
            entryOrigin: .keyboard
        )
        let plan = currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: activeTokens,
            interactionState: interactionState
        )
        let planStart = CFAbsoluteTimeGetCurrent()
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let planMS = (CFAbsoluteTimeGetCurrent() - planStart) * 1_000
        if planMS > 8 {
            markdownEditorLogger.debug(
                "WYSIWYG state display plan. reason=plainTypingPrecompute, elapsedMS=\(planMS, privacy: .public), visibleTokens=\(plan.activeTokenIndices.count, privacy: .public), explicitTokens=\(plan.sourceRevealTokenIndices.count, privacy: .public), sourceRevealRanges=\(plan.sourceRevealRanges.count, privacy: .public), suppressedTokens=\(plan.sourcePreviewSuppressedTokenIndices.count, privacy: .public), interactionState=\(interactionState.description, privacy: .public)"
            )
        }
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
        parsed: MarkdownParsedDocumentSnapshot,
        textView: NSTextView?,
        reason: String,
        parseMS: Double,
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

        // The user can move the caret or extend the selection while the parse
        // is in flight. Resolve the live selection before planning the reveal.
        let planStart = CFAbsoluteTimeGetCurrent()
        var batch = batch
        if let selection = textView?.selectedRange(), selection != batch.selectedDisplayRange,
           let storageSelection = batch.storageRange(forPendingDisplayRange: selection) {
            batch.selectedDisplayRange = selection
            batch.selectedStorageRange = storageSelection
        }
        let precompute = precomputePlainTypingBatchFlush(batch, parsed: parsed)
        let precomputeMS = parseMS + (CFAbsoluteTimeGetCurrent() - planStart) * 1_000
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
        if text != result.state.sourceText {
            text = result.state.sourceText
        }
        lastSyncedText = result.state.sourceText
        transitionWYSIWYGInteractionState(
            sourceText: result.state.sourceText,
            displaySelection: precompute.displaySelection,
            sourceSelection: precompute.safeSourceSelection,
            parsed: precompute.parsed,
            reason: .idleFlush,
            entryOrigin: .keyboard
        )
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
                "Plain typing batch flush. reason=\(reason, privacy: .public), active=\(diagnosticsActive, privacy: .public), batchID=\(batch.id, privacy: .public), totalMS=\(totalMS, privacy: .public), precomputeMS=\(precomputeMS, privacy: .public), applyMS=\(applyMS, privacy: .public), replacementLength=\(batch.replacementStorageLength, privacy: .public), sourceLength=\((batch.currentSourceText as NSString).length, privacy: .public), displayLength=\((batch.currentDisplayText as NSString).length, privacy: .public), \(self.wysiwygDebugFields(sourceSelection: precompute.safeSourceSelection, parsed: precompute.parsed), privacy: .public)"
            )
        }
        return true
    }
}
