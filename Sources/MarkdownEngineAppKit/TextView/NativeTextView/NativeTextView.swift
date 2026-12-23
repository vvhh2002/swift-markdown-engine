//
//  NativeTextView.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//
//  AppKit `NSTextView` subclass used by the markdown editor. Stored state
//  lives here; behavior is split across `NativeTextView+<Feature>.swift`
//  files in this folder (frame & overscroll, caret workarounds, click remap,
//  paste handling, drag-select boost, task checkbox, spelling policy).
//
//  Bottom-overscroll math lives in `BottomOverscrollPolicy.swift`.
//  Pasteboard image inspection lives in `PasteboardImageReader.swift`.
//

import AppKit
import Foundation
import MarkdownEngineCore
import UniformTypeIdentifiers

final class NativeTextView: NSTextView {
    struct SourcePasteFastPathContext {
        let replacementRange: NSRange
        let replacementLength: Int
        let lineBreakCount: Int

        func matches(affectedRange: NSRange, replacementString: String?) -> Bool {
            affectedRange == replacementRange
                && replacementString.map { ($0 as NSString).length } == replacementLength
        }
    }

    struct DirectPointerSelectionSession {
        let anchorLocation: Int
        let startWindowPoint: NSPoint
        let startScreenLocation: NSPoint
        let scrollOrigin: NSPoint?
        var lastSelection: NSRange
    }

    enum PointerMouseDownPathDecision: Equatable {
        case directSelection
        case directDragSelection
        case superFallback(reason: String)
        case specialHandler(outcome: String)
    }

    // MARK: Frame & overscroll state
    var baseContentHeight: CGFloat = 0
    var activeBottomOverscroll: CGFloat = 0
    var isApplyingManagedFrameSize = false
    var suppressAutoRevealOnce: Bool = false
    var suppressAutoRevealUntil: Date?
    var isHandlingPointerMouseDown: Bool = false
    var pointerMouseDownMutationRevision: Int = 0
    var pointerScrollLockOrigin: NSPoint?
    var pointerScrollLockUntil: Date?
    var lastScrollWheelEventAt: Date?
    var suppressPostClickMomentumScrollUntil: Date?
    var suppressPostClickMomentumScrollOrigin: NSPoint?
    var suppressPostClickMomentumScrollStartedAt: Date?
    var initialWYSIWYGTopLockOrigin: NSPoint?
    var initialWYSIWYGTopLockSelection: NSRange?
    var initialWYSIWYGTopLockStartedAt: Date?
    var initialWYSIWYGTopLockUntil: Date?
    var suppressTypingRevealUntil: Date?
    var typingRevealScrollOrigin: NSPoint?
    var typingViewportAnchorOrigin: NSPoint?
    var typingViewportAnchorSelection: NSRange?
    var typingViewportAnchorStartedAt: Date?
    var typingViewportAnchorUntil: Date?
    var typingViewportAnchorReason: String?
    var typingViewportAnchorCaretWasVisible: Bool = false
    var pendingCaretRevealWorkItem: DispatchWorkItem?
    var pendingCaretRevealPolicy: MarkdownCaretRevealPolicy?
    var pendingCaretRevealReason: String?
    var pendingCaretRevealRange: NSRange?
    var pendingCaretRevealCoalescedCount = 0
    var pendingCaretRevealGeneration = 0
    var isApplyingMarkedText: Bool = false
    private var isUnmarkingForCommit = false
    var markedTextOriginalDisplayRange: NSRange?
    var pendingSourcePasteFastPath: SourcePasteFastPathContext?
    var isApplyingWYSIWYGMarkdownSourcePaste = false
    var suppressPointerStaticClickCorrectionUntil: Date?
    var sourcePasteDiagnosticsGeneration: Int = 0
    var sourcePasteDiagnosticsUntil: Date?
    var sourcePasteMainThreadProbe: SourcePasteMainThreadProbe?
    var sourcePasteFrameRecalcDeferredUntil: Date?
    var sourcePasteFrameRecalcNeedsFlush = false

    // MARK: Configuration
    var configuration: MarkdownEditorConfiguration = .default {
        didSet {
            overscrollPercent = configuration.overscroll.percent
            maxOverscrollPoints = configuration.overscroll.maxPoints
            minOverscrollPoints = configuration.overscroll.minPoints
            invalidateLineNumberRuler()
        }
    }
    var overscrollPercent: CGFloat = MarkdownEditorConfiguration.default.overscroll.percent
    var maxOverscrollPoints: CGFloat = MarkdownEditorConfiguration.default.overscroll.maxPoints
    var minOverscrollPoints: CGFloat = MarkdownEditorConfiguration.default.overscroll.minPoints

