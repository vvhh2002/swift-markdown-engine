//
//  MarkdownTaskEditingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral editing behavior for GFM task-list checkboxes.
//

import Foundation

public enum MarkdownTaskEditingRules {
    public static func toggleCheckboxEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length else {
            return nil
        }

        let tokens = MarkdownTokenizer.parseTokens(in: text)
        for token in tokens where token.kind == .taskListItem {
            guard let item = MarkdownTokenizer.taskListItem(from: token, in: text),
                  selection(selectedRange, isInside: item.range) else {
                continue
            }

            return MarkdownTextEdit(
                range: item.checkboxRange,
                replacement: item.checked ? "[ ]" : "[x]",
                selectedRange: selectedRange
            )
        }
        return nil
    }

    public static func canToggleCheckbox(
        for text: String,
        selectedRange: NSRange
    ) -> Bool {
        toggleCheckboxEdit(for: text, selectedRange: selectedRange) != nil
    }

    private static func selection(_ selection: NSRange, isInside range: NSRange) -> Bool {
        if selection.length == 0 {
            return selection.location >= range.location && selection.location <= NSMaxRange(range)
        }
        return NSIntersectionRange(selection, range).length > 0
    }
}
