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

    // AppKit skips textDidChange for setMarkedText, so markdown attrs (heading font, code-block bg) don't reach the marked range — restyle the affected paragraph to fix it.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(string, replacementRange: sanitizedReplacementRange(replacementRange))
            return
        }
        super.setMarkedText(
            string,
            selectedRange: selectedRange,
            replacementRange: sanitizedReplacementRange(replacementRange)
        )
        guard hasMarkedText(),
              let coord = delegate as? NativeTextViewCoordinator else { return }
        let marked = markedRange()
        guard marked.location != NSNotFound, marked.length > 0 else { return }
        let nsText = self.string as NSString
        let paragraph = nsText.paragraphRange(for: marked)
        coord.restyleParagraphs([paragraph], in: self)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if isUnsafeRange(replacementRange) {
            insertTextWithoutAppKitUndoCoalescing(
                insertString,
                replacementRange: sanitizedReplacementRange(replacementRange)
            )
            return
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    override func unmarkText() {
        let marked = markedRange()
        if marked.location != NSNotFound, isUnsafeRange(marked) {
            return
        }
        super.unmarkText()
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

    private func sanitizedReplacementRange(_ range: NSRange) -> NSRange {
        if range.location == NSNotFound {
            return NSRange(location: NSNotFound, length: 0)
        }
        return sanitizedRange(range, textLength: currentTextLength())
            ?? NSRange(location: min(max(0, selectedRange().location), currentTextLength()), length: 0)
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
        let location = min(max(0, range.location), textLength)
        let requestedLength = max(0, range.length)
        let availableLength = max(0, textLength - location)
        return NSRange(location: location, length: min(requestedLength, availableLength))
    }

    private func currentTextLength() -> Int {
        textStorage?.length ?? (string as NSString).length
    }

    private func insertTextWithoutAppKitUndoCoalescing(_ insertString: Any, replacementRange: NSRange) {
        let replacement = replacementString(from: insertString)
        let shouldChange = delegate?.textView?(
            self,
            shouldChangeTextIn: replacementRange,
            replacementString: replacement
        ) ?? true
        guard shouldChange else { return }

        if let attributed = insertString as? NSAttributedString {
            textStorage?.replaceCharacters(in: replacementRange, with: attributed)
        } else {
            textStorage?.replaceCharacters(in: replacementRange, with: replacement)
        }
        setSelectedRange(NSRange(
            location: replacementRange.location + (replacement as NSString).length,
            length: 0
        ))
        didChangeText()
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
