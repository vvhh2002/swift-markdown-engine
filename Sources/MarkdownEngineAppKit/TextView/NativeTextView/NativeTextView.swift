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
import MarkdownEngineCore
import UniformTypeIdentifiers

final class NativeTextView: NSTextView {
    // MARK: Frame & overscroll state
    var baseContentHeight: CGFloat = 0
    var activeBottomOverscroll: CGFloat = 0
    var isApplyingManagedFrameSize = false
    var suppressAutoRevealOnce: Bool = false
    var suppressAutoRevealUntil: Date?
    var isHandlingPointerMouseDown: Bool = false
    var pointerScrollLockOrigin: NSPoint?
    var pointerScrollLockUntil: Date?
    var suppressTypingRevealUntil: Date?
    var typingRevealScrollOrigin: NSPoint?
    var isApplyingMarkedText: Bool = false
    var markedTextOriginalDisplayRange: NSRange?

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

    // MARK: Caret-workaround state
    var caretIndicatorObservation: NSKeyValueObservation?
    weak var observedCaretIndicator: NSView?
    var isApplyingCaretShift: Bool = false

    // MARK: Drag-select state
    var dragStartMouseScreenLoc: NSPoint?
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
        super.draw(dirtyRect)
        drawMarkdownBlockQuoteBars(in: dirtyRect)
    }

    func invalidateLineNumberRuler() {
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        (delegate as? NativeTextViewCoordinator)?.selectionEntryOrigin = .keyboard
        if isPlainDeleteBackwardKey(event),
           let coordinator = delegate as? NativeTextViewCoordinator,
           coordinator.textView(self, doCommandBy: #selector(NSResponder.deleteBackward(_:))) {
            return
        }
        if isPlainReturnKey(event),
           let coordinator = delegate as? NativeTextViewCoordinator,
           coordinator.handleNewlineCommand(in: self) {
            return
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            selectAll(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            paste(nil)
            return true
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            pasteAsPlainText(nil)
            return true
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            copyAsMarkdown(nil)
            return true
        }
        if modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "z",
           performCoreUndo?() == true {
            return true
        }
        if modifiers == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "z",
           performCoreRedo?() == true {
            return true
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            selectAll(nil)
            return true
        }
        if isTableRowInsertionShortcut(event),
           performTableEdit?(.insertRowBelow) == true {
            return true
        }
        if isTableRowDeletionShortcut(event),
           performTableEdit?(.deleteRow) == true {
            return true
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

    // AppKit skips textDidChange for setMarkedText, so markdown attrs (heading font, code-block bg) don't reach the marked range — restyle the affected paragraph to fix it.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        clearSyntheticMarkedTextRange()
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(string, replacementRange: sanitizedReplacementRange(replacementRange))
            return
        }
        let existingMarkedRange = markedRange()
        let isUpdatingExistingMarkedText = existingMarkedRange.location != NSNotFound && existingMarkedRange.length > 0
        let appKitReplacementRange = sanitizedReplacementRange(replacementRange)
        if markedTextOriginalDisplayRange == nil || !isUpdatingExistingMarkedText {
            markedTextOriginalDisplayRange = effectiveInsertionRange(replacementRange)
        }
        let compositionReplacementRange = markedTextOriginalDisplayRange ?? effectiveInsertionRange(replacementRange)
        isApplyingMarkedText = true
        defer { isApplyingMarkedText = false }
        super.setMarkedText(
            string,
            selectedRange: selectedRange,
            replacementRange: appKitReplacementRange
        )
        guard hasMarkedText(),
              let coord = delegate as? NativeTextViewCoordinator else { return }
        let markedText: String
        if let attributed = string as? NSAttributedString {
            markedText = attributed.string
        } else {
            markedText = String(describing: string)
        }
        coord.updateEditorComposition(
            markedText: markedText,
            replacementDisplayRange: compositionReplacementRange,
            markedSelection: selectedRange,
            textView: self
        )
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        let wasCommittingMarkedText = hasMarkedText() || markedTextOriginalDisplayRange != nil
        let compositionReplacementRange = markedTextOriginalDisplayRange
        clearSyntheticMarkedTextRange()
        let effectiveRange = compositionReplacementRange ?? effectiveInsertionRange(replacementRange)
        if wasCommittingMarkedText {
            super.unmarkText()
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
        super.insertText(insertString, replacementRange: replacementRange)
        if wasCommittingMarkedText {
            finishInputComposition()
        }
    }

    override func selectAll(_ sender: Any?) {
        setSelectedRange(NSRange(location: 0, length: currentTextLength()))
    }

    override func unmarkText() {
        let marked = markedRange()
        clearSyntheticMarkedTextRange()
        markedTextOriginalDisplayRange = nil
        if marked.location != NSNotFound, isUnsafeRange(marked) {
            return
        }
        super.unmarkText()
        if let coord = delegate as? NativeTextViewCoordinator {
            coord.editorSession.dispatch(.clearComposition)
        }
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
        if let coord = delegate as? NativeTextViewCoordinator {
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

    private func currentTextLength() -> Int {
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

    private func applyWYSIWYGSourceRevealInsertion(
        _ insertString: Any,
        replacementRange: NSRange,
        synchronizesVisibleSourceReveal: Bool = true
    ) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator else {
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

        let replacement = replacementString(from: insertString)
        let storageRange = displayState.storageRange(forDisplayRange: replacementRange)
        let storageEdit = MarkdownTypingRules.edit(
            for: displayState.storage,
            affectedRange: storageRange,
            replacement: replacement,
            configuration: coordinator.configuration.coreConfiguration,
            horizontalRuleFillColumnCount: coordinator.horizontalRuleFillColumnCount(for: self)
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
            preservesTouchedSourceReveal: true,
            suppressesTransientTypingReveal: true
        )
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

    deinit { caretIndicatorObservation?.invalidate() }
}
