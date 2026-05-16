//
//  MarkdownTaskEditingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral editing behavior for GFM task-list checkboxes.
//

import Foundation

public struct MarkdownTaskCheckboxAvailability: Sendable, Equatable {
    public static let notificationUserInfoKey = "taskCheckboxAvailability"
    public static let canToggleUserInfoKey = "canToggleTaskCheckbox"
    public static let isCheckedUserInfoKey = "taskCheckboxIsChecked"

    public let canToggle: Bool
    public let isChecked: Bool?

    public init(canToggle: Bool, isChecked: Bool? = nil) {
        self.canToggle = canToggle
        self.isChecked = isChecked
    }

    public static let none = MarkdownTaskCheckboxAvailability(canToggle: false)
}

public enum MarkdownTaskEditingRules {
    public static func availability(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTaskCheckboxAvailability {
        guard let item = taskListItem(for: text, selectedRange: selectedRange) else {
            return .none
        }
        return MarkdownTaskCheckboxAvailability(canToggle: true, isChecked: item.checked)
    }

    public static func toggleCheckboxEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let item = taskListItem(for: text, selectedRange: selectedRange) else { return nil }
        return MarkdownTextEdit(
            range: item.checkboxRange,
            replacement: item.checked ? "[ ]" : "[x]",
            selectedRange: selectedRange
        )
    }

    public static func canToggleCheckbox(
        for text: String,
        selectedRange: NSRange
    ) -> Bool {
        toggleCheckboxEdit(for: text, selectedRange: selectedRange) != nil
    }

    private static func taskListItem(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTaskListItem? {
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
            return item
        }
        return nil
    }

    private static func selection(_ selection: NSRange, isInside range: NSRange) -> Bool {
        if selection.length == 0 {
            return selection.location >= range.location && selection.location <= NSMaxRange(range)
        }
        return NSIntersectionRange(selection, range).length > 0
    }
}
