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

    // MARK: Configuration
    var configuration: MarkdownEditorConfiguration = .default {
        didSet {
            overscrollPercent = configuration.overscroll.percent
            maxOverscrollPoints = configuration.overscroll.maxPoints
            minOverscrollPoints = configuration.overscroll.minPoints
        }
    }
    var overscrollPercent: CGFloat = MarkdownEditorConfiguration.default.overscroll.percent
    var maxOverscrollPoints: CGFloat = MarkdownEditorConfiguration.default.overscroll.maxPoints
    var minOverscrollPoints: CGFloat = MarkdownEditorConfiguration.default.overscroll.minPoints

    // MARK: Editor wiring
    var onPasteImage: ((NSPasteboard) -> String?)?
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

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Forward appearance changes to the embedder-supplied syntax highlighter
        // via the notification name it registered. The engine doesn't know any
        // app-specific notification names; this hook is opt-in per highlighter.
        if let name = configuration.services.syntaxHighlighter.appearanceDidChangeNotification {
            NotificationCenter.default.post(name: name, object: self)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawMarkdownBlockQuoteBars(in: dirtyRect)
    }

    override func keyDown(with event: NSEvent) {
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
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(string, replacementRange: sanitizedReplacementRange(replacementRange))
            return
        }
        let safeReplacementRange = sanitizedReplacementRange(replacementRange)
        super.setMarkedText(
            string,
            selectedRange: selectedRange,
            replacementRange: safeReplacementRange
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
            replacementDisplayRange: safeReplacementRange,
            markedSelection: selectedRange,
            textView: self
        )
        let marked = markedRange()
        guard marked.location != NSNotFound, marked.length > 0 else { return }
        let nsText = self.string as NSString
        let paragraph = nsText.paragraphRange(for: marked)
        coord.restyleParagraphs([paragraph], in: self)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        let effectiveRange = effectiveInsertionRange(replacementRange)
        if applyWYSIWYGSourceRevealInsertion(insertString, replacementRange: effectiveRange) {
            return
        }
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(
                insertString,
                replacementRange: sanitizedReplacementRange(replacementRange)
            )
            return
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    override func selectAll(_ sender: Any?) {
        setSelectedRange(NSRange(location: 0, length: currentTextLength()))
    }

    override func unmarkText() {
        let marked = markedRange()
        if marked.location != NSNotFound, isUnsafeRange(marked) {
            return
        }
        super.unmarkText()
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
        let nsText = string as NSString
        let context = MarkdownCompletionContext(
            text: string,
            selectedRange: selectedRange(),
            partialWordRange: safeRange,
            partialWord: nsText.substring(with: safeRange)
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

    private func applyWYSIWYGSourceRevealInsertion(_ insertString: Any, replacementRange: NSRange) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator,
              let displayState = coordinator.displayState,
              displayState.mode == .wysiwyg,
              displayRangeIsInsideActiveSourceReveal(
                  replacementRange,
                  displayState: displayState,
                  coordinator: coordinator
              ) else {
            return false
        }

        let replacement = replacementString(from: insertString)
        if coordinator.textView(self, shouldChangeTextIn: replacementRange, replacementString: replacement) == false {
            return true
        }

        let storageRange = displayState.storageRange(forDisplayRange: replacementRange)
        let insertedLength = (replacement as NSString).length
        return coordinator.applyWYSIWYGStorageEdit(
            MarkdownTextEdit(
                range: storageRange,
                replacement: replacement,
                selectedRange: NSRange(location: storageRange.location + insertedLength, length: 0)
            ),
            to: self,
            checksShouldChange: false,
            actionName: "Insert Text",
            reassertSelectionAsync: true
        )
    }

    private func displayRangeIsInsideActiveSourceReveal(
        _ displayRange: NSRange,
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> Bool {
        let activeTokens = displayState.activeTokenIndices.union(coordinator.activeTokenIndices)
        guard !activeTokens.isEmpty else { return false }

        let parsed = coordinator.parsedDocument(for: displayState.storage)
        return parsed.markup.descendants(includingSelf: true).contains { node in
            guard node.isSourceRevealWhenActive,
                  let tokenIndex = node.tokenIndex,
                  activeTokens.contains(tokenIndex),
                  let nodeDisplayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                return false
            }

            if displayRange.length == 0 {
                return displayRange.location >= nodeDisplayRange.location
                    && displayRange.location <= NSMaxRange(nodeDisplayRange)
            }

            return NSIntersectionRange(displayRange, nodeDisplayRange).length > 0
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

    deinit { caretIndicatorObservation?.invalidate() }
}
