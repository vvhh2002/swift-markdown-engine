//
//  NativeTextViewCoordinator+Notifications.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Bus-notification handlers wired up by `subscribeToBusNotifications`.
//  These translate embedder-posted requests (apply bold / italic / heading
//  level) into the corresponding ContextMenu actions, and refresh styling
//  when the syntax highlighter signals an appearance change.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    @objc func handleBoldNotification(_ notification: Notification) {
        didMarkdownBold(nil)
    }

    @objc func handleItalicNotification(_ notification: Notification) {
        didMarkdownItalic(nil)
    }

    @objc func handleInlineCodeNotification(_ notification: Notification) {
        didMarkdownInlineCode(nil)
    }

    @objc func handleCodeBlockNotification(_ notification: Notification) {
        applyCodeBlock(
            command: MarkdownCodeBlockEditCommand(userInfo: notification.userInfo),
            actionName: "Toggle Code Block"
        )
    }

    @objc func handleLinkNotification(_ notification: Notification) {
        guard let command = MarkdownLinkEditCommand(userInfo: notification.userInfo) else {
            return
        }
        applyLink(command: command, actionName: command.removesLink ? "Remove Link" : "Apply Link")
    }

    @objc func handleWikiLinkNotification(_ notification: Notification) {
        let command = MarkdownWikiLinkEditCommand(userInfo: notification.userInfo)
        applyWikiLink(command: command, actionName: command.removesWikiLink ? "Remove Wiki Link" : "Apply Wiki Link")
    }

    @objc func handleHeadingNotification(_ notification: Notification) {
        guard let command = MarkdownHeadingEditCommand(
            userInfoValue: notification.userInfo?[MarkdownHeadingEditCommand.notificationUserInfoKey]
                ?? notification.userInfo?[MarkdownHeadingEditCommand.legacyLevelUserInfoKey]
        ) else {
            return
        }
        applyHeading(command: command, actionName: actionName(for: command))
    }

    @objc func handleListNotification(_ notification: Notification) {
        guard let command = MarkdownListEditCommand(
            userInfoValue: notification.userInfo?[MarkdownListEditCommand.notificationUserInfoKey]
        ) else {
            return
        }
        applyList(command: command, actionName: actionName(for: command))
    }

    @objc func handleTaskCheckboxToggleNotification(_ notification: Notification) {
        guard let tv = textView else { return }
        applyTaskCheckboxToggle(displayRange: tv.selectedRange(), in: tv)
    }

    @objc func handleTableEditNotification(_ notification: Notification) {
        guard let command = MarkdownTableEditCommand(
            userInfoValue: notification.userInfo?[MarkdownTableEditCommand.notificationUserInfoKey]
        ) else {
            return
        }
        applyTableEdit(command, actionName: actionName(for: command))
    }

    @objc func handleInsertTextNotification(_ notification: Notification) {
        guard let tv = textView,
              let insertedText = notification.userInfo?["text"] as? String,
              !insertedText.isEmpty else {
            return
        }
        let displayTextLength = (tv.string as NSString).length
        let selection = safeRange(tv.selectedRange(), inLength: displayTextLength)
        markdownEditorLogger.debug(
            "insertTextRequest received. selected=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), length=\(displayTextLength, privacy: .public)"
        )
        tv.window?.makeFirstResponder(tv)
        let insertedLength = (insertedText as NSString).length
        let applied: Bool
        if configuration.editingMode == .wysiwyg,
           let currentState = displayState,
           currentState.mode == .wysiwyg {
            let storageRange = safeRange(
                currentState.storageRange(forDisplayRange: selection),
                inLength: (currentState.storage as NSString).length
            )
            applied = applyWYSIWYGStorageEdit(
                MarkdownTextEdit(
                    range: storageRange,
                    replacement: insertedText,
                    selectedRange: NSRange(location: storageRange.location + insertedLength, length: 0)
                ),
                to: tv,
                checksShouldChange: false,
                actionName: "Insert Text"
            )
        } else {
            applied = applySourceTextEdit(
                MarkdownTextEdit(
                    range: selection,
                    replacement: insertedText,
                    selectedRange: NSRange(location: selection.location + insertedLength, length: 0)
                ),
                to: tv,
                checksShouldChange: false,
                actionName: "Insert Text"
            )
        }
        postInsertTextCompletion(applied: applied, textView: tv)
    }

    @objc func handleAppearanceChange(_ notification: Notification) {
        guard let tv = textView else { return }
        // Only react if the notification came from our own text view or from nil (system-wide)
        if let sender = notification.object as? NSTextView, sender !== tv {
            return
        }
        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        restyleTextView(tv, paragraphCandidates: [fullRange])
    }

    private func actionName(for command: MarkdownTableEditCommand) -> String {
        switch command {
        case .insertTable:
            return "Insert Table"
        case .insertRowAbove, .insertRowBelow:
            return "Insert Table Row"
        case .deleteRow:
            return "Delete Table Row"
        case .insertColumnAfter:
            return "Insert Table Column"
        case .deleteColumn:
            return "Delete Table Column"
        case .alignColumnNone, .alignColumnLeft, .alignColumnCenter, .alignColumnRight:
            return "Set Table Column Alignment"
        }
    }

    private func safeRange(_ range: NSRange, inLength length: Int) -> NSRange {
        let location = min(max(0, range.location), length)
        let remainingLength = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), remainingLength))
    }

    private func postInsertTextCompletion(applied: Bool, textView: NSTextView) {
        guard let name = configuration.services.bus.insertTextDidComplete else { return }
        let selection = textView.selectedRange()
        NotificationCenter.default.post(
            name: name,
            object: textView,
            userInfo: [
                "applied": applied,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "textLength": (textView.string as NSString).length
            ]
        )
    }

    private func actionName(for command: MarkdownHeadingEditCommand) -> String {
        command.level == nil ? "Apply Body Text" : "Apply Heading"
    }

    private func actionName(for command: MarkdownListEditCommand) -> String {
        switch command {
        case .unordered:
            return "Apply Bullet List"
        case .ordered:
            return "Apply Numbered List"
        case .task:
            return "Apply Task List"
        }
    }
}
