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
    func dispatchEditorTextEdit(
        _ edit: MarkdownTextEdit,
        source: EditorCommandSource,
        storageText: String,
        displayState: MarkdownDisplayState?,
        displaySelection: NSRange?
    ) -> EditorTransactionResult {
        syncEditorSession(
            storageText: storageText,
            displayState: displayState,
            displaySelection: displaySelection
        )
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
        preservesTouchedSourceReveal: Bool = false
    ) -> Bool {
        guard textView.undoManager?.isUndoing != true,
              textView.undoManager?.isRedoing != true else {
            return false
        }
        let nativeEdit = nativeTextEdit(
            textView: textView,
            affectedDisplayRange: affectedDisplayRange,
            replacement: replacement
        )
        if preservesTouchedSourceReveal,
           configuration.editingMode == .wysiwyg,
           displayState?.mode == .wysiwyg {
            return applyWYSIWYGStorageEdit(
                nativeEdit.edit,
                to: textView,
                checksShouldChange: false,
                reassertSelectionAsync: true,
                preservesTouchedSourceReveal: true
            )
        }
        let result = dispatchEditorTextEdit(
            nativeEdit.edit,
            source: source,
            storageText: nativeEdit.storageText,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        let revealPolicy: MarkdownCaretRevealPolicy? = replacement.count > 1 ? .center : nil
        return applyEditorSessionResult(result, to: textView, reason: reason, revealPolicy: revealPolicy)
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
    func applyEditorSessionResult(
        _ result: EditorTransactionResult,
        to textView: NSTextView,
        reason: String,
        revealPolicy: MarkdownCaretRevealPolicy? = nil
    ) -> Bool {
        guard result.didChangeDocument || result.didChangeSelection else { return false }
        if result.didChangeDocument {
            invalidateSelectionDerivedWork()
        }
        let nextState = result.state
        let nextDisplay = nextState.displayState.display
        let displayLength = (nextDisplay as NSString).length
        let selection = clampedEditorRange(nextState.selection.displayRange, length: displayLength)

        let applyResult = {
            self.isProgrammaticEdit = true
            defer { self.isProgrammaticEdit = false }

            self.displayState = nextState.displayState
            self.wikiLinkMetadata = nextState.displayState.wikiLinkMetadata
            self.lastSyncedText = nextState.sourceText
            self.text = nextState.sourceText
            self.activeTokenIndices = nextState.activeTokenIndices

            AppKitRenderAdapter.applyDisplayText(nextDisplay, to: textView)
            textView.setSelectedRange(selection)
            self.restyleTextView(
                textView,
                paragraphCandidates: self.restyleParagraphCandidates(
                    for: result,
                    displayText: nextDisplay,
                    fallbackSelection: selection
                ),
                tokens: nextState.parsedDocument.tokens,
                document: nextState.parsedDocument
            )
            self.updateCodeBlockSelection(textView: textView, tokens: nextState.parsedDocument.tokens)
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
