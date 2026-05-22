//
//  NativeTextViewCoordinator+TaskCheckboxes.swift
//  MarkdownEngine
//
//  Bridges platform hit-tests and host commands into Core task-list edits.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    @discardableResult
    func applyTaskCheckboxToggle(
        displayRange: NSRange,
        in textView: NSTextView,
        actionName: String = "Toggle Task"
    ) -> Bool {
        let sourceText: String
        let sourceSelection: NSRange
        if configuration.editingMode == .wysiwyg,
           let displayState,
           displayState.mode == .wysiwyg {
            sourceText = displayState.storage
            sourceSelection = displayState.storageRange(forDisplayRange: displayRange)
        } else {
            sourceText = textView.string
            sourceSelection = displayRange
        }

        let document = parsedDocument(for: sourceText).document
        guard let edit = MarkdownTaskEditingRules.toggleCheckboxEdit(
            in: document,
            selectedRange: sourceSelection
        ) else {
            return false
        }

        if configuration.editingMode == .wysiwyg,
           displayState?.mode == .wysiwyg {
            return applyWYSIWYGStorageEdit(edit, to: textView, actionName: actionName)
        }

        return applySourceTextEdit(edit, to: textView, actionName: actionName)
    }
}
