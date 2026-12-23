//
//  ContextMenu.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 20.06.25.
//
//  Right-click menu with toggleable Markdown formatting actions.
//

import Cocoa
import SwiftUI
import MarkdownEngineCore

extension NativeTextViewWrapper.Coordinator {
    public func textView(_ textView: NSTextView,
                  menu: NSMenu,
                  for event: NSEvent,
                  at charIndex: Int) -> NSMenu? {
        let customMenu = menu.copy() as? NSMenu ?? NSMenu()

        if let fontIndex = customMenu.items.firstIndex(where: { $0.title == "Font" }) {
            customMenu.removeItem(at: fontIndex)
            let formatItem = NSMenuItem(title: "Format", action: nil, keyEquivalent: "")
            let formatSubmenu = NSMenu(title: "Format")
            let boldItem = NSMenuItem(title: "Bold", action: #selector(didMarkdownBold(_:)), keyEquivalent: "")
            boldItem.target = self
            formatSubmenu.addItem(boldItem)
            let italicItem = NSMenuItem(title: "Italic", action: #selector(didMarkdownItalic(_:)), keyEquivalent: "")
            italicItem.target = self
            formatSubmenu.addItem(italicItem)
            let inlineCodeItem = NSMenuItem(title: "Inline Code", action: #selector(didMarkdownInlineCode(_:)), keyEquivalent: "")
            inlineCodeItem.target = self
            formatSubmenu.addItem(inlineCodeItem)
            let codeBlockItem = NSMenuItem(title: "Code Block", action: #selector(didMarkdownCodeBlock(_:)), keyEquivalent: "")
            codeBlockItem.target = self
            formatSubmenu.addItem(codeBlockItem)
            let linkItem = NSMenuItem(title: "Link", action: #selector(didMarkdownLink(_:)), keyEquivalent: "")
            linkItem.target = self
            formatSubmenu.addItem(linkItem)
            let removeLinkItem = NSMenuItem(title: "Remove Link", action: #selector(didMarkdownRemoveLink(_:)), keyEquivalent: "")
            removeLinkItem.target = self
            formatSubmenu.addItem(removeLinkItem)
            let wikiLinkItem = NSMenuItem(title: "Wiki Link", action: #selector(didMarkdownWikiLink(_:)), keyEquivalent: "")
            wikiLinkItem.target = self
            formatSubmenu.addItem(wikiLinkItem)
            let removeWikiLinkItem = NSMenuItem(title: "Remove Wiki Link", action: #selector(didMarkdownRemoveWikiLink(_:)), keyEquivalent: "")
            removeWikiLinkItem.target = self
            formatSubmenu.addItem(removeWikiLinkItem)
            formatItem.submenu = formatSubmenu
            customMenu.insertItem(formatItem, at: fontIndex)

            let headingItem = NSMenuItem(title: "Heading", action: nil, keyEquivalent: "")
            let headingSubmenu = NSMenu(title: "Heading")
            let bodyItem = NSMenuItem(title: "Body", action: #selector(didMarkdownBody(_:)), keyEquivalent: "")
            bodyItem.target = self
            headingSubmenu.addItem(bodyItem)
            for level in 1...3 {
                let item = NSMenuItem(title: "H\(level)", action: #selector(didMarkdownHeading(_:)), keyEquivalent: "")
                item.target = self
                item.tag = level
                headingSubmenu.addItem(item)
            }
            headingItem.submenu = headingSubmenu
            customMenu.insertItem(headingItem, at: fontIndex + 1)

            let listItem = NSMenuItem(title: "Lists", action: nil, keyEquivalent: "")
            let listSubmenu = NSMenu(title: "Lists")
            let unorderedItem = NSMenuItem(title: "Bullet", action: #selector(didMarkdownUnorderedList(_:)), keyEquivalent: "")
            unorderedItem.target = self
            listSubmenu.addItem(unorderedItem)
            let orderedItem = NSMenuItem(title: "Numbered", action: #selector(didMarkdownOrderedList(_:)), keyEquivalent: "")
            orderedItem.target = self
            listSubmenu.addItem(orderedItem)
            let taskListItem = NSMenuItem(title: "Task List", action: #selector(didMarkdownTaskList(_:)), keyEquivalent: "")
            taskListItem.target = self
            listSubmenu.addItem(taskListItem)
            let taskItem = NSMenuItem(title: "Toggle Task", action: #selector(didMarkdownToggleTaskCheckbox(_:)), keyEquivalent: "")
            taskItem.target = self
            listSubmenu.addItem(taskItem)
            listItem.submenu = listSubmenu
            customMenu.insertItem(listItem, at: fontIndex + 2)

            let tableItem = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
            let tableSubmenu = NSMenu(title: "Table")
            let insertTableItem = NSMenuItem(title: "Insert Table", action: #selector(didMarkdownInsertTable(_:)), keyEquivalent: "")
            insertTableItem.target = self
            tableSubmenu.addItem(insertTableItem)
            tableSubmenu.addItem(NSMenuItem.separator())
            let insertRowAboveItem = NSMenuItem(title: "Insert Row Above", action: #selector(didMarkdownInsertTableRowAbove(_:)), keyEquivalent: "")
            insertRowAboveItem.target = self
            tableSubmenu.addItem(insertRowAboveItem)
            let insertRowBelowItem = NSMenuItem(title: "Insert Row Below", action: #selector(didMarkdownInsertTableRowBelow(_:)), keyEquivalent: "")
            insertRowBelowItem.target = self
            tableSubmenu.addItem(insertRowBelowItem)
            let moveRowUpItem = NSMenuItem(title: "Move Row Up", action: #selector(didMarkdownMoveTableRowUp(_:)), keyEquivalent: "")
            moveRowUpItem.target = self
            tableSubmenu.addItem(moveRowUpItem)
            let moveRowDownItem = NSMenuItem(title: "Move Row Down", action: #selector(didMarkdownMoveTableRowDown(_:)), keyEquivalent: "")
            moveRowDownItem.target = self
            tableSubmenu.addItem(moveRowDownItem)
            tableSubmenu.addItem(NSMenuItem.separator())
            let deleteRowItem = NSMenuItem(title: "Delete Row", action: #selector(didMarkdownDeleteTableRow(_:)), keyEquivalent: "")
            deleteRowItem.target = self
            tableSubmenu.addItem(deleteRowItem)
            tableSubmenu.addItem(NSMenuItem.separator())
            let insertColumnBeforeItem = NSMenuItem(title: "Insert Column Before", action: #selector(didMarkdownInsertTableColumnBefore(_:)), keyEquivalent: "")
            insertColumnBeforeItem.target = self
            tableSubmenu.addItem(insertColumnBeforeItem)
            let insertColumnAfterItem = NSMenuItem(title: "Insert Column After", action: #selector(didMarkdownInsertTableColumnAfter(_:)), keyEquivalent: "")
            insertColumnAfterItem.target = self
            tableSubmenu.addItem(insertColumnAfterItem)
            let moveColumnLeftItem = NSMenuItem(title: "Move Column Left", action: #selector(didMarkdownMoveTableColumnLeft(_:)), keyEquivalent: "")
            moveColumnLeftItem.target = self
            tableSubmenu.addItem(moveColumnLeftItem)
            let moveColumnRightItem = NSMenuItem(title: "Move Column Right", action: #selector(didMarkdownMoveTableColumnRight(_:)), keyEquivalent: "")
            moveColumnRightItem.target = self
            tableSubmenu.addItem(moveColumnRightItem)
            let deleteColumnItem = NSMenuItem(title: "Delete Column", action: #selector(didMarkdownDeleteTableColumn(_:)), keyEquivalent: "")
            deleteColumnItem.target = self
            tableSubmenu.addItem(deleteColumnItem)
            tableSubmenu.addItem(NSMenuItem.separator())
            let alignmentItem = NSMenuItem(title: "Alignment", action: nil, keyEquivalent: "")
            let alignmentSubmenu = NSMenu(title: "Alignment")
            let defaultAlignmentItem = NSMenuItem(title: "Default", action: #selector(didMarkdownAlignTableColumnDefault(_:)), keyEquivalent: "")
            defaultAlignmentItem.target = self
            alignmentSubmenu.addItem(defaultAlignmentItem)
            let leftAlignmentItem = NSMenuItem(title: "Left", action: #selector(didMarkdownAlignTableColumnLeft(_:)), keyEquivalent: "")
            leftAlignmentItem.target = self
            alignmentSubmenu.addItem(leftAlignmentItem)
            let centerAlignmentItem = NSMenuItem(title: "Center", action: #selector(didMarkdownAlignTableColumnCenter(_:)), keyEquivalent: "")
            centerAlignmentItem.target = self
            alignmentSubmenu.addItem(centerAlignmentItem)
            let rightAlignmentItem = NSMenuItem(title: "Right", action: #selector(didMarkdownAlignTableColumnRight(_:)), keyEquivalent: "")
            rightAlignmentItem.target = self
            alignmentSubmenu.addItem(rightAlignmentItem)
            alignmentItem.submenu = alignmentSubmenu
            tableSubmenu.addItem(alignmentItem)
            tableItem.submenu = tableSubmenu
            customMenu.insertItem(tableItem, at: fontIndex + 3)
            customMenu.insertItem(NSMenuItem.separator(), at: fontIndex + 4)
        }

        return customMenu
    }

    /// Returns the smallest bold or boldItalic token that fully contains the selection, or nil when the selection isn't enclosed by emphasis with a bold trait.
    func enclosingBoldToken(for selection: NSRange, in text: String) -> MarkdownToken? {
        let tokens = parsedDocument(for: text).tokens
        return tokens.first { token in
            (token.kind == .bold || token.kind == .boldItalic) && tokenEncloses(token, selection: selection)
        }
    }

    /// Returns the smallest italic or boldItalic token that fully contains the selection, or nil when the selection isn't enclosed by emphasis with an italic trait.
    func enclosingItalicToken(for selection: NSRange, in text: String) -> MarkdownToken? {
        let tokens = parsedDocument(for: text).tokens
        return tokens.first { token in
            (token.kind == .italic || token.kind == .boldItalic) && tokenEncloses(token, selection: selection)
        }
    }

    func isSelectionBold(in nsText: NSString, range: NSRange) -> Bool {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).bold.isBold
    }

    func isSelectionItalic(in nsText: NSString, range: NSRange) -> Bool {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).italic.isItalic
    }

    func isSelectionInlineCode(in nsText: NSString, range: NSRange) -> Bool {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).inlineCode.isInlineCode
    }

    func codeBlockSelectionState(in nsText: NSString, range: NSRange) -> MarkdownCodeBlockSelectionState {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).codeBlock
    }

    func linkSelectionState(in nsText: NSString, range: NSRange) -> MarkdownLinkSelectionState {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).link
    }

    func wikiLinkSelectionState(in nsText: NSString, range: NSRange) -> MarkdownWikiLinkSelectionState {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).wikiLink
    }

    private func tokenEncloses(_ token: MarkdownToken, selection: NSRange) -> Bool {
        return selection.location >= token.range.location
            && NSMaxRange(selection) <= NSMaxRange(token.range)
    }

    /// Replaces the marker characters of an emphasis token with `replacement` on each side, preserving the inner content.
    private func unwrapToken(_ token: MarkdownToken, leftReplacement: String, rightReplacement: String) {
        guard let tv = textView else { return }
        let nsText = tv.string as NSString
        let content = nsText.substring(with: token.contentRange)
        let newText = leftReplacement + content + rightReplacement
        let newSelectionLocation = token.range.location + (leftReplacement as NSString).length
        applySourceTextEdit(
            MarkdownTextEdit(
                range: token.range,
                replacement: newText,
                selectedRange: NSRange(location: newSelectionLocation, length: (content as NSString).length)
            ),
            to: tv
        )
    }

    func isSelectionHeading(level: Int, in nsText: NSString, range: NSRange) -> Bool {
        headingSelectionState(in: nsText, range: range).level == max(1, min(level, 6))
    }

    func headingSelectionState(in nsText: NSString, range: NSRange) -> MarkdownHeadingSelectionState {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).heading
    }

    func isSelectionList(in nsText: NSString, range: NSRange) -> Bool {
        formattingSelectionContext(fallbackText: nsText as String, fallbackSelection: range).list.isList
    }

    func applyHeading(command: MarkdownHeadingEditCommand, actionName: String) {
        guard let tv = textView else { return }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            MarkdownFormattingRules.applyHeading(command: command, text: text, selectedRange: selection)
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else { return }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
    }

    @objc func didMarkdownBody(_ sender: Any?) {
        applyHeading(command: .body, actionName: "Apply Body Text")
    }

    @objc func didMarkdownHeading(_ sender: NSMenuItem) {
        applyHeading(command: .heading(sender.tag), actionName: "Apply Heading")
    }

    func applyList(command: MarkdownListEditCommand, actionName: String) {
        guard let tv = textView else { return }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            MarkdownFormattingRules.applyList(command: command, text: text, selectedRange: selection)
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else { return }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
    }

    @objc func didMarkdownUnorderedList(_ sender: Any?) {
        applyList(command: .unordered, actionName: "Apply Bullet List")
    }

    @objc func didMarkdownOrderedList(_ sender: Any?) {
        applyList(command: .ordered, actionName: "Apply Numbered List")
    }

    @objc func didMarkdownTaskList(_ sender: Any?) {
        applyList(command: .task, actionName: "Apply Task List")
    }

    @objc func didMarkdownToggleTaskCheckbox(_ sender: Any?) {
        guard let tv = textView else { return }
        applyTaskCheckboxToggle(displayRange: tv.selectedRange(), in: tv)
    }

    @objc func didMarkdownBold(_ sender: Any?) {
        guard let tv = textView else { return }
        if applyWYSIWYGFormattingRule(MarkdownFormattingRules.toggleBold, to: tv) {
            return
        }
        let range = tv.selectedRange()

        if let token = enclosingBoldToken(for: range, in: tv.string) {
            // Toggle off: bold → plain, boldItalic → italic.
            let (left, right) = token.kind == .boldItalic ? ("*", "*") : ("", "")
            unwrapToken(token, leftReplacement: left, rightReplacement: right)
            return
        }

        if range.length == 0 {
            insertEmptyMarkers("**")
            return
        }

        wrapSelection(with: "**")
    }

    @objc func didMarkdownItalic(_ sender: Any?) {
        guard let tv = textView else { return }
        if applyWYSIWYGFormattingRule(MarkdownFormattingRules.toggleItalic, to: tv) {
            return
        }
        let range = tv.selectedRange()

        if let token = enclosingItalicToken(for: range, in: tv.string) {
            // Toggle off: italic → plain, boldItalic → bold.
            let (left, right) = token.kind == .boldItalic ? ("**", "**") : ("", "")
            unwrapToken(token, leftReplacement: left, rightReplacement: right)
            return
        }

        if range.length == 0 {
            insertEmptyMarkers("*")
            return
        }

        wrapSelection(with: "*")
    }

    @objc func didMarkdownInlineCode(_ sender: Any?) {
        guard let tv = textView else { return }
        if applyWYSIWYGFormattingRule(MarkdownFormattingRules.toggleInlineCode, to: tv) {
            return
        }

        guard let edit = MarkdownFormattingRules.toggleInlineCode(
            text: tv.string,
            selectedRange: tv.selectedRange()
        ) else {
            return
        }
        applySourceTextEdit(edit, to: tv, actionName: "Toggle Inline Code")
    }

    func applyCodeBlock(command: MarkdownCodeBlockEditCommand, actionName: String) {
        guard let tv = textView else { return }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            MarkdownFormattingRules.toggleCodeBlock(command: command, text: text, selectedRange: selection)
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else { return }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
    }

    @objc func didMarkdownCodeBlock(_ sender: Any?) {
        applyCodeBlock(command: MarkdownCodeBlockEditCommand(), actionName: "Toggle Code Block")
    }

    func applyLink(command: MarkdownLinkEditCommand, actionName: String) {
        guard let tv = textView else { return }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            MarkdownFormattingRules.applyLink(command: command, text: text, selectedRange: selection)
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else { return }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
    }

    @objc func didMarkdownLink(_ sender: Any?) {
        applyLink(command: MarkdownLinkEditCommand(url: "https://"), actionName: "Apply Link")
    }

    @objc func didMarkdownRemoveLink(_ sender: Any?) {
        applyLink(command: .remove, actionName: "Remove Link")
    }

    func applyWikiLink(command: MarkdownWikiLinkEditCommand, actionName: String) {
        guard let tv = textView else { return }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            MarkdownFormattingRules.applyWikiLink(command: command, text: text, selectedRange: selection)
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else { return }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
    }

    @objc func didMarkdownWikiLink(_ sender: Any?) {
        applyWikiLink(command: MarkdownWikiLinkEditCommand(), actionName: "Apply Wiki Link")
    }

    @objc func didMarkdownRemoveWikiLink(_ sender: Any?) {
        applyWikiLink(command: .remove, actionName: "Remove Wiki Link")
    }

    @objc func didMarkdownInsertTable(_ sender: Any?) {
        applyTableEdit(.insertTable, actionName: "Insert Table")
    }

    @objc func didMarkdownInsertTableRowAbove(_ sender: Any?) {
        applyTableEdit(.insertRowAbove, actionName: "Insert Table Row")
    }

    @objc func didMarkdownInsertTableRowBelow(_ sender: Any?) {
        applyTableEdit(.insertRowBelow, actionName: "Insert Table Row")
    }

    @objc func didMarkdownDeleteTableRow(_ sender: Any?) {
        applyTableEdit(.deleteRow, actionName: "Delete Table Row")
    }

    @objc func didMarkdownMoveTableRowUp(_ sender: Any?) {
        applyTableEdit(.moveRowUp, actionName: "Move Table Row")
    }

    @objc func didMarkdownMoveTableRowDown(_ sender: Any?) {
        applyTableEdit(.moveRowDown, actionName: "Move Table Row")
    }

    @objc func didMarkdownInsertTableColumnBefore(_ sender: Any?) {
        applyTableEdit(.insertColumnBefore, actionName: "Insert Table Column")
    }

    @objc func didMarkdownInsertTableColumnAfter(_ sender: Any?) {
        applyTableEdit(.insertColumnAfter, actionName: "Insert Table Column")
    }

    @objc func didMarkdownMoveTableColumnLeft(_ sender: Any?) {
        applyTableEdit(.moveColumnLeft, actionName: "Move Table Column")
    }

    @objc func didMarkdownMoveTableColumnRight(_ sender: Any?) {
        applyTableEdit(.moveColumnRight, actionName: "Move Table Column")
    }

    @objc func didMarkdownDeleteTableColumn(_ sender: Any?) {
        applyTableEdit(.deleteColumn, actionName: "Delete Table Column")
    }

    @objc func didMarkdownAlignTableColumnDefault(_ sender: Any?) {
        applyTableEdit(.alignColumnNone, actionName: "Set Table Column Alignment")
    }

    @objc func didMarkdownAlignTableColumnLeft(_ sender: Any?) {
        applyTableEdit(.alignColumnLeft, actionName: "Set Table Column Alignment")
    }

    @objc func didMarkdownAlignTableColumnCenter(_ sender: Any?) {
        applyTableEdit(.alignColumnCenter, actionName: "Set Table Column Alignment")
    }

    @objc func didMarkdownAlignTableColumnRight(_ sender: Any?) {
        applyTableEdit(.alignColumnRight, actionName: "Set Table Column Alignment")
    }

    @discardableResult
    func applyTableEdit(
        _ command: MarkdownTableEditCommand,
        actionName: String,
        userInfo: [AnyHashable: Any]? = nil
    ) -> Bool {
        guard let tv = textView else { return false }
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "tableCommand", textView: tv)
        }
        selectionEntryOrigin = .explicitCommand
        if command == .showSource {
            return activateWYSIWYGTableSourceForEditing(in: tv)
        }
        let makeEdit: (String, NSRange) -> MarkdownTextEdit? = { text, selection in
            let document = self.parsedDocument(for: text).document
            return MarkdownTableEditingRules.edit(
                in: document,
                selectedRange: selection,
                command: command,
                userInfo: userInfo
            )
        }
        if applyWYSIWYGFormattingRule(makeEdit, to: tv, actionName: actionName) {
            return true
        }

        guard let edit = makeEdit(tv.string, tv.selectedRange()) else {
            return false
        }
        applySourceTextEdit(edit, to: tv, actionName: actionName)
        return true
    }

    private func insertEmptyMarkers(_ marker: String) {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let insertion = marker + marker
        applySourceTextEdit(
            MarkdownTextEdit(
                range: range,
                replacement: insertion,
                selectedRange: NSRange(location: range.location + (marker as NSString).length, length: 0)
            ),
            to: tv
        )
    }

    private func wrapSelection(with marker: String) {
        guard let tv = textView else { return }
        let nsText = tv.string as NSString
        let range = tv.selectedRange()
        let original = nsText.substring(with: range)
        let leadingWS = original.prefix { $0.isWhitespace }.count
        let trailingWS = original.reversed().prefix { $0.isWhitespace }.count
        let coreStart = original.index(original.startIndex, offsetBy: leadingWS)
        let coreEnd = original.index(original.endIndex, offsetBy: -trailingWS)
        let core = coreStart <= coreEnd ? String(original[coreStart..<coreEnd]) : ""
        let leading = String(original[..<coreStart])
        let trailing = String(original[coreEnd...])
        let newText = leading + marker + core + marker + trailing
        let newRange = NSRange(
            location: range.location + (leading as NSString).length + (marker as NSString).length,
            length: (core as NSString).length
        )
        applySourceTextEdit(
            MarkdownTextEdit(range: range, replacement: newText, selectedRange: newRange),
            to: tv
        )
    }

    private func formattingSourceAndSelection(
        fallbackText: String,
        fallbackSelection: NSRange
    ) -> (text: String, selection: NSRange) {
        guard configuration.editingMode == .wysiwyg,
              let displayState else {
            return (fallbackText, fallbackSelection)
        }
        if let batch = pendingPlainTypingBatch, batch.currentDisplayText == fallbackText,
           let range = batch.storageRange(forPendingDisplayRange: fallbackSelection) {
            return (batch.currentSourceText, range)
        }
        return (
            displayState.storage,
            displayState.storageRange(forDisplayRange: fallbackSelection)
        )
    }

    private func formattingSelectionContext(
        fallbackText: String,
        fallbackSelection: NSRange
    ) -> EditorSelectionContext {
        let source = formattingSourceAndSelection(
            fallbackText: fallbackText,
            fallbackSelection: fallbackSelection
        )
        if editorSession.state.sourceText == source.text,
           editorSession.state.selection.storageRange == source.selection {
            return editorSession.selectionContext
        }

        let displaySelection = configuration.editingMode == .wysiwyg && displayState != nil
            ? fallbackSelection
            : source.selection
        return EditorSelectionContext.make(
            selection: EditorSelection(
                storageRange: source.selection,
                displayRange: displaySelection
            ),
            parsedDocument: parsedDocument(for: source.text).document,
            canUndo: editorSession.canUndo,
            canRedo: editorSession.canRedo
        )
    }

    private func applyWYSIWYGFormattingRule(
        _ makeEdit: (String, NSRange) -> MarkdownTextEdit?,
        to textView: NSTextView,
        actionName: String? = nil
    ) -> Bool {
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "formatting", textView: textView)
        }
        guard configuration.editingMode == .wysiwyg,
              let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }

        let storageSelection = currentState.storageRange(forDisplayRange: textView.selectedRange())
        guard let edit = makeEdit(currentState.storage, storageSelection) else {
            return true
        }
        return applyWYSIWYGStorageEdit(edit, to: textView, actionName: actionName)
    }
}

// MARK: - Menu Item Validation
extension NativeTextViewWrapper.Coordinator: NSMenuItemValidation {
    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let tv = textView else { return true }
        let nsText = tv.string as NSString
        let range = tv.selectedRange()
        switch menuItem.action {
        case #selector(didMarkdownBold(_:)):
            menuItem.state = isSelectionBold(in: nsText, range: range) ? .on : .off
            return true
        case #selector(didMarkdownItalic(_:)):
            menuItem.state = isSelectionItalic(in: nsText, range: range) ? .on : .off
            return true
        case #selector(didMarkdownInlineCode(_:)):
            menuItem.state = isSelectionInlineCode(in: nsText, range: range) ? .on : .off
            return true
        case #selector(didMarkdownCodeBlock(_:)):
            menuItem.state = codeBlockSelectionState(in: nsText, range: range).isCodeBlock ? .on : .off
            return true
        case #selector(didMarkdownLink(_:)):
            menuItem.state = linkSelectionState(in: nsText, range: range).isLink ? .on : .off
            return true
        case #selector(didMarkdownRemoveLink(_:)):
            return linkSelectionState(in: nsText, range: range).isLink
        case #selector(didMarkdownWikiLink(_:)):
            menuItem.state = wikiLinkSelectionState(in: nsText, range: range).isWikiLink ? .on : .off
            return true
        case #selector(didMarkdownRemoveWikiLink(_:)):
            return wikiLinkSelectionState(in: nsText, range: range).isWikiLink
        case #selector(didMarkdownHeading(_:)):
            return !isSelectionHeading(level: menuItem.tag, in: nsText, range: range)
        case #selector(didMarkdownBody(_:)):
            let state = headingSelectionState(in: nsText, range: range)
            menuItem.state = state.isHeading ? .off : .on
            return state.isHeading
        case #selector(didMarkdownUnorderedList(_:)),
             #selector(didMarkdownOrderedList(_:)),
             #selector(didMarkdownTaskList(_:)):
            return !isSelectionList(in: nsText, range: range)
        case #selector(didMarkdownToggleTaskCheckbox(_:)):
            return canToggleTaskCheckbox(in: tv)
        case #selector(didMarkdownInsertTable(_:)):
            return true
        case #selector(didMarkdownInsertTableRowAbove(_:)):
            return canApplyTableEdit(.insertRowAbove, in: tv)
        case #selector(didMarkdownInsertTableRowBelow(_:)):
            return canApplyTableEdit(.insertRowBelow, in: tv)
        case #selector(didMarkdownDeleteTableRow(_:)):
            return canApplyTableEdit(.deleteRow, in: tv)
        case #selector(didMarkdownMoveTableRowUp(_:)):
            return canApplyTableEdit(.moveRowUp, in: tv)
        case #selector(didMarkdownMoveTableRowDown(_:)):
            return canApplyTableEdit(.moveRowDown, in: tv)
        case #selector(didMarkdownInsertTableColumnBefore(_:)):
            return canApplyTableEdit(.insertColumnBefore, in: tv)
        case #selector(didMarkdownInsertTableColumnAfter(_:)):
            return canApplyTableEdit(.insertColumnAfter, in: tv)
        case #selector(didMarkdownMoveTableColumnLeft(_:)):
            return canApplyTableEdit(.moveColumnLeft, in: tv)
        case #selector(didMarkdownMoveTableColumnRight(_:)):
            return canApplyTableEdit(.moveColumnRight, in: tv)
        case #selector(didMarkdownDeleteTableColumn(_:)):
            return canApplyTableEdit(.deleteColumn, in: tv)
        case #selector(didMarkdownAlignTableColumnDefault(_:)):
            return validateTableAlignmentMenuItem(menuItem, command: .alignColumnNone, alignment: .none, in: tv)
        case #selector(didMarkdownAlignTableColumnLeft(_:)):
            return validateTableAlignmentMenuItem(menuItem, command: .alignColumnLeft, alignment: .left, in: tv)
        case #selector(didMarkdownAlignTableColumnCenter(_:)):
            return validateTableAlignmentMenuItem(menuItem, command: .alignColumnCenter, alignment: .center, in: tv)
        case #selector(didMarkdownAlignTableColumnRight(_:)):
            return validateTableAlignmentMenuItem(menuItem, command: .alignColumnRight, alignment: .right, in: tv)
        default:
            return true
        }
    }

    private func canApplyTableEdit(_ command: MarkdownTableEditCommand, in textView: NSTextView) -> Bool {
        tableEditAvailability(in: textView).canApply(command)
    }

    private func canToggleTaskCheckbox(in textView: NSTextView) -> Bool {
        formattingSelectionContext(
            fallbackText: textView.string,
            fallbackSelection: textView.selectedRange()
        ).taskCheckbox.canToggle
    }

    private func validateTableAlignmentMenuItem(
        _ menuItem: NSMenuItem,
        command: MarkdownTableEditCommand,
        alignment: MarkdownTableAlignment,
        in textView: NSTextView
    ) -> Bool {
        let availability = tableEditAvailability(in: textView)
        menuItem.state = availability.currentColumnAlignment == alignment ? .on : .off
        return availability.canApply(command)
    }

    private func tableEditAvailability(in textView: NSTextView) -> MarkdownTableEditAvailability {
        formattingSelectionContext(
            fallbackText: textView.string,
            fallbackSelection: textView.selectedRange()
        ).tableEdit
    }
}
