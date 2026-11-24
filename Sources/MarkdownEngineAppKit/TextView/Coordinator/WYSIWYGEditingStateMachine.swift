//
//  WYSIWYGEditingStateMachine.swift
//  MarkdownEngine
//
//  Internal AppKit interaction state for WYSIWYG editing. SwiftUI bindings and
//  EditorSession remain the document source of truth; this state only describes
//  transient editor interaction.
//

import AppKit
import MarkdownEngineCore

enum WYSIWYGInteractionState: Equatable, CustomStringConvertible {
    case viewing
    case editing(WYSIWYGEditState)

    var description: String {
        switch self {
        case .viewing:
            return "viewing"
        case .editing(let state):
            return "editing(\(state))"
        }
    }

    var editStateDescription: String {
        switch self {
        case .viewing:
            return "viewing"
        case .editing(let state):
            return state.description
        }
    }
}

enum WYSIWYGEditState: Equatable, CustomStringConvertible {
    case nonTableEditing(targetRange: NSRange)
    case tableCellEditing(tableRange: NSRange, cellRange: NSRange)
    case nonTableSelection(selectionRange: NSRange)
    case tableSelection(tableRange: NSRange, selectionRange: NSRange)
    case wholeTableSourceEditing(tableRange: NSRange)

    var description: String {
        switch self {
        case .nonTableEditing(let targetRange):
            return "nonTableEditing(target=\(targetRange.inchDescription))"
        case .tableCellEditing(let tableRange, let cellRange):
            return "tableCellEditing(table=\(tableRange.inchDescription), cell=\(cellRange.inchDescription))"
        case .nonTableSelection(let selectionRange):
            return "nonTableSelection(selection=\(selectionRange.inchDescription))"
        case .tableSelection(let tableRange, let selectionRange):
            return "tableSelection(table=\(tableRange.inchDescription), selection=\(selectionRange.inchDescription))"
        case .wholeTableSourceEditing(let tableRange):
            return "wholeTableSourceEditing(table=\(tableRange.inchDescription))"
        }
    }
}

enum WYSIWYGDerivedDisplayState: Equatable, CustomStringConvertible {
    case rendered
    case sourceReveal(NSRange)
    case structuredEdit
    case cellSourceReveal(tableRange: NSRange, cellRange: NSRange)

    var description: String {
        switch self {
        case .rendered:
            return "rendered"
        case .sourceReveal(let range):
            return "sourceReveal(\(range.inchDescription))"
        case .structuredEdit:
            return "structuredEdit"
        case .cellSourceReveal(let tableRange, let cellRange):
            return "cellSourceReveal(table=\(tableRange.inchDescription), cell=\(cellRange.inchDescription))"
        }
    }
}

enum WYSIWYGEditingTransitionReason: String {
    case keyboardInput
    case pointerClick
    case doubleClick
    case dragSelection
    case shiftSelection
    case explicitCommand
    case idleFlush
    case focusLoss
    case escape
    case programmatic
    case textDidChange
    case selectionChange
    case sourceBlockActivation
    case wholeTableSourceCommand
    case plainTypingFastPath
}

struct WYSIWYGDebugSnapshot: Equatable {
    let interactionState: String
    let editState: String
    let derivedDisplayState: String
    let transitionReason: String
    let selectionEntryOrigin: String
}

struct WYSIWYGStateDisplayPlan: Equatable {
    let activeTokenIndices: Set<Int>
    let sourceRevealTokenIndices: Set<Int>
    let sourceRevealRanges: [NSRange]
    let sourcePreviewSuppressedTokenIndices: Set<Int>

    var sourceRevealRangesCount: Int { sourceRevealRanges.count }
}