    // MARK: Editor wiring
    var onPasteImage: ((NSPasteboard) -> String?)?
    var onFileDrop: ((MarkdownEditorFileDropContext) -> String?)?
    var markdownClipboardSourceProvider: ((NSRange, String) -> String?)?
    var performCoreUndo: (() -> Bool)?
    var performCoreRedo: (() -> Bool)?
    var performTableEdit: ((MarkdownTableEditCommand) -> Bool)?
    weak var layoutBridge: LayoutBridge?
    var baseFont: NSFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)

    override var textContainerOrigin: NSPoint {
        var origin = super.textContainerOrigin
        origin.x += activeLineNumberTextOffset
        return origin
    }

    private var activeLineNumberTextOffset: CGFloat {
        guard configuration.textLayout.showsLineNumbers,
              let scrollView = enclosingScrollView,
              scrollView.hasVerticalRuler,
              scrollView.rulersVisible,
              let ruler = scrollView.verticalRulerView else {
            return 0
        }
        let width = ruler.ruleThickness
        guard width.isFinite, width > 0 else { return 0 }
        return width
    }

    // MARK: Caret-workaround state
    var caretIndicatorObservation: NSKeyValueObservation?
    weak var observedCaretIndicator: NSView?
    var isApplyingCaretShift: Bool = false

    // MARK: Drag-select state
    var dragStartMouseScreenLoc: NSPoint?
    var directPointerSelectionSession: DirectPointerSelectionSession?
    var lastPointerMouseDownPathDecision: PointerMouseDownPathDecision?
    var lastPointerActivationDetail: String?
    private var syntheticMarkedTextRange: NSRange?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Forward appearance changes to the embedder-supplied syntax highlighter
        // via the notification name it registered. The engine doesn't know any
        // app-specific notification names; this hook is opt-in per highlighter.
        if let name = configuration.services.syntaxHighlighter.appearanceDidChangeNotification {
            NotificationCenter.default.post(name: name, object: self)
        }
        invalidateLineNumberRuler()
    }

    override func draw(_ dirtyRect: NSRect) {
        let diagnosticsActive = isSourcePasteDiagnosticsActive
        let drawStart = CFAbsoluteTimeGetCurrent()
        if diagnosticsActive {
            markSourcePasteDiagnostics("draw.begin")
        }
        super.draw(dirtyRect)
        let superMS = (CFAbsoluteTimeGetCurrent() - drawStart) * 1_000
        let blockQuoteStart = CFAbsoluteTimeGetCurrent()
        drawMarkdownBlockQuoteBars(in: dirtyRect)
        let totalMS = (CFAbsoluteTimeGetCurrent() - drawStart) * 1_000
        if diagnosticsActive || totalMS > 20 {
            markdownEditorLogger.debug(
                "Source paste draw pass. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), superMS=\(superMS, privacy: .public), blockQuoteMS=\((CFAbsoluteTimeGetCurrent() - blockQuoteStart) * 1_000, privacy: .public), dirty=(\(dirtyRect.origin.x, privacy: .public), \(dirtyRect.origin.y, privacy: .public), \(dirtyRect.size.width, privacy: .public), \(dirtyRect.size.height, privacy: .public)), textLength=\(self.currentTextLength(), privacy: .public)"
            )
            if diagnosticsActive {
                markSourcePasteDiagnostics("draw.end")
            }
        }
    }

    func invalidateLineNumberRuler() {
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        let coordinator = delegate as? NativeTextViewCoordinator
        coordinator?.selectionEntryOrigin = .keyboard
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        if event.charactersIgnoringModifiers == "\u{1b}",
           let coordinator,
           coordinator.collapseWYSIWYGEditingState(reason: .escape, textView: self) {
            return
        }
        if isPlainDeleteBackwardKey(event),
           let coordinator {
            coordinator.flushPendingPlainTypingBatch(reason: "deleteBackwardKey", textView: self)
            if coordinator.textView(self, doCommandBy: #selector(NSResponder.deleteBackward(_:))) {
                return
            }
        }
        if isPlainReturnKey(event),
           let coordinator {
            coordinator.flushPendingPlainTypingBatch(reason: "newlineKey", textView: self)
            if coordinator.handleNewlineCommand(in: self) {
                return
            }
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            coordinator?.flushPendingPlainTypingBatch(reason: "selectAllKey", textView: self)
            selectAll(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let shouldResign = super.resignFirstResponder()
        if shouldResign {
            (delegate as? NativeTextViewCoordinator)?.collapseWYSIWYGEditingState(reason: .focusLoss, textView: self)
        }
        return shouldResign
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let coordinator = delegate as? NativeTextViewCoordinator
        if modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            coordinator?.flushPendingPlainTypingBatch(reason: "pasteShortcut", textView: self)
            paste(nil)
            return true
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            coordinator?.flushPendingPlainTypingBatch(reason: "plainPasteShortcut", textView: self)
            pasteAsPlainText(nil)
            return true
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            coordinator?.flushPendingPlainTypingBatch(reason: "copyMarkdownShortcut", textView: self)
            copyAsMarkdown(nil)
            return true
        }
        if modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            if performCoreUndo?() == true {
                return true
            }
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            if performCoreRedo?() == true {
                return true
            }
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            coordinator?.flushPendingPlainTypingBatch(reason: "selectAllShortcut", textView: self)
            selectAll(nil)
            return true
        }
        if isTableRowInsertionShortcut(event) {
            coordinator?.flushPendingPlainTypingBatch(reason: "tableInsertShortcut", textView: self)
            if performTableEdit?(.insertRowBelow) == true {
                return true
            }
        }
        if isTableRowDeletionShortcut(event) {
            coordinator?.flushPendingPlainTypingBatch(reason: "tableDeleteShortcut", textView: self)
            if performTableEdit?(.deleteRow) == true {
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    private func isPlainReturnKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.isEmpty else { return false }
        let input = event.charactersIgnoringModifiers
        return event.keyCode == 36 || event.keyCode == 76 || input == "\r" || input == "\n"
    }

    private func isPlainDeleteBackwardKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return modifiers.isEmpty && event.keyCode == 51
    }

    private func isTableRowInsertionShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let usesCommandOrControl = modifiers == .command || modifiers == .control
        guard usesCommandOrControl else { return false }
        let input = event.charactersIgnoringModifiers
        return event.keyCode == 36 || input == "\r" || input == "\n"
    }

    private func isTableRowDeletionShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let usesCommandOrControl = modifiers == [.command, .shift] || modifiers == [.control, .shift]
        guard usesCommandOrControl else { return false }
        let input = event.charactersIgnoringModifiers
        return event.keyCode == 51 || event.keyCode == 117 || input == "\u{7F}" || input == "\u{8}"
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        // Flush while the view still matches the batch, before AppKit inserts
        // temporary characters and the pending display can no longer be mapped.
        var replacementRange = replacementRange
        if let coordinator = delegate as? NativeTextViewCoordinator,
           let pending = coordinator.pendingPlainTypingBatch,
           coordinator.flushPendingPlainTypingBatch(reason: "beginComposition", textView: self) {
            replacementRange = pending.remappedDisplayRange(replacementRange, afterFlush: coordinator.displayState)
        }
        let existingMarkedRange = markedRange()
        let isUpdatingExistingMarkedText = existingMarkedRange.location != NSNotFound && existingMarkedRange.length > 0
        let markedText = replacementString(from: string)
        if markedText.isEmpty, !isUnmarkingForCommit, isUpdatingExistingMarkedText,
           markedTextOriginalDisplayRange != nil {
            insertText("", replacementRange: existingMarkedRange)
            return
        }
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(string, replacementRange: sanitizedReplacementRange(replacementRange))
            return
        }
        let requestedReplacementRange = effectiveInsertionRange(replacementRange)
        let appKitReplacementRange: NSRange
        if replacementRange.location == NSNotFound, isUpdatingExistingMarkedText {
            appKitReplacementRange = existingMarkedRange
        } else if replacementRange.location == NSNotFound {
            appKitReplacementRange = requestedReplacementRange
        } else {
            appKitReplacementRange = sanitizedReplacementRange(replacementRange)
        }
        if markedTextOriginalDisplayRange == nil || !isUpdatingExistingMarkedText {
            markedTextOriginalDisplayRange = requestedReplacementRange
        }
        let compositionReplacementRange = markedTextOriginalDisplayRange ?? requestedReplacementRange
        clearSyntheticMarkedTextRange()
        isApplyingMarkedText = true
        defer { isApplyingMarkedText = false }
        super.setMarkedText(
            string,
            selectedRange: selectedRange,
            replacementRange: appKitReplacementRange
        )
        if !super.hasMarkedText() {
            let markedLength = (markedText as NSString).length
            installSyntheticMarkedTextRange(NSRange(location: appKitReplacementRange.location, length: markedLength))
        }
        guard hasMarkedText() else {
            finishInputComposition()
            return
        }
        (delegate as? NativeTextViewCoordinator)?.updateEditorComposition(
            markedText: markedText,
            replacementDisplayRange: compositionReplacementRange,
            markedSelection: selectedRange
        )
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        // unmarkText can synchronously call insertText with the old preedit.
        // Only the outer insert owns the candidate and the undo transaction.
        guard !isUnmarkingForCommit else { return }
        let wasCommittingMarkedText = hasMarkedText() || markedTextOriginalDisplayRange != nil
        let compositionReplacementRange = markedTextOriginalDisplayRange
        // AppKit can report a collapsed marked range at EOF even without a
        // composition. Ordinary typing must use the actual insertion point.
        let committedMarkedRange = wasCommittingMarkedText && !isApplyingWYSIWYGMarkdownSourcePaste
            ? sanitizedQueryRange(markedRange()) : nil
        clearSyntheticMarkedTextRange()
        let effectiveRange = compositionReplacementRange ?? committedMarkedRange
            ?? effectiveInsertionRange(replacementRange)
        if wasCommittingMarkedText {
            // Applying the candidate can trigger another unmark via setSelectedRange.
            // Consume this range before calling back into AppKit.
            markedTextOriginalDisplayRange = nil
            isUnmarkingForCommit = true
            super.unmarkText()
            isUnmarkingForCommit = false
        }
        if wasCommittingMarkedText,
           commitInputComposition(
               insertString,
               replacementDisplayRange: compositionReplacementRange ?? effectiveRange
           ) {
            finishInputComposition()
            return
        }
        if applyWYSIWYGSourceRevealInsertion(
            insertString,
            replacementRange: effectiveRange,
            synchronizesVisibleSourceReveal: !wasCommittingMarkedText
        ) {
            finishInputComposition()
            return
        }
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(
                insertString,
                replacementRange: sanitizedReplacementRange(replacementRange)
            )
            finishInputComposition()
            return
        }
        super.insertText(insertString, replacementRange: wasCommittingMarkedText ? effectiveRange : replacementRange)
        if wasCommittingMarkedText {
            finishInputComposition()
        }
    }

    override func selectAll(_ sender: Any?) {
        setSelectedRangeIfNeeded(NSRange(location: 0, length: currentTextLength()))
    }

    func prepareForDocumentReplacement() {
        if hasMarkedText() || markedTextOriginalDisplayRange != nil {
            // The normal unmark path commits the preedit into the current binding.
            isUnmarkingForCommit = true
            clearSyntheticMarkedTextRange()
            markedTextOriginalDisplayRange = nil
            super.unmarkText()
            inputContext?.discardMarkedText()
            isUnmarkingForCommit = false
        }
        pendingSourcePasteFastPath = nil
        pendingCaretRevealGeneration &+= 1
        pendingCaretRevealWorkItem?.cancel()
        pendingCaretRevealWorkItem = nil
        pendingCaretRevealPolicy = nil
        pendingCaretRevealRange = nil
        pendingCaretRevealReason = nil
        pendingCaretRevealCoalescedCount = 0
        clearInitialWYSIWYGTopLock(reason: "documentReplacement", expectedDeadline: nil)
        pointerMouseDownMutationRevision &+= 1
        pointerScrollLockOrigin = nil
        pointerScrollLockUntil = nil
        suppressPostClickMomentumScrollUntil = nil
        suppressPostClickMomentumScrollOrigin = nil
        suppressPostClickMomentumScrollStartedAt = nil
        suppressTypingRevealUntil = nil
        typingRevealScrollOrigin = nil
        typingViewportAnchorOrigin = nil
        typingViewportAnchorUntil = nil
        suppressAutoRevealOnce = false
        suppressAutoRevealUntil = nil
        suppressPointerStaticClickCorrectionUntil = nil
    }

    override func unmarkText() {
        guard !isUnmarkingForCommit else { return }
        let marked = markedRange()
        if marked.location != NSNotFound, isUnsafeRange(marked) {
            clearSyntheticMarkedTextRange()
            finishInputComposition()
            return
        }
        if !isApplyingMarkedText, markedTextOriginalDisplayRange != nil,
           marked.location != NSNotFound, marked.length > 0 {
            // Accept the literal preedit with the same replacement range as a candidate.
            insertText((string as NSString).substring(with: marked), replacementRange: marked)
            return
        }
        clearSyntheticMarkedTextRange()
        super.unmarkText()
        finishInputComposition()
    }

    override func hasMarkedText() -> Bool {
        if let range = syntheticMarkedTextRange,
           range.location != NSNotFound,
           range.length > 0 {
            return true
        }
        return super.hasMarkedText()
    }

    override func markedRange() -> NSRange {
        if let range = syntheticMarkedTextRange {
            return range
        }
        return super.markedRange()
    }

    func installSyntheticMarkedTextRange(_ range: NSRange) {
        guard let safeRange = sanitizedRange(range, textLength: currentTextLength()),
              safeRange.length > 0 else {
            syntheticMarkedTextRange = nil
            return
        }
        syntheticMarkedTextRange = safeRange
    }

    func clearSyntheticMarkedTextRange() {
        syntheticMarkedTextRange = nil
    }

    func finishInputComposition() {
        markedTextOriginalDisplayRange = nil
        if let coord = delegate as? NativeTextViewCoordinator, coord.editorSession.state.composition != nil {
            coord.editorSession.dispatch(.clearComposition)
        }
    }

    override func attributedSubstring(
        forProposedRange range: NSRange,
        actualRange: NSRangePointer?
    ) -> NSAttributedString? {
        guard let safeRange = sanitizedQueryRange(range) else {
            actualRange?.pointee = NSRange(location: NSNotFound, length: 0)
            return nil
        }
        actualRange?.pointee = safeRange
        guard safeRange.length > 0 else {
            return NSAttributedString(string: "")
        }
        return super.attributedSubstring(forProposedRange: safeRange, actualRange: actualRange)
    }

    override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let safeRange = sanitizedQueryRange(range) else {
            actualRange?.pointee = NSRange(location: NSNotFound, length: 0)
            return super.firstRect(forCharacterRange: selectedRange(), actualRange: actualRange)
        }
        actualRange?.pointee = safeRange
        return super.firstRect(forCharacterRange: safeRange, actualRange: actualRange)
    }

    override func completions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>?
    ) -> [String]? {
        guard let safeRange = sanitizedQueryRange(charRange) else {
            return superCompletions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }
        let context = MarkdownCompletionContext.make(
            text: string,
            selectedRange: selectedRange(),
            partialWordRange: safeRange
        )
        let completions = configuration.services.completions.completions(for: context)
        guard !completions.isEmpty else {
            return superCompletions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }
        index?.pointee = 0
        return completions
    }

    private func superCompletions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>?
    ) -> [String]? {
        if let index {
            return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }
        var selectedIndex = -1
        return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: &selectedIndex)
    }

    private func sanitizedReplacementRange(_ range: NSRange) -> NSRange {
        if range.location == NSNotFound {
            return NSRange(location: NSNotFound, length: 0)
        }
        return inputCompositionSession().clampedDisplayRange(
            range,
            fallback: selectedRange()
        )
    }

    private func effectiveInsertionRange(_ range: NSRange) -> NSRange {
        if range.location == NSNotFound {
            return sanitizedRange(selectedRange(), textLength: currentTextLength())
                ?? NSRange(location: min(max(0, selectedRange().location), currentTextLength()), length: 0)
        }
        return sanitizedReplacementRange(range)
    }

    private func isUnsafeRange(_ range: NSRange) -> Bool {
        guard range.location != NSNotFound else { return false }
        let textLength = currentTextLength()
        guard range.location >= 0,
              range.length >= 0,
              range.location <= textLength,
              range.length <= textLength - range.location else {
            return true
        }
        return false
    }

    private func sanitizedQueryRange(_ range: NSRange) -> NSRange? {
        if range.location == NSNotFound {
            return nil
        }
        return sanitizedRange(range, textLength: currentTextLength())
    }

    private func sanitizedRange(_ range: NSRange, textLength: Int) -> NSRange? {
        guard range.location != NSNotFound else { return nil }
        return MarkdownInputCompositionSession(
            displayLength: textLength,
            storageLength: textLength
        ).clampedDisplayRange(range)
    }

    func currentTextLength() -> Int {
        textStorage?.length ?? (string as NSString).length
    }

    private func inputCompositionSession() -> MarkdownInputCompositionSession {
        let displayLength = currentTextLength()
        let state = (delegate as? NativeTextViewCoordinator)?.displayState
        let storageLength = state.map { ($0.storage as NSString).length } ?? displayLength
        return MarkdownInputCompositionSession(
            displayLength: displayLength,
            storageLength: storageLength,
            displayState: state
        )
    }

    private func insertTextWithoutAppKitUndoCoalescing(_ insertString: Any, replacementRange: NSRange) {
        let replacement = replacementString(from: insertString)
        if let coordinator = delegate as? NativeTextViewCoordinator {
            _ = coordinator.applyNativeTextEdit(
                textView: self,
                affectedDisplayRange: replacementRange,
                replacement: replacement,
                reason: "insertTextFallback"
            )
            return
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    private func commitInputComposition(
        _ insertString: Any,
        replacementDisplayRange: NSRange
    ) -> Bool {
        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let displayState = coordinator.displayState,
              displayState.mode == configuration.editingMode else {
            return false
        }
        let replacement = replacementString(from: insertString)
        if replacement.isEmpty {
            // Cancel the preedit without replacing the original selection or recording an edit.
            let wasProgrammatic = coordinator.isProgrammaticEdit
            coordinator.isProgrammaticEdit = true
            defer { coordinator.isProgrammaticEdit = wasProgrammatic }
            let display = displayState.display as NSString
            let selection = sanitizedRange(replacementDisplayRange, textLength: display.length)
                ?? coordinator.editorSession.state.selection.displayRange
            AppKitRenderAdapter.applyDisplayText(displayState.display, to: self)
            setSelectedRangeIfNeeded(selection)
            if selection.length > 0 {
                coordinator.restyleTextView(
                    self,
                    paragraphCandidates: [display.paragraphRange(for: selection)],
                    document: coordinator.editorSession.state.parsedDocument
                )
            }
            return true
        }
        let replacementLength = (replacement as NSString).length
        let state = coordinator.updateEditorComposition(
            markedText: replacement,
            replacementDisplayRange: replacementDisplayRange,
            markedSelection: NSRange(location: replacementLength, length: 0),
            committing: true
        ).state
        guard let selection = state.composition?.replacementSelection else { return false }
        if displayState.mode == .source {
            let result = coordinator.editorSession.dispatch(
                .commitComposition(replacement, replacementSelection: selection, source: .typing)
            )
            coordinator.applyEditorSessionResult(result, to: self, reason: "typing")
            return true
        }
        let storageRange = selection.storageRange
        return coordinator.applyWYSIWYGStorageEdit(
            MarkdownTextEdit(
                range: storageRange,
                replacement: replacement,
                selectedRange: NSRange(location: storageRange.location + replacementLength, length: 0)
            ),
            to: self,
            checksShouldChange: false,
            actionName: "Commit Marked Text",
            preservesTouchedSourceReveal: coordinator.shouldPreserveTouchedSourceReveal(
                for: replacementDisplayRange,
                displayText: displayState.display,
                displayState: displayState
            ),
            suppressesTransientTypingReveal: true
        )
    }

    private func applyWYSIWYGSourceRevealInsertion(
        _ insertString: Any,
        replacementRange: NSRange,
        synchronizesVisibleSourceReveal: Bool = true
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator else {
            return false
        }
        let replacement = replacementString(from: insertString)
        var replacementRange = replacementRange
        if let pending = coordinator.pendingPlainTypingBatch {
            // The delegate owns the pending projection and will remap the next
            // edit if a structural character ends the batch.
            guard isApplyingWYSIWYGMarkdownSourcePaste else { return false }
            if coordinator.flushPendingPlainTypingBatch(reason: "markdownPaste", textView: self) {
                replacementRange = pending.remappedDisplayRange(replacementRange, afterFlush: coordinator.displayState)
            }
        }
        if !isApplyingWYSIWYGMarkdownSourcePaste, synchronizesVisibleSourceReveal,
           !coordinator.shouldRunTypingRules(replacement: replacement, affectedRange: replacementRange),
           coordinator.displayState?.display == string {
            return false
        }
        if synchronizesVisibleSourceReveal {
            coordinator.synchronizeVisibleSourceRevealTextIfNeeded(
                self,
                touchedDisplayRange: replacementRange
            )
        }
        guard
              let displayState = coordinator.displayState,
              displayState.mode == .wysiwyg,
              coordinator.displayRangeTouchesActiveSourceReveal(
                  replacementRange,
                  displayState: displayState
              ) else {
            return false
        }

        let mappedStorageRange = displayState.storageRange(forDisplayRange: replacementRange)
        let storageRange = adjustedStorageRangeForWYSIWYGMarkdownSourcePaste(
            mappedStorageRange,
            replacement: replacement,
            displayState: displayState,
            coordinator: coordinator
        )
        let storageEdit = MarkdownTypingRules.edit(
            for: displayState.storage,
            affectedRange: storageRange,
            replacement: replacement,
            configuration: coordinator.configuration.coreConfiguration,
            horizontalRuleFillColumnCount: coordinator.horizontalRuleFillColumnCount(for: self),
            markup: coordinator.parsedDocument(for: displayState.storage).markup
        ) ?? MarkdownTextEdit(
            range: storageRange,
            replacement: replacement,
            selectedRange: NSRange(location: storageRange.location + (replacement as NSString).length, length: 0)
        )
        return coordinator.applyWYSIWYGStorageEdit(
            storageEdit,
            to: self,
            checksShouldChange: false,
            actionName: "Insert Text",
            reassertSelectionAsync: true,
            preservesTouchedSourceReveal: !isApplyingWYSIWYGMarkdownSourcePaste,
            suppressesTransientTypingReveal: true
        )
    }

    private func adjustedStorageRangeForWYSIWYGMarkdownSourcePaste(
        _ storageRange: NSRange,
        replacement: String,
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> NSRange {
        guard isApplyingWYSIWYGMarkdownSourcePaste,
              shouldExpandHeadingReplacementForMarkdownSourcePaste(replacement) else {
            return storageRange
        }

        let parsed = coordinator.parsedDocument(for: displayState.storage)
        for node in parsed.markup.descendants(includingSelf: true) {
            guard case .heading = node.kind,
                  let contentRange = node.contentRange,
                  storageRange.location == contentRange.location else {
                continue
            }
            let expandedEnd = max(NSMaxRange(storageRange), NSMaxRange(node.range))
            let expandedRange = NSRange(location: node.range.location, length: expandedEnd - node.range.location)
            markdownEditorLogger.debug(
                "WYSIWYG markdown paste expanded heading replacement. original=(\(storageRange.location, privacy: .public), \(storageRange.length, privacy: .public)), expanded=(\(expandedRange.location, privacy: .public), \(expandedRange.length, privacy: .public)), content=(\(contentRange.location, privacy: .public), \(contentRange.length, privacy: .public)), replacementLength=\((replacement as NSString).length, privacy: .public)"
            )
            return expandedRange
        }

        return storageRange
    }

    private func shouldExpandHeadingReplacementForMarkdownSourcePaste(_ replacement: String) -> Bool {
        let trimmed = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if replacement.contains(where: \.isNewline) {
            return true
        }

        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let blockPatterns = [
            #"^\s{0,3}#{1,6}\s+\S"#,
            #"^\s{0,3}([-*+]|\d+[.)])\s+\S"#,
            #"^\s{0,3}[-*+]\s+\[[ xX]\]\s+\S"#,
            #"^\s{0,3}(```|~~~)"#,
            #"^\s{0,3}>\s+\S"#,
            #"^\s*\|.+\|\s*$"#
        ]
        return blockPatterns.contains { pattern in
            firstLine.range(of: pattern, options: .regularExpression) != nil
        }
    }

    private func replacementString(from insertString: Any) -> String {
        if let string = insertString as? String {
            return string
        }
        if let attributed = insertString as? NSAttributedString {
            return attributed.string
        }
        return "\(insertString)"
    }

    deinit {
        sourcePasteMainThreadProbe?.stop(reason: "textViewDeinit")
        caretIndicatorObservation?.invalidate()
    }
}

final class SourcePasteMainThreadProbe {
    private let generation: Int
    private let documentLength: Int
    private let lineBreakCount: Int
    private let startedAt: CFAbsoluteTime
    private let runLoop: CFRunLoop
    private let lock = NSLock()

    private var observer: CFRunLoopObserver?
    private var timer: DispatchSourceTimer?
    private var lastActivityAt: CFAbsoluteTime
    private var lastActivityName = "none"
    private var lastMode = "none"
    private var phase = "starting"
    private var stopped = false

    init(generation: Int, documentLength: Int, lineBreakCount: Int) {
        self.generation = generation
        self.documentLength = documentLength
        self.lineBreakCount = lineBreakCount
        self.startedAt = CFAbsoluteTimeGetCurrent()
        self.lastActivityAt = startedAt
        self.runLoop = CFRunLoopGetMain()
    }

    func start() {
        let activities: CFRunLoopActivity = [
            .entry,
            .beforeTimers,
            .beforeSources,
            .beforeWaiting,
            .afterWaiting,
            .exit
        ]
        observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            activities.rawValue,
            true,
            0
        ) { [weak self] _, activity in
            self?.recordRunLoopActivity(activity)
        }
        if let observer {
            CFRunLoopAddObserver(runLoop, observer, .commonModes)
        }

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.watchdogTick()
        }
        self.timer = timer
        timer.resume()

        markdownEditorLogger.debug(
            "Source paste main probe started. generation=\(self.generation, privacy: .public), documentLength=\(self.documentLength, privacy: .public), lineBreaks=\(self.lineBreakCount, privacy: .public), mode=\(self.currentRunLoopMode(), privacy: .public)"
        )
    }

    func mark(_ nextPhase: String) {
        let elapsedMS = elapsedMilliseconds()
        lock.lock()
        phase = nextPhase
        let lastActivity = lastActivityName
        let mode = lastMode
        let sinceActivityMS = (CFAbsoluteTimeGetCurrent() - lastActivityAt) * 1_000
        lock.unlock()

        markdownEditorLogger.debug(
            "Source paste phase. generation=\(self.generation, privacy: .public), phase=\(nextPhase, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), lastRunLoopActivity=\(lastActivity, privacy: .public), lastRunLoopMode=\(mode, privacy: .public), sinceRunLoopActivityMS=\(sinceActivityMS, privacy: .public)"
        )
    }

    func stop(reason: String) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        stopped = true
        let lastActivity = lastActivityName
        let mode = lastMode
        let phaseSnapshot = phase
        let sinceActivityMS = (CFAbsoluteTimeGetCurrent() - lastActivityAt) * 1_000
        lock.unlock()

        if let observer {
            CFRunLoopRemoveObserver(runLoop, observer, .commonModes)
        }
        timer?.cancel()
        observer = nil
        timer = nil

        markdownEditorLogger.debug(
            "Source paste main probe stopped. generation=\(self.generation, privacy: .public), reason=\(reason, privacy: .public), elapsedMS=\(self.elapsedMilliseconds(), privacy: .public), phase=\(phaseSnapshot, privacy: .public), lastRunLoopActivity=\(lastActivity, privacy: .public), lastRunLoopMode=\(mode, privacy: .public), sinceRunLoopActivityMS=\(sinceActivityMS, privacy: .public)"
        )
    }

    private func recordRunLoopActivity(_ activity: CFRunLoopActivity) {
        let now = CFAbsoluteTimeGetCurrent()
        let name = Self.activityName(activity)
        let mode = currentRunLoopMode()

        lock.lock()
        let previousAt = lastActivityAt
        let previousName = lastActivityName
        let previousMode = lastMode
        let phaseSnapshot = phase
        let isStopped = stopped
        lastActivityAt = now
        lastActivityName = name
        lastMode = mode
        lock.unlock()

        guard !isStopped else { return }
        let gapMS = (now - previousAt) * 1_000
        if gapMS > 250 {
            markdownEditorLogger.debug(
                "Source paste main runloop resumed. generation=\(self.generation, privacy: .public), gapMS=\(gapMS, privacy: .public), fromActivity=\(previousName, privacy: .public), fromMode=\(previousMode, privacy: .public), toActivity=\(name, privacy: .public), toMode=\(mode, privacy: .public), phase=\(phaseSnapshot, privacy: .public), elapsedMS=\(self.elapsedMilliseconds(at: now), privacy: .public)"
            )
        }
    }

    private func watchdogTick() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let isStopped = stopped
        let lastActivity = lastActivityName
        let mode = lastMode
        let phaseSnapshot = phase
        let sinceActivityMS = (now - lastActivityAt) * 1_000
        lock.unlock()

        guard !isStopped else { return }
        markdownEditorLogger.debug(
            "Source paste main watchdog. generation=\(self.generation, privacy: .public), elapsedMS=\(self.elapsedMilliseconds(at: now), privacy: .public), phase=\(phaseSnapshot, privacy: .public), lastRunLoopActivity=\(lastActivity, privacy: .public), lastRunLoopMode=\(mode, privacy: .public), sinceRunLoopActivityMS=\(sinceActivityMS, privacy: .public), currentMode=\(self.currentRunLoopMode(), privacy: .public)"
        )
    }

    private func elapsedMilliseconds(at now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> Double {
        (now - startedAt) * 1_000
    }

    private func currentRunLoopMode() -> String {
        guard let mode = CFRunLoopCopyCurrentMode(runLoop) else {
            return "none"
        }
        return mode.rawValue as String
    }

    private static func activityName(_ activity: CFRunLoopActivity) -> String {
        switch activity {
        case .entry:
            return "entry"
        case .beforeTimers:
            return "beforeTimers"
        case .beforeSources:
            return "beforeSources"
        case .beforeWaiting:
            return "beforeWaiting"
        case .afterWaiting:
            return "afterWaiting"
        case .exit:
            return "exit"
        default:
            return "activity-\(activity.rawValue)"
        }
    }
}

