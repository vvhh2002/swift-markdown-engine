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
        let storageText = styleSourceText(for: textView.string)
        let length = (storageText as NSString).length
        guard edit.range.location >= 0,
              edit.range.length >= 0,
              NSMaxRange(edit.range) <= length else {
            return false
        }

        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        if checksShouldChange {
            let displayRange = displayState?.displayRange(forStorageRange: edit.range) ?? edit.range
            let replacementDisplay = MarkdownDisplayService.makeDisplayState(
                from: edit.replacement,
                mode: configuration.editingMode,
                configuration: configuration.coreConfiguration,
                emojiResolver: configuration.services.emoji
            ).display
            if !textView.shouldChangeText(in: displayRange, replacementString: replacementDisplay) {
                return true
            }
        }

        let result = dispatchEditorTextEdit(
            edit,
            source: .programmatic,
            storageText: storageText,
            displayState: displayState,
            displaySelection: textView.selectedRange()
        )
        applyEditorSessionResult(result, to: textView, reason: "sourceTextEdit")

        if let actionName {
            textView.undoManager?.setActionName(actionName)
        }
        (textView as? NativeTextView)?.scheduleMinimalRevealSelectionInVisibleRect(reason: "sourceTextEdit")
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
