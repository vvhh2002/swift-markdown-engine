//
//  MarkdownEditorBus.swift
//  MarkdownEngineCore
//
//  Platform-neutral notification names for host/editor coordination.
//

import Foundation

/// Optional notification-name bridge that lets the editor communicate with
/// surrounding UI without hard-coding any names of its own.
///
/// The engine observes the request notifications it is configured with and
/// posts response notifications when supplied. Embedders that do not need
/// cross-view formatting commands simply leave every name `nil`.
public struct MarkdownEditorBus: Sendable {
    /// Posted by the host UI to request the engine apply bold styling.
    public var applyBoldRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply italic styling.
    public var applyItalicRequest: Notification.Name?
    /// Posted by the host UI to request the engine toggle inline-code styling.
    public var applyInlineCodeRequest: Notification.Name?
    /// Posted by the host UI to request the engine toggle fenced code-block styling.
    /// Optional `userInfo["language"] as? String` sets the fence language when wrapping.
    public var applyCodeBlockRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply or remove Markdown link styling.
    /// Expected `userInfo["url"] as? String` for applying a link, or
    /// `userInfo["link"] == "remove"` / ``MarkdownLinkEditCommand.remove`` for unlinking.
    public var applyLinkRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply or remove wiki-link styling.
    /// Optional `userInfo["displayName"] as? String` and `userInfo["id"] as? String`
    /// customize the storage fragment. `userInfo["wikiLink"] == "remove"` unlinks.
    public var applyWikiLinkRequest: Notification.Name?
    /// Posted by the host UI to request the engine apply a heading command.
    /// Expected `userInfo["heading"]` as either ``MarkdownHeadingEditCommand``,
    /// `Int`, `"body"`, or `"h1"`...`"h6"`. Legacy `userInfo["level"] as? Int`
    /// remains supported.
    public var applyHeadingRequest: Notification.Name?
    /// Posted by the host UI to request a list formatting command.
    /// Expected `userInfo["command"]` as either ``MarkdownListEditCommand``
    /// or the command's raw string value.
    public var applyListRequest: Notification.Name?
    /// Posted by the host UI to toggle the task-list checkbox under the current selection.
    public var applyTaskCheckboxToggleRequest: Notification.Name?
    /// Posted by the host UI to request a table edit command.
    /// Expected `userInfo["command"]` as either ``MarkdownTableEditCommand``
    /// or the command's raw string value. ``MarkdownTableEditCommand/resizeTable``
    /// also expects `userInfo["columnCount"]` and `userInfo["bodyRowCount"]`.
    public var applyTableEditRequest: Notification.Name?
    /// Posted by the host UI to insert plain text at the current editor
    /// selection. Expected `userInfo["text"] as? String`.
    public var insertTextRequest: Notification.Name?
    /// Posted by the engine after handling an insert-text request. Intended for
    /// host UI diagnostics and automation; user info includes `"applied" as Bool`,
    /// `"selectionLocation" as Int`, `"selectionLength" as Int`, and
    /// `"textLength" as Int`.
    public var insertTextDidComplete: Notification.Name?
    /// Posted by the host UI to move the current editor selection. Expected
    /// `userInfo["range"] as? NSRange`. Set `userInfo["coordinateSpace"]` to
    /// `"storage"` to map from Markdown storage coordinates in WYSIWYG mode;
    /// otherwise the range is interpreted in display coordinates.
    public var setSelectionRequest: Notification.Name?
    /// Posted by the engine after handling a set-selection request. Intended
    /// for host UI diagnostics and automation; user info includes `"applied" as
    /// `Bool`, `"selectionLocation" as Int`, `"selectionLength" as Int`, and
    /// `"textLength" as Int`.
    public var setSelectionDidComplete: Notification.Name?
    /// Posted by the host UI to scroll a range into view without changing the
    /// current editor selection. Expected `userInfo["range"] as? NSRange`.
    /// Set `userInfo["coordinateSpace"]` to `"storage"` to map from Markdown
    /// storage coordinates in WYSIWYG mode; otherwise the range is interpreted
    /// in display coordinates.
    public var revealRangeRequest: Notification.Name?
    /// Posted by the engine after handling a reveal-range request. Intended
    /// for host UI diagnostics and automation; user info includes `"applied"
    /// as `Bool`, `"rangeLocation" as Int`, `"rangeLength" as Int`, and
    /// `"textLength" as Int`.
    public var revealRangeDidComplete: Notification.Name?
    /// Posted by the host UI to simulate an input-method marked text update in
    /// UI automation. Expected `userInfo["text"] as? String`; optional
    /// `userInfo["replacementRange"] as? NSRange` overrides the current editor
    /// selection.
    public var simulateMarkedTextRequest: Notification.Name?
    /// Posted by the engine after handling a simulated marked-text request.
    /// User info includes `"applied" as Bool`, `"beforeSelectionLocation" as
    /// Int`, `"selectionLocation" as Int`, `"markedLocation" as Int`,
    /// `"markedLength" as Int`, and `"hasMarkedText" as Bool`.
    public var simulateMarkedTextDidComplete: Notification.Name?
    /// Posted by the host UI to simulate holding a vertical arrow key in UI
    /// automation. Expected `userInfo["key"] as? String` with `"up"` or
    /// `"down"`; optional `userInfo["repeatCount"] as? Int` controls the
    /// number of movement ticks.
    public var simulateVerticalArrowHoldRequest: Notification.Name?
    /// Posted by the engine after handling a simulated vertical-arrow hold.
    /// User info includes `"applied" as Bool`, `"key" as String`,
    /// `"repeatCount" as Int`, `"selectionLocation" as Int`,
    /// `"selectionLength" as Int`, and `"textLength" as Int`.
    public var simulateVerticalArrowHoldDidComplete: Notification.Name?
    /// Posted by the host UI to simulate keyboard avoidance in UI automation.
    /// Expected `userInfo["bottomInset"] as? CGFloat`.
    public var simulateKeyboardAvoidanceRequest: Notification.Name?
    /// Posted by the engine after layout/restyle cycles with rendered element
    /// geometry for UI automation. User info includes `"boxes" as String`,
    /// `"reason" as String`, and `"count" as Int`.
    public var renderedElementBoxesDidChange: Notification.Name?
    /// Posted by the engine after every selection change with bold state.
    /// User info includes `MarkdownBoldSelectionState.notificationUserInfoKey`
    /// as ``MarkdownBoldSelectionState`` plus the legacy `"isBold" as Bool`.
    public var selectionBoldDidChange: Notification.Name?
    /// Posted by the engine after every selection change with italic state.
    /// User info includes `MarkdownItalicSelectionState.notificationUserInfoKey`
    /// as ``MarkdownItalicSelectionState`` plus the legacy `"isItalic" as Bool`.
    public var selectionItalicDidChange: Notification.Name?
    /// Posted by the engine after every selection change with inline-code state.
    /// User info includes `MarkdownInlineCodeSelectionState.notificationUserInfoKey`
    /// as ``MarkdownInlineCodeSelectionState`` plus the legacy `"isInlineCode" as Bool`.
    public var selectionInlineCodeDidChange: Notification.Name?
    /// Posted by the engine after every selection change with fenced code-block state.
    /// User info includes:
    /// - `MarkdownCodeBlockSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownCodeBlockSelectionState``
    /// - `MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey` as `Bool`
    /// - `MarkdownCodeBlockSelectionState.languageUserInfoKey` as `String`
    public var selectionCodeBlockDidChange: Notification.Name?
    /// Posted by the engine after every selection change with Markdown link state.
    /// User info includes:
    /// - `MarkdownLinkSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownLinkSelectionState``
    /// - `MarkdownLinkSelectionState.isLinkUserInfoKey` as `Bool`
    /// - `MarkdownLinkSelectionState.urlUserInfoKey` as `String`
    /// - `MarkdownLinkSelectionState.textUserInfoKey` as `String`
    public var selectionLinkDidChange: Notification.Name?
    /// Posted by the engine after every selection change with wiki-link state.
    /// User info includes:
    /// - `MarkdownWikiLinkSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownWikiLinkSelectionState``
    /// - `MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey` as `Bool`
    /// - `MarkdownWikiLinkSelectionState.displayNameUserInfoKey` as `String`
    /// - `MarkdownWikiLinkSelectionState.idUserInfoKey` as `String`
    public var selectionWikiLinkDidChange: Notification.Name?
    /// Posted by the engine after every selection change with heading state
    /// for the current selection.
    /// User info includes:
    /// - `MarkdownHeadingSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownHeadingSelectionState``
    /// - `MarkdownHeadingSelectionState.isHeadingUserInfoKey` as `Bool`
    /// - `MarkdownHeadingSelectionState.levelUserInfoKey` as `Int`
    public var selectionHeadingDidChange: Notification.Name?
    /// Posted by the engine after every selection change with list state
    /// for the current selection.
    /// User info includes:
    /// - `MarkdownListSelectionState.notificationUserInfoKey` as
    ///   ``MarkdownListSelectionState``
    /// - `MarkdownListSelectionState.isListUserInfoKey` as `Bool`
    /// - `MarkdownListSelectionState.kindUserInfoKey` as `String`
    public var selectionListDidChange: Notification.Name?
    /// Posted by the engine after every selection change with task-checkbox
    /// availability for the current selection.
    /// User info includes:
    /// - `MarkdownTaskCheckboxAvailability.notificationUserInfoKey` as
    ///   ``MarkdownTaskCheckboxAvailability``
    /// - `MarkdownTaskCheckboxAvailability.canToggleUserInfoKey` as `Bool`
    /// - `MarkdownTaskCheckboxAvailability.isCheckedUserInfoKey` as `Bool`
    public var selectionTaskCheckboxAvailabilityDidChange: Notification.Name?
    /// Posted by the engine after every selection change with table-command
    /// availability for the current selection.
    /// User info includes:
    /// - `MarkdownTableEditAvailability.notificationUserInfoKey` as
    ///   ``MarkdownTableEditAvailability``
    /// - `MarkdownTableEditAvailability.availableCommandsUserInfoKey` as `[String]`
    /// - `MarkdownTableEditAvailability.isInTableUserInfoKey` as `Bool`
    /// - `MarkdownTableEditAvailability.currentColumnAlignmentUserInfoKey` as `String`
    public var selectionTableEditAvailabilityDidChange: Notification.Name?
    /// Posted by the host UI to scroll an in-document find match into view
    /// and highlight all matches. Expected `userInfo["range"] as? NSRange`,
    /// `userInfo["currentIndex"] as? Int`, `userInfo["allRanges"] as? [NSRange]`.
    public var findScrollToRange: Notification.Name?
    /// Posted by the host UI to clear all in-document find highlights.
    public var findClearHighlights: Notification.Name?
    /// Posted by the host UI to apply generic range highlights. Expected
    /// `userInfo["ranges"] as? [NSRange]`; optional
    /// `userInfo["currentIndex"] as? Int` uses the current-match color for
    /// that item. Ranges are display coordinates.
    public var highlightRangesRequest: Notification.Name?
    /// Posted by the host UI to clear generic range highlights.
    public var clearRangeHighlightsRequest: Notification.Name?