extension NativeTextView {
    @discardableResult
    func beginSourcePasteDiagnostics(
        replacementLength: Int,
        lineBreakCount: Int,
        replacementRange: NSRange
    ) -> Int {
        sourcePasteDiagnosticsGeneration += 1
        sourcePasteDiagnosticsUntil = Date().addingTimeInterval(35)
        sourcePasteMainThreadProbe?.stop(reason: "replaced")
        let probe = SourcePasteMainThreadProbe(
            generation: sourcePasteDiagnosticsGeneration,
            documentLength: replacementLength,
            lineBreakCount: lineBreakCount
        )
        sourcePasteMainThreadProbe = probe
        probe.start()
        markdownEditorLogger.debug(
            "Source paste diagnostics armed. generation=\(self.sourcePasteDiagnosticsGeneration, privacy: .public), replacement=(\(replacementRange.location, privacy: .public), \(replacementRange.length, privacy: .public)), replacementLength=\(replacementLength, privacy: .public), lineBreaks=\(lineBreakCount, privacy: .public)"
        )
        return sourcePasteDiagnosticsGeneration
    }

    func markSourcePasteDiagnostics(_ phase: String) {
        guard isSourcePasteDiagnosticsActive else { return }
        sourcePasteMainThreadProbe?.mark(phase)
    }

    func stopSourcePasteDiagnostics(reason: String) {
        sourcePasteDiagnosticsUntil = nil
        sourcePasteMainThreadProbe?.stop(reason: reason)
        sourcePasteMainThreadProbe = nil
    }

    var isSourcePasteDiagnosticsActive: Bool {
        guard let deadline = sourcePasteDiagnosticsUntil else { return false }
        if Date() < deadline {
            return true
        }
        sourcePasteDiagnosticsUntil = nil
        sourcePasteMainThreadProbe?.stop(reason: "expired")
        sourcePasteMainThreadProbe = nil
        return false
    }
}