extension NativeTextViewCoordinator {
    @discardableResult
    func transitionWYSIWYGInteractionState(
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        reason: WYSIWYGEditingTransitionReason,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> WYSIWYGInteractionState {
        guard configuration.editingMode == .wysiwyg else {
            setWYSIWYGInteractionState(.viewing, reason: reason, displaySelection: displaySelection, sourceSelection: sourceSelection)
            return .viewing
        }

        let origin = entryOrigin ?? selectionEntryOrigin
        let next = nextWYSIWYGInteractionState(
            sourceText: sourceText,
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: reason,
            entryOrigin: origin
        )
        setWYSIWYGInteractionState(next, reason: reason, displaySelection: displaySelection, sourceSelection: sourceSelection)
        return next
    }

    func setWYSIWYGInteractionState(
        _ next: WYSIWYGInteractionState,
        reason: WYSIWYGEditingTransitionReason,
        displaySelection: NSRange = NSRange(location: 0, length: 0),
        sourceSelection: NSRange = NSRange(location: 0, length: 0)
    ) {
        let previous = wysiwygInteractionState
        lastWYSIWYGTransitionReason = reason
        guard previous != next else { return }
        wysiwygInteractionState = next
        let diagnosticsActive = (textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
        if diagnosticsActive {
            markdownEditorLogger.debug(
                "WYSIWYG interaction transition. reason=\(reason.rawValue, privacy: .public), previous=\(previous.description, privacy: .public), next=\(next.description, privacy: .public), displaySelection=(\(displaySelection.location, privacy: .public), \(displaySelection.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public))"
            )
        }
    }

    func wysiwygSelectionTransitionReason(
        eventType: NSEvent.EventType?,
        displaySelection: NSRange
    ) -> WYSIWYGEditingTransitionReason {
        switch eventType {
        case .keyDown:
            return displaySelection.length > 0 ? .shiftSelection : .keyboardInput
        case .leftMouseDown, .rightMouseDown:
            return .pointerClick
        case .leftMouseDragged, .rightMouseDragged:
            return .dragSelection
        default:
            if selectionEntryOrigin == .pointer {
                return displaySelection.length > 0 ? .dragSelection : .pointerClick
            }
            return displaySelection.length > 0 ? .selectionChange : .programmatic
        }
    }

    func derivedWYSIWYGDisplayState(
        for node: MarkdownMarkupNode,
        entryOrigin: SelectionEntryOrigin,
        interactionState: WYSIWYGInteractionState? = nil
    ) -> WYSIWYGDerivedDisplayState {
        let state = interactionState ?? wysiwygInteractionState
        switch node.kind {
        case .table:
            if case .editing(.wholeTableSourceEditing(let tableRange)) = state,
               tableRange == node.range {
                return .sourceReveal(node.range)
            }
            if state.referencesWYSIWYGTable(node.range) {
                return .structuredEdit
            }
            return .rendered
        case .tableCell:
            if case .editing(.tableCellEditing(let tableRange, let cellRange)) = state,
               sourceRange(node.range, touches: cellRange) {
                return .cellSourceReveal(tableRange: tableRange, cellRange: cellRange)
            }
            return .rendered
        case .image, .htmlImage, .imageEmbed, .htmlMedia, .codeBlock, .mermaidBlock:
            if state.referencesWYSIWYGSourceRange(node.range) {
                return .sourceReveal(node.range)
            }
            return .rendered
        default:
            guard node.isSourceRevealWhenActive else { return .rendered }
            return state.referencesWYSIWYGSourceRange(node.range)
                ? .sourceReveal(node.range)
                : .rendered
        }
    }

    func currentWYSIWYGDebugSnapshot(
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> WYSIWYGDebugSnapshot {
        let origin = entryOrigin ?? selectionEntryOrigin
        let derived = currentWYSIWYGDerivedDisplayStateDescription(
            sourceSelection: sourceSelection,
            parsed: parsed,
            entryOrigin: origin
        )
        return WYSIWYGDebugSnapshot(
            interactionState: wysiwygInteractionState.description.wysiwygDebugFieldValue,
            editState: wysiwygInteractionState.editStateDescription.wysiwygDebugFieldValue,
            derivedDisplayState: derived.wysiwygDebugFieldValue,
            transitionReason: lastWYSIWYGTransitionReason?.rawValue ?? "none",
            selectionEntryOrigin: origin.rawValue
        )
    }

    func currentWYSIWYGSourceRevealRanges(
        parsed: ParsedDocument
    ) -> [NSRange] {
        sourceRevealRanges(for: wysiwygInteractionState, parsed: parsed)
    }

    func currentWYSIWYGStateDisplayPlan(
        parsed: ParsedDocument,
        activeTokenIndices semanticActiveTokenIndices: Set<Int>,
        explicitSourceRevealTokenIndices: Set<Int> = [],
        forcedSourcePreviewSuppressedTokenIndices: Set<Int> = [],
        interactionState: WYSIWYGInteractionState? = nil
    ) -> WYSIWYGStateDisplayPlan {
        let state = interactionState ?? wysiwygInteractionState
        let sourceRevealRanges = sourceRevealRanges(for: state, parsed: parsed)
        var sourceRevealTokenIndices = sourceRevealTokenIndices(for: state, parsed: parsed)
        sourceRevealTokenIndices.formUnion(explicitSourceRevealTokenIndices)

        var displayActiveTokenIndices = semanticActiveTokenIndices
        removeWYSIWYGAtomActiveTokens(from: &displayActiveTokenIndices, markup: parsed.markup)
        displayActiveTokenIndices = displayActiveTokenIndices.intersection(sourceRevealTokenIndices)

        var suppressed = sourcePreviewSuppressedTokenIndices(
            sourceRevealTokenIndices: sourceRevealTokenIndices,
            sourceRevealRanges: sourceRevealRanges,
            parsed: parsed
        )
        suppressed.formUnion(forcedSourcePreviewSuppressedTokenIndices)
        if let previous = displayState?.sourcePreviewSuppressedTokenIndices {
            suppressed.formUnion(previous.intersection(sourceRevealTokenIndices))
        }
        if case .editing(.tableSelection) = state,
           sourceRevealRanges.isEmpty,
           sourceRevealTokenIndices.isEmpty {
            displayActiveTokenIndices.removeAll()
            suppressed.removeAll()
        }

        return WYSIWYGStateDisplayPlan(
            activeTokenIndices: displayActiveTokenIndices,
            sourceRevealTokenIndices: sourceRevealTokenIndices,
            sourceRevealRanges: sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: suppressed
        )
    }

    func proposedWYSIWYGInteractionState(
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        reason: WYSIWYGEditingTransitionReason,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> WYSIWYGInteractionState {
        guard configuration.editingMode == .wysiwyg else { return .viewing }
        return nextWYSIWYGInteractionState(
            sourceText: sourceText,
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: reason,
            entryOrigin: entryOrigin ?? selectionEntryOrigin
        )
    }

    func wysiwygEditingTargetRange(
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        sourceText: String,
        reason: WYSIWYGEditingTransitionReason
    ) -> NSRange {
        bestNonTableTargetRange(
            sourceSelection: sourceSelection,
            sourceText: sourceText,
            markup: parsed.markup,
            reason: reason
        )
    }

    func wysiwygDebugFields(
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        plan: WYSIWYGStateDisplayPlan? = nil,
        entryOrigin: SelectionEntryOrigin? = nil
    ) -> String {
        let snapshot = currentWYSIWYGDebugSnapshot(
            sourceSelection: sourceSelection,
            parsed: parsed,
            entryOrigin: entryOrigin
        )
        let planRangeCount = plan?.sourceRevealRangesCount ?? currentWYSIWYGSourceRevealRanges(parsed: parsed).count
        let displayRangeCount = displayState?.sourceRevealRanges.count ?? 0
        let suppressedCount = plan?.sourcePreviewSuppressedTokenIndices.count
            ?? displayState?.sourcePreviewSuppressedTokenIndices.count
            ?? 0
        return "interactionState=\(snapshot.interactionState), editState=\(snapshot.editState), derivedDisplayState=\(snapshot.derivedDisplayState), transitionReason=\(snapshot.transitionReason), selectionEntryOrigin=\(snapshot.selectionEntryOrigin), sourceRevealRangesCount=\(planRangeCount), displayStateSourceRevealRangesCount=\(displayRangeCount), stateMachinePlanSourceRevealRangesCount=\(planRangeCount), sourcePreviewSuppressedTokens=\(suppressedCount), \(wysiwygRenderedTableLayoutDebugFields())"
    }

    func wysiwygRenderedTableLayoutDebugFields() -> String {
        let tableMode: String
        let cellMode: String
        switch wysiwygInteractionState {
        case .viewing:
            tableMode = "renderedTable"
            cellMode = "renderedCell"
        case .editing(.tableSelection):
            tableMode = "structuredEdit"
            cellMode = "renderedCell"
        case .editing(.tableCellEditing):
            tableMode = "structuredEdit"
            cellMode = "cellSourceReveal"
        case .editing(.wholeTableSourceEditing):
            tableMode = "sourceReveal"
            cellMode = "sourceText"
        case .editing:
            tableMode = "renderedTable"
            cellMode = "renderedCell"
        }
        let rangeFields = renderedTableStateRangeDebugFields()

        guard let textStorage = textView?.textStorage,
              textStorage.length > 0 else {
            return "tableLayoutID=none, tableLayoutGroupCount=0, tableDisplayMode=\(tableMode), cellDisplayMode=\(cellMode), \(rangeFields), layoutRowCount=0, layoutCellCount=0, layoutColumnCount=0, softBreakCount=0, wrappedCellCount=0, overflowCellCount=0, imageScaleCount=0, cellSourceRevealCount=0, cellLineFragmentCount=0, padding=12x7, verticalAlignment=top, rowHeightMode=automatic"
        }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let debugDisplayRange = renderedTableDebugDisplayRange(fullRange: fullRange)
        let tableLayouts = textView.map {
            renderedTableLayouts(intersecting: debugDisplayRange, in: $0)
        } ?? []
        if !tableLayouts.isEmpty {
            let cells = tableLayouts.flatMap(\.cells)
            let layoutIDField = tableLayouts.map(\.layoutID).prefix(2).joined(separator: "|")
            let verticalField = cells.map(\.verticalAlignment.rawValue).sorted().first ?? "top"
            let rowHeightField = firstRenderedTableRowHeightMode(in: textStorage, fullRange: fullRange)
            let rowCount = tableLayouts.reduce(0) { $0 + $1.rowFrames.count }
            let columnCount = tableLayouts.map { $0.summary.columnCount }.max() ?? 0
            let softBreakCount = cells.filter(\.hasSoftBreak).count
            let wrappedCellCount = cells.filter(\.hasWrappedContent).count
            let overflowCellCount = cells.filter(\.hasOverflow).count
            let imageScaleCount = cells.filter { $0.imageScale < 0.999 }.count
            let cellSourceRevealCount = cells.filter { $0.displayMode == .cellSourceReveal }.count
            let cellLineFragmentCount = cells.reduce(0) { $0 + max(1, $1.lineFragments.count) }
            return "tableLayoutID=\(layoutIDField.isEmpty ? "none" : layoutIDField), tableLayoutGroupCount=\(tableLayouts.count), tableDisplayMode=\(tableMode), cellDisplayMode=\(cellMode), \(rangeFields), layoutRowCount=\(rowCount), layoutCellCount=\(cells.count), layoutColumnCount=\(columnCount), softBreakCount=\(softBreakCount), wrappedCellCount=\(wrappedCellCount), overflowCellCount=\(overflowCellCount), imageScaleCount=\(imageScaleCount), cellSourceRevealCount=\(cellSourceRevealCount), cellLineFragmentCount=\(cellLineFragmentCount), padding=12x7, verticalAlignment=\(verticalField), rowHeightMode=\(rowHeightField)"
        }
        return "tableLayoutID=none, tableLayoutGroupCount=0, tableDisplayMode=\(tableMode), cellDisplayMode=\(cellMode), \(rangeFields), layoutRowCount=0, layoutCellCount=0, layoutColumnCount=0, softBreakCount=0, wrappedCellCount=0, overflowCellCount=0, imageScaleCount=0, cellSourceRevealCount=0, cellLineFragmentCount=0, padding=12x7, verticalAlignment=top, rowHeightMode=automatic, tableLayoutMissing=1"
    }

    private func renderedTableDebugDisplayRange(fullRange: NSRange) -> NSRange {
        let sourceTableRange: NSRange?
        switch wysiwygInteractionState {
        case .editing(.tableSelection(let tableRange, _)),
             .editing(.tableCellEditing(let tableRange, _)),
             .editing(.wholeTableSourceEditing(let tableRange)):
            sourceTableRange = tableRange
        case .viewing, .editing:
            sourceTableRange = nil
        }

        if let sourceTableRange,
           let displayRange = displayState?.mergedDisplayRange(intersectingStorageRange: sourceTableRange) {
            let clampedRange = NSIntersectionRange(displayRange, fullRange)
            if clampedRange.length > 0 {
                return clampedRange
            }
        }
        if let textView,
           let visibleRange = layoutBridge?.visibleCharacterRange(in: textView.visibleRect) {
            let clampedRange = NSIntersectionRange(visibleRange, fullRange)
            if clampedRange.length > 0 {
                return clampedRange
            }
        }
        return fullRange
    }

    private func firstRenderedTableRowHeightMode(
        in textStorage: NSTextStorage,
        fullRange: NSRange
    ) -> String {
        var rowHeightField: String?
        textStorage.enumerateAttribute(.markdownRenderedTableRowHeightMode, in: fullRange, options: []) { value, _, stop in
            guard let value = value as? String else { return }
            rowHeightField = value
            stop.pointee = true
        }
        return rowHeightField ?? "automatic"
    }

    private func renderedTableStateRangeDebugFields() -> String {
        let tableRange: NSRange?
        let cellRange: NSRange?
        switch wysiwygInteractionState {
        case .editing(.tableSelection(let currentTableRange, let selectionRange)):
            tableRange = currentTableRange
            cellRange = selectionRange
        case .editing(.tableCellEditing(let currentTableRange, let currentCellRange)):
            tableRange = currentTableRange
            cellRange = currentCellRange
        case .editing(.wholeTableSourceEditing(let currentTableRange)):
            tableRange = currentTableRange
            cellRange = nil
        case .viewing, .editing:
            tableRange = nil
            cellRange = nil
        }
        return "tableRange=\(tableRange?.inchDescription ?? "none"), cellRange=\(cellRange?.inchDescription ?? "none")"
    }

    private func currentWYSIWYGDerivedDisplayStateDescription(
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        entryOrigin: SelectionEntryOrigin
    ) -> String {
        switch wysiwygInteractionState {
        case .viewing:
            return WYSIWYGDerivedDisplayState.rendered.description
        case .editing(.nonTableEditing(let targetRange)):
            return WYSIWYGDerivedDisplayState.sourceReveal(targetRange).description
        case .editing(.tableCellEditing(let tableRange, let cellRange)):
            return WYSIWYGDerivedDisplayState.cellSourceReveal(
                tableRange: tableRange,
                cellRange: cellRange
            ).description
        case .editing(.wholeTableSourceEditing(let tableRange)):
            return WYSIWYGDerivedDisplayState.sourceReveal(tableRange).description
        case .editing(.nonTableSelection), .editing(.tableSelection):
            return bestWYSIWYGDebugNode(
                sourceSelection: sourceSelection,
                parsed: parsed
            ).map {
                derivedWYSIWYGDisplayState(
                    for: $0,
                    entryOrigin: entryOrigin,
                    interactionState: wysiwygInteractionState
                ).description
            } ?? WYSIWYGDerivedDisplayState.rendered.description
        }
    }

    private func sourceRevealRanges(
        for state: WYSIWYGInteractionState,
        parsed: ParsedDocument
    ) -> [NSRange] {
        switch state {
        case .viewing:
            return []
        case .editing(.nonTableEditing(let targetRange)):
            return normalizedSourceRevealRanges([targetRange], parsed: parsed)
        case .editing(.tableCellEditing(let tableRange, let cellRange)):
            let ranges = parsed.markup.descendants(includingSelf: true).compactMap { node -> NSRange? in
                guard case .tableCell = node.kind,
                      sourceRange(node.range, touches: cellRange),
                      tableRangeContains(node.range, tableRange: tableRange) else {
                    return nil
                }
                return node.contentRange ?? cellRange
            }
            return normalizedSourceRevealRanges(ranges.isEmpty ? [cellRange] : ranges, parsed: parsed)
        case .editing(.wholeTableSourceEditing(let tableRange)):
            return normalizedSourceRevealRanges([tableRange], parsed: parsed)
        case .editing(.nonTableSelection(let selectionRange)):
            return sourceRevealRangesForSelection(selectionRange, parsed: parsed)
        case .editing(.tableSelection(_, let selectionRange)):
            return sourceRevealRangesForSelection(selectionRange, parsed: parsed)
        }
    }

    private func sourceRevealTokenIndices(
        for state: WYSIWYGInteractionState,
        parsed: ParsedDocument
    ) -> Set<Int> {
        let ranges = sourceRevealRanges(for: state, parsed: parsed)
        guard !ranges.isEmpty else { return [] }
        if case .editing(.tableCellEditing) = state {
            return []
        }
        var indices: Set<Int> = []
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  node.isSourceRevealWhenActive,
                  ranges.contains(where: { sourceRange($0, touches: node.range) }) else {
                continue
            }
            indices.insert(tokenIndex)
        }
        return indices
    }

    private func sourcePreviewSuppressedTokenIndices(
        sourceRevealTokenIndices: Set<Int>,
        sourceRevealRanges: [NSRange],
        parsed: ParsedDocument
    ) -> Set<Int> {
        guard !sourceRevealTokenIndices.isEmpty || !sourceRevealRanges.isEmpty else { return [] }
        var suppressed = sourceRevealTokenIndices
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  node.isSourceRevealWhenActive,
                  sourceRevealRanges.contains(where: { sourceRange($0, touches: node.range) }) else {
                continue
            }
            suppressed.insert(tokenIndex)
        }
        return suppressed
    }

    private func sourceRevealRangesForSelection(
        _ selectionRange: NSRange,
        parsed: ParsedDocument
    ) -> [NSRange] {
        guard selectionRange.location != NSNotFound,
              selectionRange.length > 0 else {
            return []
        }
        // Only the block the selection starts in switches to source (blocks that
        // are already revealed stay that way). Revealing every block the selection
        // passes through would rewrite the text under the pointer on each step of
        // a drag.
        let revealedTokenIndices = displayState.map {
            $0.activeTokenIndices.union($0.sourceRevealTokenIndices)
        } ?? []
        let ranges = parsed.markup.descendants(includingSelf: true).compactMap { node -> NSRange? in
            guard node.isSourceRevealWhenActive,
                  sourceRange(selectionRange, touches: node.range) else {
                return nil
            }
            let selectionStartsInNode = selectionRange.location >= node.range.location
                && selectionRange.location < NSMaxRange(node.range)
            let isAlreadyRevealed = node.tokenIndex.map(revealedTokenIndices.contains) ?? false
            guard selectionStartsInNode || isAlreadyRevealed else { return nil }
            return node.contentRange ?? node.range
        }
        return normalizedSourceRevealRanges(ranges, parsed: parsed)
    }

    private func normalizedSourceRevealRanges(
        _ ranges: [NSRange],
        parsed _: ParsedDocument
    ) -> [NSRange] {
        var seen = Set<String>()
        return ranges.compactMap { range -> NSRange? in
            guard range.location != NSNotFound,
                  range.location >= 0,
                  range.length > 0 else {
                return nil
            }
            let key = "\(range.location):\(range.length)"
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return range
        }.sorted { lhs, rhs in
            if lhs.location != rhs.location { return lhs.location < rhs.location }
            return lhs.length < rhs.length
        }
    }

    func forceWYSIWYGInteractionStateForSourceRevealTokens(
        _ tokenIndices: Set<Int>,
        parsed: ParsedDocument,
        reason: WYSIWYGEditingTransitionReason,
        displaySelection: NSRange,
        sourceSelection: NSRange
    ) {
        guard configuration.editingMode == .wysiwyg,
              !tokenIndices.isEmpty else {
            return
        }
        for node in parsed.markup.descendants(includingSelf: true) {
            guard let tokenIndex = node.tokenIndex,
                  tokenIndices.contains(tokenIndex) else {
                continue
            }
            if case .table = node.kind {
                setWYSIWYGInteractionState(
                    .editing(.wholeTableSourceEditing(tableRange: node.range)),
                    reason: reason,
                    displaySelection: displaySelection,
                    sourceSelection: sourceSelection
                )
                return
            }
        }
        if let node = parsed.markup.descendants(includingSelf: true).first(where: { node in
            guard let tokenIndex = node.tokenIndex else { return false }
            return tokenIndices.contains(tokenIndex)
        }) {
            setWYSIWYGInteractionState(
                .editing(.nonTableEditing(targetRange: node.range)),
                reason: reason,
                displaySelection: displaySelection,
                sourceSelection: sourceSelection
            )
        }
    }

    func tableCellRange(
        for context: MarkdownTableEditContext,
        sourceSelection: NSRange,
        sourceText: String,
        parsed: ParsedDocument
    ) -> NSRange? {
        guard let tableToken = parsed.tokens.first(where: { token in
            token.kind == .table && token.range == context.tableRange
        }),
        let structure = MarkdownTokenizer.tableStructure(from: tableToken, in: sourceText) else {
            return nil
        }

        let textLength = (sourceText as NSString).length
        let location = max(0, min(sourceSelection.location, textLength))
        let cells = structure.rows.flatMap(\.cells)
        if sourceSelection.length > 0,
           let cell = cells.first(where: { cell in
               NSIntersectionRange(sourceSelection, cell.contentRange).length > 0
                   || NSIntersectionRange(sourceSelection, cell.range).length > 0
           }) {
            return cell.contentRange
        }
        if let cell = preferredTableCell(
            at: location,
            in: cells,
            context: context,
            matchingContentFirst: true
        ) {
            return cell.contentRange
        }

        if context.selectedRowIndex >= 0,
           context.selectedRowIndex < structure.rows.count {
            let row = structure.rows[context.selectedRowIndex]
            if context.selectedColumnIndex >= 0,
               context.selectedColumnIndex < row.cells.count {
                return row.cells[context.selectedColumnIndex].contentRange
            }
        }

        return structure.rows.flatMap(\.cells).first?.contentRange
    }

    private func nextWYSIWYGInteractionState(
        sourceText: String,
        displaySelection: NSRange,
        sourceSelection: NSRange,
        parsed: ParsedDocument,
        reason: WYSIWYGEditingTransitionReason,
        entryOrigin: SelectionEntryOrigin
    ) -> WYSIWYGInteractionState {
        if reason == .focusLoss || reason == .escape {
            return .viewing
        }

        if let context = MarkdownTableEditingRules.context(in: parsed.document, selectedRange: sourceSelection) {
            if reason == .wholeTableSourceCommand {
                return .editing(.wholeTableSourceEditing(tableRange: context.tableRange))
            }
            if (sourceSelection.length > 0 && reason != .doubleClick)
                || reason == .pointerClick
                || reason == .dragSelection
                || reason == .shiftSelection {
                return .editing(.tableSelection(tableRange: context.tableRange, selectionRange: sourceSelection))
            }
            let cellRange = tableCellRange(
                for: context,
                sourceSelection: sourceSelection,
                sourceText: sourceText,
                parsed: parsed
            ) ?? context.tableRange
            return .editing(.tableCellEditing(tableRange: context.tableRange, cellRange: cellRange))
        }

        if sourceSelection.length > 0,
           reason != .doubleClick {
            return .editing(.nonTableSelection(selectionRange: sourceSelection))
        }

        switch reason {
        case .pointerClick:
            if let node = bestNonTableSourceRevealNode(sourceSelection: sourceSelection, markup: parsed.markup),
               pointerClickKeepsRendered(node),
               !wysiwygInteractionState.referencesWYSIWYGSourceRange(node.range) {
                return .viewing
            }
            if sourceSelectionTouchesVisibleSourceReveal(sourceSelection, parsed: parsed) {
                return .editing(.nonTableEditing(targetRange: bestNonTableTargetRange(
                    sourceSelection: sourceSelection,
                    sourceText: sourceText,
                    markup: parsed.markup,
                    reason: reason
                )))
            }
            if let node = bestNonTableSourceRevealNode(sourceSelection: sourceSelection, markup: parsed.markup),
               !pointerClickKeepsRendered(node) {
                return .editing(.nonTableEditing(targetRange: node.range))
            }
            return .viewing
        case .focusLoss, .escape:
            return .viewing
        case .doubleClick:
            return .editing(.nonTableEditing(targetRange: bestNonTableTargetRange(
                sourceSelection: sourceSelection,
                sourceText: sourceText,
                markup: parsed.markup,
                reason: reason
            )))
        default:
            return .editing(.nonTableEditing(targetRange: bestNonTableTargetRange(
                sourceSelection: sourceSelection,
                sourceText: sourceText,
                markup: parsed.markup,
                reason: reason
            )))
        }
    }

    private func bestWYSIWYGDebugNode(
        sourceSelection: NSRange,
        parsed: ParsedDocument
    ) -> MarkdownMarkupNode? {
        let nodes = parsed.markup.descendants(includingSelf: true)
        if case .editing(.wholeTableSourceEditing(let tableRange)) = wysiwygInteractionState,
           let table = nodes.first(where: { node in
               if case .table = node.kind { return node.range == tableRange }
               return false
           }) {
            return table
        }
        if case .editing(.tableCellEditing(_, let cellRange)) = wysiwygInteractionState,
           let cell = nodes
            .filter({ node in
                if case .tableCell = node.kind { return sourceRange(node.range, touches: cellRange) }
                return false
            })
            .sorted(by: { $0.range.length < $1.range.length })
            .first {
            return cell
        }
        if let context = MarkdownTableEditingRules.context(in: parsed.document, selectedRange: sourceSelection) {
            return nodes.first { node in
                if case .table = node.kind { return node.range == context.tableRange }
                return false
            }
        }
        return nodes
            .filter { node in
                guard node.range.location != NSNotFound else { return false }
                return sourceRange(sourceSelection, touches: node.range)
            }
            .sorted { lhs, rhs in
                if lhs.isSourceRevealWhenActive != rhs.isSourceRevealWhenActive {
                    return lhs.isSourceRevealWhenActive
                }
                return lhs.range.length < rhs.range.length
            }
            .first
    }

    private func bestNonTableTargetRange(
        sourceSelection: NSRange,
        sourceText: String,
        markup: MarkdownMarkupNode,
        reason: WYSIWYGEditingTransitionReason
    ) -> NSRange {
        if let range = bestNonTableSourceRevealNode(
            sourceSelection: sourceSelection,
            markup: markup,
            includeAtomBlocks: reason == .keyboardInput
                || reason == .doubleClick
                || reason == .sourceBlockActivation
                || reason == .explicitCommand
                || reason == .textDidChange
                || reason == .idleFlush
                || reason == .plainTypingFastPath
        )?.range {
            return range
        }

        let nsText = sourceText as NSString
        guard nsText.length > 0 else { return NSRange(location: 0, length: 0) }
        let location = min(max(sourceSelection.location, 0), max(0, nsText.length - 1))
        return nsText.lineRange(for: NSRange(location: location, length: 0))
    }

    private func bestNonTableSourceRevealNode(
        sourceSelection: NSRange,
        markup: MarkdownMarkupNode,
        includeAtomBlocks: Bool = true
    ) -> MarkdownMarkupNode? {
        markup.descendants(includingSelf: true)
            .filter { node in
                guard node.isSourceRevealWhenActive else { return false }
                if case .table = node.kind { return false }
                if !includeAtomBlocks, pointerClickKeepsRendered(node) { return false }
                return sourceRange(sourceSelection, touches: node.range)
            }
            .sorted { $0.range.length < $1.range.length }
            .first
    }

    private func pointerClickKeepsRendered(_ node: MarkdownMarkupNode) -> Bool {
        switch node.kind {
        case .image, .htmlImage, .imageEmbed, .htmlMedia, .codeBlock, .mermaidBlock, .thematicBreak:
            return true
        default:
            return false
        }
    }

    private func sourceSelectionTouchesVisibleSourceReveal(
        _ sourceSelection: NSRange,
        parsed: ParsedDocument
    ) -> Bool {
        guard let currentState = displayState,
              currentState.mode == .wysiwyg else {
            return false
        }
        if currentState.sourceRevealRanges.contains(where: { sourceRange(sourceSelection, touches: $0) }) {
            return true
        }
        let visibleTokens = currentState.sourceRevealTokenIndices
        guard !visibleTokens.isEmpty else { return false }
        return parsed.markup.descendants(includingSelf: true).contains { node in
            guard let tokenIndex = node.tokenIndex,
                  visibleTokens.contains(tokenIndex),
                  node.isSourceRevealWhenActive else {
                return false
            }
            return sourceRange(sourceSelection, touches: node.range)
        }
    }
}

private extension WYSIWYGInteractionState {
    func referencesWYSIWYGSourceRange(_ range: NSRange) -> Bool {
        switch self {
        case .viewing:
            return false
        case .editing(let editState):
            return editState.referencesSourceRange(range)
        }
    }

    func referencesWYSIWYGTable(_ tableRange: NSRange) -> Bool {
        switch self {
        case .viewing:
            return false
        case .editing(let editState):
            return editState.referencesTable(tableRange)
        }
    }
}

private extension WYSIWYGEditState {
    func referencesSourceRange(_ range: NSRange) -> Bool {
        switch self {
        case .nonTableEditing(let targetRange):
            return sourceRange(targetRange, touches: range)
        case .nonTableSelection(let selectionRange):
            return sourceRange(selectionRange, touches: range)
        case .tableCellEditing(_, let cellRange):
            return sourceRange(cellRange, touches: range)
        case .tableSelection(_, let selectionRange):
            return sourceRange(selectionRange, touches: range)
        case .wholeTableSourceEditing(let tableRange):
            return sourceRange(tableRange, touches: range)
        }
    }

    func referencesTable(_ tableRange: NSRange) -> Bool {
        switch self {
        case .tableCellEditing(let range, _),
             .tableSelection(let range, _),
             .wholeTableSourceEditing(let range):
            return range == tableRange
        case .nonTableEditing, .nonTableSelection:
            return false
        }
    }
}

private func sourceRange(_ lhs: NSRange, touches rhs: NSRange) -> Bool {
    guard lhs.location != NSNotFound,
          rhs.location != NSNotFound else {
        return false
    }
    if lhs.length > 0 {
        return NSIntersectionRange(lhs, rhs).length > 0
    }
    return lhs.location >= rhs.location && lhs.location <= NSMaxRange(rhs)
}

private func rangeContains(_ location: Int, _ range: NSRange) -> Bool {
    guard range.location != NSNotFound else { return false }
    return location >= range.location && location <= NSMaxRange(range)
}

private func preferredTableCell(
    at location: Int,
    in cells: [MarkdownTableCell],
    context: MarkdownTableEditContext,
    matchingContentFirst: Bool
) -> MarkdownTableCell? {
    guard !cells.isEmpty else { return nil }
    if matchingContentFirst,
       let contentMatch = bestTableCell(
           at: location,
           in: cells.filter { rangeContains(location, $0.contentRange) },
           context: context
       ) {
        return contentMatch
    }
    if let rangeMatch = bestTableCell(
        at: location,
        in: cells.filter { rangeContains(location, $0.range) },
        context: context
    ) {
        return rangeMatch
    }
    return bestTableCell(at: location, in: cells, context: context)
}

private func bestTableCell(
    at location: Int,
    in cells: [MarkdownTableCell],
    context: MarkdownTableEditContext
) -> MarkdownTableCell? {
    cells.min { lhs, rhs in
        let lhsScore = tableCellSelectionScore(lhs, location: location, context: context)
        let rhsScore = tableCellSelectionScore(rhs, location: location, context: context)
        if lhsScore.distance != rhsScore.distance {
            return lhsScore.distance < rhsScore.distance
        }
        if lhsScore.contextPenalty != rhsScore.contextPenalty {
            return lhsScore.contextPenalty < rhsScore.contextPenalty
        }
        if lhsScore.edgePenalty != rhsScore.edgePenalty {
            return lhsScore.edgePenalty < rhsScore.edgePenalty
        }
        return lhs.range.location < rhs.range.location
    }
}

private func tableCellSelectionScore(
    _ cell: MarkdownTableCell,
    location: Int,
    context: MarkdownTableEditContext
) -> (distance: Int, contextPenalty: Int, edgePenalty: Int) {
    let distance = min(
        tableCellDistance(from: location, to: cell.contentRange),
        tableCellDistance(from: location, to: cell.range)
    )
    let contextPenalty = (cell.rowIndex == context.selectedRowIndex && cell.columnIndex == context.selectedColumnIndex) ? 0 : 1
    let edgePenalty: Int
    if location == cell.contentRange.location || location == NSMaxRange(cell.contentRange) {
        edgePenalty = 0
    } else if location == cell.range.location || location == NSMaxRange(cell.range) {
        edgePenalty = 1
    } else {
        edgePenalty = 2
    }
    return (distance, contextPenalty, edgePenalty)
}

private func tableCellDistance(from location: Int, to range: NSRange) -> Int {
    guard range.location != NSNotFound else { return Int.max }
    if rangeContains(location, range) { return 0 }
    if location < range.location { return range.location - location }
    return location - NSMaxRange(range)
}

private func tableRangeContains(_ range: NSRange, tableRange: NSRange) -> Bool {
    guard range.location != NSNotFound,
          tableRange.location != NSNotFound else {
        return false
    }
    return range.location >= tableRange.location && NSMaxRange(range) <= NSMaxRange(tableRange)
}

private extension NSRange {
    var inchDescription: String {
        "(\(location),\(length))"
    }
}

private extension String {
    var wysiwygDebugFieldValue: String {
        replacingOccurrences(of: " ", with: "")
    }
}