    public init(
        applyBoldRequest: Notification.Name? = nil,
        applyItalicRequest: Notification.Name? = nil,
        applyInlineCodeRequest: Notification.Name? = nil,
        applyCodeBlockRequest: Notification.Name? = nil,
        applyLinkRequest: Notification.Name? = nil,
        applyWikiLinkRequest: Notification.Name? = nil,
        applyHeadingRequest: Notification.Name? = nil,
        applyListRequest: Notification.Name? = nil,
        applyTaskCheckboxToggleRequest: Notification.Name? = nil,
        applyTableEditRequest: Notification.Name? = nil,
        insertTextRequest: Notification.Name? = nil,
        insertTextDidComplete: Notification.Name? = nil,
        setSelectionRequest: Notification.Name? = nil,
        setSelectionDidComplete: Notification.Name? = nil,
        revealRangeRequest: Notification.Name? = nil,
        revealRangeDidComplete: Notification.Name? = nil,
        simulateMarkedTextRequest: Notification.Name? = nil,
        simulateMarkedTextDidComplete: Notification.Name? = nil,
        simulateVerticalArrowHoldRequest: Notification.Name? = nil,
        simulateVerticalArrowHoldDidComplete: Notification.Name? = nil,
        simulateKeyboardAvoidanceRequest: Notification.Name? = nil,
        renderedElementBoxesDidChange: Notification.Name? = nil,
        selectionBoldDidChange: Notification.Name? = nil,
        selectionItalicDidChange: Notification.Name? = nil,
        selectionInlineCodeDidChange: Notification.Name? = nil,
        selectionCodeBlockDidChange: Notification.Name? = nil,
        selectionLinkDidChange: Notification.Name? = nil,
        selectionWikiLinkDidChange: Notification.Name? = nil,
        selectionHeadingDidChange: Notification.Name? = nil,
        selectionListDidChange: Notification.Name? = nil,
        selectionTaskCheckboxAvailabilityDidChange: Notification.Name? = nil,
        selectionTableEditAvailabilityDidChange: Notification.Name? = nil,
        findScrollToRange: Notification.Name? = nil,
        findClearHighlights: Notification.Name? = nil,
        highlightRangesRequest: Notification.Name? = nil,
        clearRangeHighlightsRequest: Notification.Name? = nil
    ) {
        self.applyBoldRequest = applyBoldRequest
        self.applyItalicRequest = applyItalicRequest
        self.applyInlineCodeRequest = applyInlineCodeRequest
        self.applyCodeBlockRequest = applyCodeBlockRequest
        self.applyLinkRequest = applyLinkRequest
        self.applyWikiLinkRequest = applyWikiLinkRequest
        self.applyHeadingRequest = applyHeadingRequest
        self.applyListRequest = applyListRequest
        self.applyTaskCheckboxToggleRequest = applyTaskCheckboxToggleRequest
        self.applyTableEditRequest = applyTableEditRequest
        self.insertTextRequest = insertTextRequest
        self.insertTextDidComplete = insertTextDidComplete
        self.setSelectionRequest = setSelectionRequest
        self.setSelectionDidComplete = setSelectionDidComplete
        self.revealRangeRequest = revealRangeRequest
        self.revealRangeDidComplete = revealRangeDidComplete
        self.simulateMarkedTextRequest = simulateMarkedTextRequest
        self.simulateMarkedTextDidComplete = simulateMarkedTextDidComplete
        self.simulateVerticalArrowHoldRequest = simulateVerticalArrowHoldRequest
        self.simulateVerticalArrowHoldDidComplete = simulateVerticalArrowHoldDidComplete
        self.simulateKeyboardAvoidanceRequest = simulateKeyboardAvoidanceRequest
        self.renderedElementBoxesDidChange = renderedElementBoxesDidChange
        self.selectionBoldDidChange = selectionBoldDidChange
        self.selectionItalicDidChange = selectionItalicDidChange
        self.selectionInlineCodeDidChange = selectionInlineCodeDidChange
        self.selectionCodeBlockDidChange = selectionCodeBlockDidChange
        self.selectionLinkDidChange = selectionLinkDidChange
        self.selectionWikiLinkDidChange = selectionWikiLinkDidChange
        self.selectionHeadingDidChange = selectionHeadingDidChange
        self.selectionListDidChange = selectionListDidChange
        self.selectionTaskCheckboxAvailabilityDidChange = selectionTaskCheckboxAvailabilityDidChange
        self.selectionTableEditAvailabilityDidChange = selectionTableEditAvailabilityDidChange
        self.findScrollToRange = findScrollToRange
        self.findClearHighlights = findClearHighlights
        self.highlightRangesRequest = highlightRangesRequest
        self.clearRangeHighlightsRequest = clearRangeHighlightsRequest
    }

    public static let `default` = MarkdownEditorBus()
}
