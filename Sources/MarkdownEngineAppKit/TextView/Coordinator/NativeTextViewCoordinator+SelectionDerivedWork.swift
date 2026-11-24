//
//  NativeTextViewCoordinator+SelectionDerivedWork.swift
//  MarkdownEngineAppKit
//
//  Moves non-critical selection-derived state off the NSTextView selection hot path.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    private struct SelectionDerivedSnapshot: Sendable {
        var generation: Int
        var sourceText: String
        var displayText: String
        var displayState: MarkdownDisplayState?
        var selection: EditorSelection
        var parsed: ParsedDocument
        var configuration: MarkdownCoreConfiguration
        var activeTokenIndices: Set<Int>
        var canUndo: Bool
        var canRedo: Bool
        var includeInlineSelection: Bool
        var imageEmbedPreviewIsAllowed: Bool
        var refreshCodeBlockSelections: Bool
    }

    private struct CodeBlockSelectionCandidate: Sendable {
        var id: Int
        var displayRange: NSRange
        var language: String?
        var code: String
    }

    private struct TableSelectionCandidate: Sendable {
        var id: Int
        var displayRange: NSRange
        var context: MarkdownTableEditContext
    }

    private struct SelectionDerivedResult: Sendable {
        var generation: Int
        var selectionContext: EditorSelectionContext
        var inlineSelectionState: InlineSelectionState?
        var isImageEmbedActive: Bool
        var codeBlockCandidates: [CodeBlockSelectionCandidate]?
        var tableCandidate: TableSelectionCandidate?
    }

    func invalidateSelectionDerivedWork() {
        selectionDerivedWorkGeneration += 1
        selectionDerivedWorkTask?.cancel()
        selectionDerivedWorkTask = nil
    }

    func currentEditorSelectionForDerivedWork(
        textView: NSTextView,
        sourceSelection: NSRange
    ) -> EditorSelection {
        if let displayState {
            return EditorSelection.display(textView.selectedRange(), displayState: displayState)
        }
        return EditorSelection(
            storageRange: sourceSelection,
            displayRange: textView.selectedRange()
        )
    }

    func scheduleSelectionDerivedWork(
        textView: NSTextView,
        sourceText: String,
        displayState: MarkdownDisplayState?,
        selection: EditorSelection,
        parsed: ParsedDocument,
        activeTokenIndices: Set<Int>,
        includeInlineSelection: Bool,
        imageEmbedPreviewIsAllowed: Bool,
        refreshCodeBlockSelections: Bool
    ) {
        selectionDerivedWorkGeneration += 1
        let generation = selectionDerivedWorkGeneration
        selectionDerivedWorkTask?.cancel()

        let snapshot = SelectionDerivedSnapshot(
            generation: generation,
            sourceText: sourceText,
            displayText: textView.string,
            displayState: displayState,
            selection: selection,
            parsed: parsed,
            configuration: configuration.coreConfiguration,
            activeTokenIndices: activeTokenIndices,
            canUndo: editorSession.canUndo,
            canRedo: editorSession.canRedo,
            includeInlineSelection: includeInlineSelection,
            imageEmbedPreviewIsAllowed: imageEmbedPreviewIsAllowed,
            refreshCodeBlockSelections: refreshCodeBlockSelections
        )

        selectionDerivedWorkTask = Task(priority: .userInitiated) { [weak self, weak textView, snapshot] in
            let result = Self.makeSelectionDerivedResult(from: snapshot)
            guard !Task.isCancelled else { return }
            guard let coordinator = self, let targetTextView = textView else { return }
            await MainActor.run {
                coordinator.applySelectionDerivedResult(result, snapshot: snapshot, to: targetTextView)
            }
        }
    }

    private static func makeSelectionDerivedResult(
        from snapshot: SelectionDerivedSnapshot
    ) -> SelectionDerivedResult {
        let parsedDocument = snapshot.parsed.document
        let selectionContext = EditorSelectionContext.make(
            selection: snapshot.selection,
            parsedDocument: parsedDocument,
            canUndo: snapshot.canUndo,
            canRedo: snapshot.canRedo
        )
        let inlineResult = snapshot.includeInlineSelection
            ? makeInlineSelectionResult(from: snapshot)
            : (state: nil, isImageEmbedActive: false)
        let codeBlockCandidates = snapshot.refreshCodeBlockSelections
            ? makeCodeBlockSelectionCandidates(from: snapshot)
            : nil
        let tableCandidate = makeTableSelectionCandidate(from: snapshot)

        return SelectionDerivedResult(
            generation: snapshot.generation,
            selectionContext: selectionContext,
            inlineSelectionState: inlineResult.state,
            isImageEmbedActive: inlineResult.isImageEmbedActive,
            codeBlockCandidates: codeBlockCandidates,
            tableCandidate: tableCandidate
        )
    }

    private func applySelectionDerivedResult(
        _ result: SelectionDerivedResult,
        snapshot: SelectionDerivedSnapshot,
        to textView: NSTextView
    ) {
        guard result.generation == selectionDerivedWorkGeneration,
              editorSession.state.sourceText == snapshot.sourceText,
              textView.string == snapshot.displayText,
              textView.selectedRange() == snapshot.selection.displayRange else {
            return
        }

        postSelectionStates(result.selectionContext)
        onSelectionRangeChange?(snapshot.selection.storageRange)

        let caretRect: CGRect?
        if let range = result.inlineSelectionState?.selection.displayRange,
           let rect = textView.viewRect(forCharacterRange: range, using: layoutBridge) {
            caretRect = rect
        } else if result.inlineSelectionState != nil {
            caretRect = textView.viewRect(forCharacterRange: textView.selectedRange(), using: layoutBridge)
        } else {
            caretRect = nil
        }

        applyInlineSelectionState(
            result.inlineSelectionState,
            isImageEmbedActive: result.isImageEmbedActive,
            caretRect: caretRect
        )

        if let candidates = result.codeBlockCandidates {
            applyCodeBlockSelectionCandidates(candidates, to: textView)
        }
        applyTableSelectionCandidate(result.tableCandidate, to: textView)
    }

    private static func makeInlineSelectionResult(
        from snapshot: SelectionDerivedSnapshot
    ) -> (state: InlineSelectionState?, isImageEmbedActive: Bool) {
        let nsText = snapshot.sourceText as NSString
        let selectionLocation = snapshot.selection.storageRange.location
        let inlineContext = inlineTokenContext(
            at: selectionLocation,
            parsed: snapshot.parsed,
            text: nsText
        )
        let isImageEmbedActive = inlineContext?.kind == .imageEmbed
        guard let inlineContext else {
            return (nil, false)
        }

        let displayText = snapshot.displayText as NSString
        let openingMarkerLength = inlineContext.kind == .imageEmbed ? 3 : 2
        let displayRange = selectionDisplayRange(
            for: inlineContext.token,
            openingMarkerLength: openingMarkerLength
        )
        guard NSMaxRange(displayRange) <= displayText.length else {
            return (nil, isImageEmbedActive)
        }

        let shouldShowInlinePreview: Bool
        switch inlineContext.kind {
        case .wikiLink:
            shouldShowInlinePreview = true
        case .imageEmbed:
            shouldShowInlinePreview = snapshot.imageEmbedPreviewIsAllowed
                && selectionLocation >= inlineContext.token.range.location + 3
                && selectionLocation <= NSMaxRange(inlineContext.token.range) - 2
        }
        guard shouldShowInlinePreview else {
            return (nil, isImageEmbedActive)
        }

        let storageRange = inlineContext.kind == .wikiLink
            ? storageRange(
                containingDisplayLocation: snapshot.selection.displayRange.location,
                displayRange: displayRange,
                metadata: snapshot.displayState?.wikiLinkMetadata ?? [:]
            )
            : nil
        let selection = WikiLinkSelection(
            displayRange: displayRange,
            storageRange: storageRange,
            placeholder: displayText.substring(with: displayRange)
        )
        return (InlineSelectionState(kind: inlineContext.kind, selection: selection), isImageEmbedActive)
    }

    private static func makeCodeBlockSelectionCandidates(
        from snapshot: SelectionDerivedSnapshot
    ) -> [CodeBlockSelectionCandidate] {
        let activeDisplayState = snapshot.displayState?.mode == .wysiwyg ? snapshot.displayState : nil
        let storageText = activeDisplayState?.storage ?? snapshot.sourceText
        let nsStorageText = storageText as NSString
        let displayText = snapshot.displayText as NSString
        return snapshot.parsed.tokens.enumerated().compactMap { originalIndex, token in
            guard token.kind == .codeBlock,
                  !snapshot.activeTokenIndices.contains(originalIndex) else {
                return nil
            }
            let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: token.range)
                ?? token.range
            guard NSMaxRange(displayRange) <= displayText.length,
                  NSMaxRange(token.contentRange) <= nsStorageText.length else {
                return nil
            }
            return CodeBlockSelectionCandidate(
                id: originalIndex,
                displayRange: displayRange,
                language: MarkdownTokenizer.extractLanguage(from: token, in: storageText),
                code: nsStorageText.substring(with: token.contentRange)
            )
        }
    }

    private static func makeTableSelectionCandidate(
        from snapshot: SelectionDerivedSnapshot
    ) -> TableSelectionCandidate? {
        makeTableSelectionCandidate(
            sourceText: snapshot.sourceText,
            displayText: snapshot.displayText,
            displayState: snapshot.displayState,
            storageSelection: snapshot.selection.storageRange,
            parsedDocument: snapshot.parsed.document,
            configuration: snapshot.configuration
        )
    }

    func updateTableSelection(textView: NSTextView) {
        let sourceText = styleSourceText(for: textView.string)
        let parsed = parsedDocument(for: sourceText)
        let storageSelection = storageSelectionRange(forDisplaySelection: textView.selectedRange())
        let candidate = Self.makeTableSelectionCandidate(
            sourceText: sourceText,
            displayText: textView.string,
            displayState: displayState,
            storageSelection: storageSelection,
            parsedDocument: parsed.document,
            configuration: configuration.coreConfiguration
        ) ?? currentWYSIWYGTableSelectionRange().flatMap { stateSelection in
            Self.makeTableSelectionCandidate(
                sourceText: sourceText,
                displayText: textView.string,
                displayState: displayState,
                storageSelection: stateSelection,
                parsedDocument: parsed.document,
                configuration: configuration.coreConfiguration
            )
        }
        guard let candidate else {
            onTableSelectionChange?(nil)
            return
        }
        if let nativeTextView = textView as? NativeTextView {
            nativeTextView.ensureVisibleLayout()
        }
        applyTableSelectionCandidate(candidate, to: textView)
    }

    private func currentWYSIWYGTableSelectionRange() -> NSRange? {
        switch wysiwygInteractionState {
        case .editing(.tableSelection(_, let selectionRange)):
            return selectionRange
        case .editing(.tableCellEditing(_, let cellRange)):
            return cellRange
        case .viewing,
             .editing(.nonTableEditing),
             .editing(.nonTableSelection),
             .editing(.wholeTableSourceEditing):
            return nil
        }
    }

    func applyRenderedTablePointerSelection(
        textView: NSTextView,
        displaySelection: NSRange,
        sourceSelection explicitSourceSelection: NSRange?
    ) {
        guard configuration.editingMode == .wysiwyg,
              let currentDisplayState = displayState,
              currentDisplayState.mode == .wysiwyg,
              currentDisplayState.display == textView.string,
              editorSession.state.sourceText == currentDisplayState.storage else {
            return
        }

        let displayLength = (textView.string as NSString).length
        let safeLocation = min(max(0, displaySelection.location), displayLength)
        let safeLength = min(max(0, displaySelection.length), max(0, displayLength - safeLocation))
        let safeDisplaySelection = NSRange(location: safeLocation, length: safeLength)
        let sourceSelection = explicitSourceSelection
            ?? storageSelectionRange(forDisplaySelection: safeDisplaySelection)
        guard sourceSelection.location != NSNotFound else { return }

        let parsed = MarkdownDocumentQuery.snapshot(for: editorSession.state.parsedDocument)
        selectionEntryOrigin = .pointer
        transitionWYSIWYGInteractionState(
            sourceText: currentDisplayState.storage,
            displaySelection: safeDisplaySelection,
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: .pointerClick,
            entryOrigin: .pointer
        )
        if let candidate = Self.makeTableSelectionCandidate(
            sourceText: currentDisplayState.storage,
            displayText: textView.string,
            displayState: currentDisplayState,
            storageSelection: sourceSelection,
            parsedDocument: parsed.document,
            configuration: configuration.coreConfiguration
        ) {
            if let nativeTextView = textView as? NativeTextView {
                nativeTextView.ensureVisibleLayout()
            }
            applyTableSelectionCandidate(candidate, to: textView)
        } else {
            updateTableSelection(textView: textView)
        }
        publishRenderedElementBoxesDebug(from: textView, reason: "renderedTablePointerSelection")

        let stateDebug = wysiwygDebugFields(
            sourceSelection: sourceSelection,
            parsed: parsed,
            entryOrigin: .pointer
        )
        markdownEditorLogger.debug(
            "Rendered table pointer selection applied. displaySelection=(\(safeDisplaySelection.location, privacy: .public), \(safeDisplaySelection.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), \(stateDebug, privacy: .public)"
        )
        markdownEditorUITestLog(
            "Rendered table pointer selection applied. displaySelection=(\(safeDisplaySelection.location), \(safeDisplaySelection.length)), sourceSelection=(\(sourceSelection.location), \(sourceSelection.length)), \(stateDebug)"
        )
    }

    private static func makeTableSelectionCandidate(
        sourceText: String,
        displayText: String,
        displayState: MarkdownDisplayState?,
        storageSelection: NSRange,
        parsedDocument: MarkdownParsedDocument? = nil,
        configuration: MarkdownCoreConfiguration = .default
    ) -> TableSelectionCandidate? {
        guard configuration.editingMode == .wysiwyg else {
            return nil
        }
        let document = MarkdownDocumentQuery.document(
            text: sourceText,
            document: parsedDocument,
            configuration: configuration
        )
        guard let context = MarkdownTableEditingRules.context(
            in: document,
            selectedRange: storageSelection
        ) else {
            return nil
        }
        if tableSourceRevealIsVisible(for: context.tableRange, displayState: displayState, document: document) {
            return nil
        }
        let activeDisplayState = displayState?.mode == .wysiwyg ? displayState : nil
        let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: context.tableRange)
            ?? context.tableRange
        let displayText = displayText as NSString
        guard displayRange.location >= 0,
              displayRange.length >= 0,
              NSMaxRange(displayRange) <= displayText.length else {
            return nil
        }
        return TableSelectionCandidate(
            id: context.tableRange.location,
            displayRange: displayRange,
            context: context
        )
    }

    private static func tableSourceRevealIsVisible(
        for tableRange: NSRange,
        displayState: MarkdownDisplayState?,
        document: MarkdownParsedDocument
    ) -> Bool {
        guard let displayState,
              displayState.mode == .wysiwyg else {
            return false
        }
        guard !displayState.sourceRevealTokenIndices.isEmpty else {
            return false
        }
        return document.markup.descendants(includingSelf: true).contains { node in
            guard case .table = node.kind,
                  node.range == tableRange,
                  let tokenIndex = node.tokenIndex else {
                return false
            }
            return displayState.sourceRevealTokenIndices.contains(tokenIndex)
        }
    }

    private func applyInlineSelectionState(
        _ inlineSelectionState: InlineSelectionState?,
        isImageEmbedActive: Bool,
        caretRect: CGRect?
    ) {
        self.isWikiLinkActive = inlineSelectionState?.kind == .wikiLink
        self.isImageEmbedActive = isImageEmbedActive
        if let caretRect {
            onCaretRectChange?(caretRect)
        }
        onInlineSelectionChange?(inlineSelectionState)
    }

    private func applyCodeBlockSelectionCandidates(
        _ candidates: [CodeBlockSelectionCandidate],
        to textView: NSTextView
    ) {
        guard let textContainer = textView.textContainer else {
            onCodeBlockSelectionChange?([])
            return
        }
        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        if !didEnsureLayoutForCurrentDocument, let textLayoutManager = textView.textLayoutManager {
            let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? (textView.string as NSString).length)
            if let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect),
               NSIntersectionRange(visibleRange, fullRange).length > 0 {
                layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
            } else {
                textLayoutManager.textViewportLayoutController.layoutViewport()
            }
            didEnsureLayoutForCurrentDocument = true
        }
        let selections = candidates.compactMap { candidate -> CodeBlockSelection? in
            guard var boundingRect = textView.viewRect(
                forCharacterRange: candidate.displayRange,
                using: layoutBridge
            ) else {
                return nil
            }
            boundingRect.origin.x = textView.textContainerOrigin.x - scrollOffset.x
            boundingRect.size.width = textContainer.containerSize.width
            return CodeBlockSelection(
                id: candidate.id,
                rect: boundingRect,
                language: candidate.language,
                code: candidate.code
            )
        }
        onCodeBlockSelectionChange?(selections)
    }

    private func applyTableSelectionCandidate(
        _ candidate: TableSelectionCandidate?,
        to textView: NSTextView
    ) {
        guard let candidate else {
            lastPublishedTableSelection = nil
            onTableSelectionChange?(nil)
            return
        }
        guard let boundingRect = tableSelectionBoundingRect(for: candidate, in: textView) else {
            lastPublishedTableSelection = nil
            onTableSelectionChange?(nil)
            return
        }
        let selection = TableSelection(
            id: candidate.id,
            rect: boundingRect,
            context: candidate.context
        )
        lastPublishedTableSelection = selection
        onTableSelectionChange?(selection)
        let rectDescription = String(
            format: "%.1f,%.1f,%.1f,%.1f",
            selection.rect.origin.x,
            selection.rect.origin.y,
            selection.rect.width,
            selection.rect.height
        )
        markdownEditorUITestLog(
            "Rendered table toolbar selection published. id=\(selection.id), rect=\(rectDescription), selectedCell=\(selection.context.selectedRowIndex),\(selection.context.selectedColumnIndex), rows=\(selection.bodyRowCount), columns=\(selection.columnCount)"
        )
    }

    private func tableSelectionBoundingRect(
        for candidate: TableSelectionCandidate,
        in textView: NSTextView
    ) -> CGRect? {
        guard let textStorage = textView.textStorage,
              candidate.displayRange.location != NSNotFound,
              candidate.displayRange.length > 0 else {
            return nil
        }
        let clampedRange = NSIntersectionRange(
            candidate.displayRange,
            NSRange(location: 0, length: textStorage.length)
        )
        guard clampedRange.length > 0 else { return nil }

        return renderedTableLayout(
            intersecting: clampedRange,
            in: textView
        )?.tableRect
    }

    private static func integerValue(from value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        if let value = value as? NSNumber {
            return value.intValue
        }
        return nil
    }

    private static func inlineTokenContext(
        at selectionLocation: Int,
        parsed: ParsedDocument,
        text: NSString
    ) -> (token: MarkdownToken, kind: InlineSelectionKind)? {
        for token in parsed.imageEmbedTokens {
            guard token.containsSelectionOrStandaloneParagraph(selectionLocation, in: text),
                  !MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: parsed.codeTokens) else {
                continue
            }
            return (token, .imageEmbed)
        }

        for token in parsed.wikiLinkTokens {
            let start = token.range.location + 2
            let end = NSMaxRange(token.range) - 2
            guard selectionLocation >= start && selectionLocation <= end else { continue }
            guard !MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: parsed.codeTokens) else { break }
            return (token, .wikiLink)
        }
        return nil
    }

    private static func selectionDisplayRange(
        for token: MarkdownToken,
        openingMarkerLength: Int
    ) -> NSRange {
        let leftRange = token.markerRanges.first
            ?? NSRange(location: token.range.location, length: min(openingMarkerLength, token.range.length))
        let rightRange = token.markerRanges.last
            ?? NSRange(
                location: max(token.range.location, NSMaxRange(token.range) - min(2, token.range.length)),
                length: min(2, token.range.length)
            )
        return NSRange(location: leftRange.location, length: rightRange.location + rightRange.length - leftRange.location)
    }

    private static func storageRange(
        containingDisplayLocation location: Int,
        displayRange: NSRange,
        metadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata]
    ) -> NSRange? {
        for (key, value) in metadata {
            let keyRange = NSRange(location: key.location, length: key.length)
            if NSLocationInRange(location, keyRange) {
                return value.storageRange
            }
        }
        return metadata[WikiLinkService.RangeKey(displayRange)]?.storageRange
    }
}
