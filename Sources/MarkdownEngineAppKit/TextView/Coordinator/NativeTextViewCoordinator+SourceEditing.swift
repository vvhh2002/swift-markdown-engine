//
//  NativeTextViewCoordinator+SourceEditing.swift
//  MarkdownEngine
//
//  Applies Core text edits to the AppKit source-mode text storage.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    @discardableResult
    func applySourceTextEdit(
        _ edit: MarkdownTextEdit,
        to textView: NSTextView,
        checksShouldChange: Bool = true,
        actionName: String? = nil
    ) -> Bool {
        let length = (textView.string as NSString).length
        guard edit.range.location >= 0,
              edit.range.length >= 0,
              NSMaxRange(edit.range) <= length else {
            return false
        }

        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        if checksShouldChange,
           !textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            return true
        }

        textView.textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
        textView.didChangeText()

        let nextLength = (textView.string as NSString).length
        let selectionLocation = min(max(0, edit.selectedRange.location), nextLength)
        let selectionLength = min(
            max(0, edit.selectedRange.length),
            max(0, nextLength - selectionLocation)
        )
        textView.setSelectedRange(NSRange(location: selectionLocation, length: selectionLength))

        if let actionName {
            textView.undoManager?.setActionName(actionName)
        }
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "sourceTextEdit")
        DispatchQueue.main.async { self.text = textView.string }
        return true
    }

    func horizontalRuleFillColumnCount(for textView: NSTextView) -> Int? {
        let font = (textView as? NativeTextView)?.baseFont
            ?? textView.font
            ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let hyphenWidth = ("-" as NSString).size(withAttributes: [.font: font]).width
        guard hyphenWidth > 0 else { return nil }

        let widthCandidates = [
            textView.enclosingScrollView?.contentView.bounds.width,
            textView.bounds.width,
            textView.textContainer?.containerSize.width
        ]
        let visibleWidth = widthCandidates.compactMap { $0 }.first {
            $0 > 0 && $0.isFinite && $0 < 10_000
        }
        guard let visibleWidth else { return nil }
        return Int(visibleWidth / hyphenWidth)
    }
}
