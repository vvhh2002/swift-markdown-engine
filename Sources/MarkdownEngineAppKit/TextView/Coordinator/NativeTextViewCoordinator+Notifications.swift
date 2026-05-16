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
