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
        applyTableEdit(command, actionName: actionName(for: command), userInfo: notification.userInfo)
    }

    @objc func handleInsertTextNotification(_ notification: Notification) {
        guard let tv = textView,
              let insertedText = notification.userInfo?["text"] as? String,
              !insertedText.isEmpty else {
            return
        }
        if pendingPlainTypingBatch != nil {
            flushPendingPlainTypingBatch(reason: "insertTextRequest", textView: tv)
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
            synchronizeVisibleSourceRevealTextIfNeeded(
                tv,
                touchedDisplayRange: selection
            )
            let effectiveState = displayState ?? currentState
            let storageRange = safeRange(
                effectiveState.storageRange(forDisplayRange: selection),
                inLength: (effectiveState.storage as NSString).length
            )
            applied = applyWYSIWYGStorageEdit(
                MarkdownTextEdit(
                    range: storageRange,
                    replacement: insertedText,
                    selectedRange: NSRange(location: storageRange.location + insertedLength, length: 0)
                ),
                to: tv,
                checksShouldChange: false,
                actionName: "Insert Text",
                preservesTouchedSourceReveal: shouldPreserveTouchedSourceReveal(
                    for: selection,
                    displayText: tv.string,
                    displayState: currentState
                )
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
        postInsertTextCompletion(applied: applied, insertedText: insertedText, textView: tv)
    }

    private func commandDisplayRange(_ range: NSRange, notification: Notification, in textView: NSTextView) -> NSRange {
        guard configuration.editingMode == .wysiwyg else { return range }
        if notification.userInfo?["coordinateSpace"] as? String == "storage" {
            if pendingPlainTypingBatch != nil {
                flushPendingPlainTypingBatch(reason: "storageRangeRequest", textView: textView)
            }
            return displayState?.displayRange(forStorageRange: range) ?? range
        }
        return flushAndRemapDisplayRange(range, in: textView, reason: "displayRangeRequest")
    }

    @objc func handleSetSelectionNotification(_ notification: Notification) {
        guard let tv = textView,
              let requestedRange = notification.userInfo?["range"] as? NSRange else {
            return
        }

        let displayRange = commandDisplayRange(requestedRange, notification: notification, in: tv)

        let selection = safeRange(displayRange, inLength: (tv.string as NSString).length)
        if notification.userInfo?["tableSelection"] as? Bool == true,
           configuration.editingMode == .wysiwyg,
           displayState?.mode == .wysiwyg {
            selectionEntryOrigin = .pointer
            tv.window?.makeFirstResponder(tv)
            isProgrammaticEdit = true
            tv.setSelectedRangeIfNeeded(selection)
            isProgrammaticEdit = false
            let sourceSelection = notification.userInfo?["coordinateSpace"] as? String == "storage"
                ? safeRange(requestedRange, inLength: (displayState?.storage as NSString?)?.length ?? requestedRange.location)
                : storageSelectionRange(forDisplaySelection: selection)
            applyRenderedTablePointerSelection(
                textView: tv,
                displaySelection: selection,
                sourceSelection: sourceSelection
            )
            postSetSelectionCompletion(applied: true, textView: tv)
            return
        }
        selectionEntryOrigin = .programmatic
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRangeIfNeeded(selection)
        textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: tv))
        postSetSelectionCompletion(applied: true, textView: tv)
    }

    @objc func handleRevealRangeNotification(_ notification: Notification) {
        guard let tv = textView,
              let requestedRange = notification.userInfo?["range"] as? NSRange else {
            return
        }

        let displayRange = commandDisplayRange(requestedRange, notification: notification, in: tv)

        let revealRange = safeRange(displayRange, inLength: (tv.string as NSString).length)
        let applied: Bool
        if let nativeTextView = tv as? NativeTextView {
            applied = nativeTextView.revealCharacterRangeInVisibleRect(
                revealRange,
                policy: .center,
                reason: "revealRangeRequest"
            )
        } else {
            tv.scrollRangeToVisible(revealRange)
            applied = true
        }

        layoutBridge?.ensureLayout(for: revealRange)

        DispatchQueue.main.async { [weak self, weak tv] in
            guard let self, let tv else { return }
            self.publishRenderedElementBoxesDebug(from: tv, reason: "revealRange")
            self.postRevealRangeCompletion(applied: applied, range: revealRange, textView: tv)
        }
    }

    @objc func handleSimulateMarkedTextNotification(_ notification: Notification) {
        guard let tv = textView else { return }
        let displayTextLength = (tv.string as NSString).length
        let beforeSelection = safeRange(tv.selectedRange(), inLength: displayTextLength)
        let replacementRange = safeRange(
            notification.userInfo?["replacementRange"] as? NSRange ?? beforeSelection,
            inLength: displayTextLength
        )
        let markedText = (notification.userInfo?["text"] as? String).flatMap { value in
            value.isEmpty ? nil : value
        } ?? "拼"
        let markedLength = (markedText as NSString).length
        let markedSelection = safeRange(
            notification.userInfo?["selectedRange"] as? NSRange ?? NSRange(location: markedLength, length: 0),
            inLength: markedLength
        )
        let shouldCommit = notification.userInfo?["commit"] as? Bool ?? false

        tv.window?.makeFirstResponder(tv)
        let applied: Bool
        let commitLength = (markedText as NSString).length
        let commitDisplayRange = replacementRange
        let commitStorageRange: NSRange?
        if configuration.editingMode == .wysiwyg,
           let currentState = displayState,
           currentState.mode == .wysiwyg {
            commitStorageRange = safeRange(
                currentState.storageRange(forDisplayRange: commitDisplayRange),
                inLength: (currentState.storage as NSString).length
            )
        } else {
            commitStorageRange = nil
        }

        if shouldCommit {
            (tv as? NativeTextView)?.clearSyntheticMarkedTextRange()
            updateEditorComposition(
                markedText: markedText,
                replacementDisplayRange: replacementRange,
                markedSelection: markedSelection,
                committing: true
            )
            if let commitStorageRange {
                applied = applyWYSIWYGStorageEdit(
                    MarkdownTextEdit(
                        range: commitStorageRange,
                        replacement: markedText,
                        selectedRange: NSRange(location: commitStorageRange.location + commitLength, length: 0)
                    ),
                    to: tv,
                    checksShouldChange: false,
                    actionName: "Commit Marked Text"
                )
            } else {
                applied = applySourceTextEdit(
                    MarkdownTextEdit(
                        range: commitDisplayRange,
                        replacement: markedText,
                        selectedRange: NSRange(location: commitDisplayRange.location + commitLength, length: 0)
                    ),
                    to: tv,
                    checksShouldChange: false,
                    actionName: "Commit Marked Text"
                )
            }
            _ = editorSession.dispatch(.clearComposition)
        } else {
            updateEditorComposition(
                markedText: markedText,
                replacementDisplayRange: replacementRange,
                markedSelection: markedSelection
            )
            isProgrammaticEdit = true
            tv.setMarkedText(markedText, selectedRange: markedSelection, replacementRange: replacementRange)
            if !tv.hasMarkedText(),
               let nativeTextView = tv as? NativeTextView {
                let displayLengthAfterMarkedText = (nativeTextView.string as NSString).length
                let syntheticRange = safeRange(
                    NSRange(location: replacementRange.location, length: markedLength),
                    inLength: displayLengthAfterMarkedText
                )
                nativeTextView.installSyntheticMarkedTextRange(syntheticRange)
                let syntheticSelection = safeRange(
                    NSRange(
                        location: syntheticRange.location + markedSelection.location,
                        length: markedSelection.length
                    ),
                    inLength: displayLengthAfterMarkedText
                )
                nativeTextView.setSelectedRangeIfNeeded(syntheticSelection)
                if syntheticRange.length > 0 {
                    let paragraph = (nativeTextView.string as NSString).paragraphRange(for: syntheticRange)
                    restyleParagraphs([paragraph], in: nativeTextView)
                }
            }
            isProgrammaticEdit = false
            applied = true
        }
        textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: tv))
        postSimulateMarkedTextCompletion(applied: applied, committed: shouldCommit, beforeSelection: beforeSelection, textView: tv)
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

    @objc func handleImageProviderChange(_ notification: Notification) {
        guard let tv = textView else { return }
        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        restyleTextView(tv, paragraphCandidates: [fullRange])
    }

    @objc func handleDiagramRendererChange(_ notification: Notification) {
        guard let tv = textView else { return }
        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        restyleTextView(tv, paragraphCandidates: [fullRange])
    }

    private func actionName(for command: MarkdownTableEditCommand) -> String {
        switch command {
        case .insertTable:
            return "Insert Table"
        case .showSource:
            return "Show Table Source"
        case .insertRowAbove, .insertRowBelow:
            return "Insert Table Row"
        case .deleteRow:
            return "Delete Table Row"
        case .insertColumnBefore, .insertColumnAfter:
            return "Insert Table Column"
        case .deleteColumn:
            return "Delete Table Column"
        case .resizeTable:
            return "Resize Table"
        case .moveRowUp, .moveRowDown:
            return "Move Table Row"
        case .moveColumnLeft, .moveColumnRight:
            return "Move Table Column"
        case .alignColumnNone, .alignColumnLeft, .alignColumnCenter, .alignColumnRight:
            return "Set Table Column Alignment"
        }
    }

    private func safeRange(_ range: NSRange, inLength length: Int) -> NSRange {
        let location = min(max(0, range.location), length)
        let remainingLength = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), remainingLength))
    }

    private func postInsertTextCompletion(applied: Bool, insertedText: String, textView: NSTextView) {
        guard let name = configuration.services.bus.insertTextDidComplete else { return }
        let selection = textView.selectedRange()
        let storageText = displayState?.storage ?? textView.string
        NotificationCenter.default.post(
            name: name,
            object: textView,
            userInfo: [
                "applied": applied,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "textLength": (storageText as NSString).length,
                "containsInsertedText": storageText.contains(insertedText)
            ]
        )
    }

    private func postSetSelectionCompletion(applied: Bool, textView: NSTextView) {
        guard let name = configuration.services.bus.setSelectionDidComplete else { return }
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

    private func postRevealRangeCompletion(applied: Bool, range: NSRange, textView: NSTextView) {
        guard let name = configuration.services.bus.revealRangeDidComplete else { return }
        NotificationCenter.default.post(
            name: name,
            object: textView,
            userInfo: [
                "applied": applied,
                "rangeLocation": range.location,
                "rangeLength": range.length,
                "textLength": (textView.string as NSString).length
            ]
        )
    }

    private func postSimulateMarkedTextCompletion(
        applied: Bool,
        committed: Bool = false,
        beforeSelection: NSRange,
        textView: NSTextView
    ) {
        guard let name = configuration.services.bus.simulateMarkedTextDidComplete else { return }
        let selection = textView.selectedRange()
        let markedRange = textView.markedRange()
        NotificationCenter.default.post(
            name: name,
            object: textView,
            userInfo: [
                "applied": applied,
                "beforeSelectionLocation": beforeSelection.location,
                "beforeSelectionLength": beforeSelection.length,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "markedLocation": markedRange.location,
                "markedLength": markedRange.length,
                "hasMarkedText": textView.hasMarkedText(),
                "committed": committed,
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
