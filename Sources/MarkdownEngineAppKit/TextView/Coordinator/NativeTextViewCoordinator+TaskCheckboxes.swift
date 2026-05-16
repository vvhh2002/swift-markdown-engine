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

        guard let edit = MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: sourceText,
            selectedRange: sourceSelection
        ) else {
            return false
        }

        if configuration.editingMode == .wysiwyg,
           displayState?.mode == .wysiwyg {
            return applyWYSIWYGStorageEdit(edit, to: textView, actionName: actionName)
        }

        guard textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else {
            return true
        }
        textView.replaceCharacters(in: edit.range, with: edit.replacement)
        textView.didChangeText()
        textView.setSelectedRange(edit.selectedRange)
        textView.undoManager?.setActionName(actionName)
        DispatchQueue.main.async { self.text = textView.string }
        return true
    }
}
