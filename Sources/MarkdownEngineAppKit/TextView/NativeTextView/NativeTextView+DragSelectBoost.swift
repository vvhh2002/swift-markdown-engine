//
//  NativeTextView+DragSelectBoost.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Mouse-down entry point for the text view, plus the autoscroll-boost timer
//  that keeps drag-selection moving when the cursor sits near a window edge.
//

import AppKit
import MarkdownEngineCore

private struct PointerStaticClickSelectionCorrection {
    let selectionRange: NSRange
    let sourceSelectionRange: NSRange?
    let viewPoint: CGPoint
}

extension NativeTextView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), isHidden == false, alphaValue > 0 else {
            return super.hitTest(point)
        }
        return super.hitTest(point) ?? self
    }

    override func mouseDown(with event: NSEvent) {
        let mouseDownStart = CFAbsoluteTimeGetCurrent()
        let coordinator = delegate as? NativeTextViewCoordinator
        coordinator?.flushPendingPlainTypingBatch(reason: "mouseDown", textView: self)
        coordinator?.selectionEntryOrigin = .pointer
        lastPointerActivationDetail = nil
        directPointerSelectionSession = nil
        isHandlingPointerMouseDown = true
        defer {
            isHandlingPointerMouseDown = false
            (delegate as? NativeTextViewCoordinator)?.pointerMouseDownDidEnd(textView: self)
        }
        let sourcePasteCooldownMS = sourcePastePointerCooldownRemainingMilliseconds()
        if let sourcePasteCooldownMS {
            markdownEditorLogger.debug(
                "Pointer mouseDown source paste cooldown. remainingMS=\(sourcePasteCooldownMS, privacy: .public), skippingHitDiagnostics=true"
            )
        }
        let layoutStart = CFAbsoluteTimeGetCurrent()
        if sourcePasteCooldownMS == nil {
            ensurePointerHitTestingLayout()
        }
        let ensureLayoutMS = (CFAbsoluteTimeGetCurrent() - layoutStart) * 1_000
        let preflightSelection = selectedRange()
        let hitContextStart = CFAbsoluteTimeGetCurrent()
        let pointerHitContext = makePointerTextHitContext(
            event: event,
            includeHitTesting: sourcePasteCooldownMS == nil
        )
        let hitContextMS = (CFAbsoluteTimeGetCurrent() - hitContextStart) * 1_000
        let debugStart = CFAbsoluteTimeGetCurrent()
        let clickDebug = pointerClickDebugSnapshot(
            context: pointerHitContext,
            beforeSelection: preflightSelection
        )
        let debugSnapshotMS = (CFAbsoluteTimeGetCurrent() - debugStart) * 1_000
        let clickScrollOrigin = pointerStaticClickScrollOrigin(for: event)
        let clickStartScreenLocation = clickScrollOrigin.map { _ in NSEvent.mouseLocation }
        let correctionStart = CFAbsoluteTimeGetCurrent()
        let clickSelectionCorrection = sourcePasteCooldownMS == nil
            ? pointerHitContext.flatMap { pointerStaticClickSelectionCorrection(for: event, context: $0) }
            : nil
        let correctionPreflightMS = (CFAbsoluteTimeGetCurrent() - correctionStart) * 1_000
        if clickScrollOrigin != nil {
            suppressAutoRevealOnce = true
            suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        }
        var handlerTimer = PerformancePhaseTimer(phaseThresholdMS: 2)
        func measurePointerHandler(_ name: String, _ handler: () -> Bool) -> Bool {
            handlerTimer.measure(name, handler)
        }
        markdownEditorLogger.debug(
            "Pointer mouseDown preflight. ensureLayoutMS=\(ensureLayoutMS, privacy: .public), hitContextMS=\(hitContextMS, privacy: .public), debugSnapshotMS=\(debugSnapshotMS, privacy: .public), correctionPreflightMS=\(correctionPreflightMS, privacy: .public), cooldownMS=\(sourcePasteCooldownMS ?? 0, privacy: .public), selection=(\(preflightSelection.location, privacy: .public), \(preflightSelection.length, privacy: .public))"
        )
        if let pointerHitContext {
            let chosen = pointerStaticClickInsertionIndex(in: pointerHitContext) ?? NSNotFound
            let tableCellHit = pointerHitContext.renderedTableCellHit.map {
                "column:\($0.column),display:\($0.displayRange.location),\($0.displayRange.length),location:\($0.displayLocation),contentOffset:\($0.contentCharacterOffset)"
            } ?? "none"
            markdownEditorUITestLog(
                "Pointer static click hit-test. chosen=\(chosen), nearestCaret=\(pointerHitContext.nearestCaretIndex), caretHit=\(pointerHitContext.caretHitIndex), fractionHit=\(pointerHitContext.fractionHitIndex), tableCellHit=\(tableCellHit), visibleRange=\(formatDebugRange(pointerHitContext.visibleRange))"
            )
        }

        func logPointerMouseDownComplete(
            outcome: String,
            superMS: Double = 0,
            correctionApplyMS: Double = 0,
            directSelectionMS: Double = 0,
            superFallbackReason: String = "none"
        ) {
            let totalMS = (CFAbsoluteTimeGetCurrent() - mouseDownStart) * 1_000
            let handlerSummary = handlerTimer.phaseSummary()
            let stateDebug = coordinator.map {
                "interactionState=\($0.wysiwygInteractionState.description), editState=\($0.wysiwygInteractionState.editStateDescription), transitionReason=\($0.lastWYSIWYGTransitionReason?.rawValue ?? "none"), selectionEntryOrigin=\($0.selectionEntryOrigin.rawValue), sourceRevealRangesCount=\($0.displayState?.sourceRevealRanges.count ?? 0), sourcePreviewSuppressedTokens=\($0.displayState?.sourcePreviewSuppressedTokenIndices.count ?? 0)"
            } ?? "interactionState=unknown, editState=unknown, transitionReason=none, selectionEntryOrigin=unknown, sourceRevealRangesCount=0, sourcePreviewSuppressedTokens=0"
            let message = "Pointer mouseDown complete. outcome=\(outcome), totalMS=\(totalMS), ensureLayoutMS=\(ensureLayoutMS), hitContextMS=\(hitContextMS), debugSnapshotMS=\(debugSnapshotMS), correctionPreflightMS=\(correctionPreflightMS), superMS=\(superMS), correctionApplyMS=\(correctionApplyMS), directSelectionMS=\(directSelectionMS), cooldownMS=\(sourcePasteCooldownMS ?? 0), superFallbackReason=\(superFallbackReason), handlers=\(handlerSummary), \(stateDebug)"
            markdownEditorLogger.debug("\(message, privacy: .public)")
            markdownEditorUITestLog(message)
        }

        func finishPointerClickScrollPreservation(armMomentumSuppression: Bool = true) {
            guard clickScrollOrigin != nil else { return }
            suppressAutoRevealOnce = false
            restorePointerStaticClickScrollPosition(
                to: clickScrollOrigin,
                startScreenLocation: clickStartScreenLocation,
                armMomentumSuppression: armMomentumSuppression
            )
        }

        if measurePointerHandler("taskCheckbox", { toggleTaskCheckboxIfHit(event: event) ?? false }) {
            finishPointerClickScrollPreservation()
            logPointerMouseDownComplete(outcome: "taskCheckbox")
            publishPointerClickDebug(clickDebug, outcome: "taskCheckbox")
            return
        }
        let sourceRevealClickContext: SourceRevealClickContext? = handlerTimer.measure("sourceRevealContext") {
            sourcePasteCooldownMS == nil
                ? pointerHitContext.flatMap { makeSourceRevealClickContext(from: $0) }
                : nil
        }
        if let sourceRevealClickContext,
           measurePointerHandler("inlineSourceStart", {
               activateWYSIWYGInlineSourceStartIfHit(event: event, context: sourceRevealClickContext)
           }) {
            logPointerMouseDownComplete(outcome: "inlineSourceStart")
            publishPointerClickDebug(clickDebug, outcome: "inlineSourceStart")
            return
        }
        if measurePointerHandler("trailingBlank", { consumeWYSIWYGTrailingBlankClickIfHit(event: event) }) {
            finishPointerClickScrollPreservation(armMomentumSuppression: false)
            logPointerMouseDownComplete(outcome: "trailingBlank")
            publishPointerClickDebug(clickDebug, outcome: "trailingBlank")
            return
        }
        if let pointerHitContext,
           measurePointerHandler("renderedTable", {
               activateRenderedTablePointerSelectionIfHit(
                   event: event,
                   context: pointerHitContext,
                   sourcePasteCooldownMS: sourcePasteCooldownMS,
                   clickScrollOrigin: clickScrollOrigin,
                   clickStartScreenLocation: clickStartScreenLocation
               )
           }) {
            finishPointerClickScrollPreservation()
            logPointerMouseDownComplete(outcome: "renderedTableSelection")
            publishPointerClickDebug(clickDebug, outcome: "renderedTableSelection")
            return
        }
        if measurePointerHandler("invisibleText", { consumeWYSIWYGInvisibleTextClickIfHit(event: event) }) {
            finishPointerClickScrollPreservation(armMomentumSuppression: false)
            logPointerMouseDownComplete(outcome: "invisibleText")
            publishPointerClickDebug(clickDebug, outcome: "invisibleText")
            return
        }
        if let sourceRevealClickContext,
           measurePointerHandler("sourceBlock", {
               activateWYSIWYGCodeBlockIfHit(event: event, context: sourceRevealClickContext)
           }) {
            logPointerMouseDownComplete(outcome: "sourceBlock")
            publishPointerClickDebug(clickDebug, outcome: "sourceBlock")
            return
        }
        if measurePointerHandler("paragraphSpacing", { remapClickInParagraphSpacing(event: event) }) {
            finishPointerClickScrollPreservation(armMomentumSuppression: false)
            logPointerMouseDownComplete(outcome: "paragraphSpacingRemap")
            publishPointerClickDebug(clickDebug, outcome: "paragraphSpacingRemap")
            return
        }
        if let pointerHitContext {
            if event.clickCount == 2,
               sourcePasteCooldownMS == nil,
               let displayLocation = pointerStaticClickInsertionIndex(in: pointerHitContext),
               measurePointerHandler("doubleClick", {
                   coordinator?.activateWYSIWYGDoubleClickEditing(
                       atDisplayLocation: displayLocation,
                       in: self
                   ) ?? false
               }) {
                finishPointerClickScrollPreservation()
                logPointerMouseDownComplete(outcome: "doubleClick")
                publishPointerClickDebug(clickDebug, outcome: "doubleClick")
                return
            }
            let directStart = CFAbsoluteTimeGetCurrent()
            if let directOutcome = performDirectPointerSelectionIfEligible(
                event: event,
                context: pointerHitContext,
                sourcePasteCooldownMS: sourcePasteCooldownMS,
                clickScrollOrigin: clickScrollOrigin,
                clickStartScreenLocation: clickStartScreenLocation
            ) {
                let directSelectionMS = (CFAbsoluteTimeGetCurrent() - directStart) * 1_000
                finishPointerClickScrollPreservation()
                logPointerMouseDownComplete(
                    outcome: directOutcome,
                    directSelectionMS: directSelectionMS
                )
                publishPointerClickDebug(clickDebug, outcome: directOutcome)
                return
            }
        }
        dragStartMouseScreenLoc = NSEvent.mouseLocation
        let boostTimer = Timer(timeInterval: 1.0 / configuration.dragSelection.ticksPerSecond, repeats: true) { [weak self] _ in
            self?.performDragBoostTick()
        }
        RunLoop.current.add(boostTimer, forMode: .common)
        defer {
            boostTimer.invalidate()
            dragStartMouseScreenLoc = nil
            finishPointerClickScrollPreservation()
        }

        let superStart = CFAbsoluteTimeGetCurrent()
        let correctionMutationRevision = pointerMouseDownMutationRevision
        super.mouseDown(with: event)
        let superMS = (CFAbsoluteTimeGetCurrent() - superStart) * 1_000
        let correctionApplyStart = CFAbsoluteTimeGetCurrent()
        let correctedSelection = applyPointerStaticClickSelectionCorrection(
            clickSelectionCorrection,
            startScreenLocation: clickStartScreenLocation,
            mutationRevision: correctionMutationRevision
        )
        let correctionApplyMS = (CFAbsoluteTimeGetCurrent() - correctionApplyStart) * 1_000
        let outcome = correctedSelection ? "superCorrected" : "super"
        logPointerMouseDownComplete(
            outcome: outcome,
            superMS: superMS,
            correctionApplyMS: correctionApplyMS,
            superFallbackReason: pointerHitContext.map { directPointerSelectionFallbackReason(
                event: event,
                context: $0,
                sourcePasteCooldownMS: sourcePasteCooldownMS
            ) } ?? "missingHitContext"
        )
        publishPointerClickDebug(clickDebug, outcome: outcome)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session = directPointerSelectionSession else {
            super.mouseDragged(with: event)
            return
        }
        let dragStart = CFAbsoluteTimeGetCurrent()
        if shouldForwardDirectPointerEventToInputContext(event),
           inputContext?.handleEvent(event) == true {
            return
        }
        guard directPointerMovementSinceStart(event: event, session: session) > configuration.dragSelection.movementThreshold,
              let context = makePointerTextHitContext(event: event),
              let selection = directPointerDragSelection(from: session, to: context) else {
            return
        }
        let beforeSelection = selectedRange()
        guard beforeSelection.location != selection.location || beforeSelection.length != selection.length else {
            return
        }
        (delegate as? NativeTextViewCoordinator)?.selectionEntryOrigin = .pointer
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        setSelectedRangeIfNeeded(selection)
        directPointerSelectionSession?.lastSelection = selection
        lastPointerMouseDownPathDecision = .directDragSelection
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - dragStart) * 1_000
        if elapsedMS > 20 {
            markdownEditorLogger.debug(
                "Pointer direct drag selection slow. directDragSelectionMS=\(elapsedMS, privacy: .public), anchor=\(session.anchorLocation, privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public))"
            )
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard directPointerSelectionSession != nil else {
            super.mouseUp(with: event)
            return
        }
        if shouldForwardDirectPointerEventToInputContext(event) {
            _ = inputContext?.handleEvent(event)
        }
        directPointerSelectionSession = nil
    }

    func performDirectPointerSelectionIfEligible(
        event: NSEvent,
        context: PointerTextHitContext,
        sourcePasteCooldownMS: Double?,
        clickScrollOrigin: NSPoint?,
        clickStartScreenLocation: NSPoint?
    ) -> String? {
        let fallbackReason = directPointerSelectionFallbackReason(
            event: event,
            context: context,
            sourcePasteCooldownMS: sourcePasteCooldownMS
        )
        guard fallbackReason == "eligible" else {
            lastPointerMouseDownPathDecision = .superFallback(reason: fallbackReason)
            return nil
        }
        if shouldForwardDirectPointerEventToInputContext(event),
           inputContext?.handleEvent(event) == true {
            directPointerSelectionSession = nil
            lastPointerMouseDownPathDecision = .specialHandler(outcome: "inputContext")
            return "inputContext"
        }
        guard let targetRange = directPointerSelectionRange(in: context) else {
            lastPointerMouseDownPathDecision = .superFallback(reason: "invalidTarget")
            return nil
        }

        if shouldForwardDirectPointerEventToInputContext(event) {
            window?.makeFirstResponder(self)
        }
        (delegate as? NativeTextViewCoordinator)?.selectionEntryOrigin = .pointer
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        let beforeSelection = selectedRange()
        installRenderedTablePointerSourceSelectionOverride(from: context, displaySelection: targetRange)
        let result = setSelectedRangeIfNeeded(targetRange)
        markdownEditorUITestLog(
            "WYSIWYG pointer selection fast path. displaySelection=(\(targetRange.location), \(targetRange.length)), before=(\(beforeSelection.location), \(beforeSelection.length))"
        )
        if result == .applied {
            refreshInsertionPointAfterPointerSelectionCorrection(
                from: beforeSelection,
                to: targetRange
            )
        }
        if context.renderedTableHit != nil || displaySelectionTouchesRenderedTable(targetRange) {
            (delegate as? NativeTextViewCoordinator)?.applyRenderedTablePointerSelection(
                textView: self,
                displaySelection: targetRange,
                sourceSelection: context.renderedTableCellHit.flatMap(renderedTableSourceSelection(from:))
            )
        }
        directPointerSelectionSession = DirectPointerSelectionSession(
            anchorLocation: targetRange.location,
            startWindowPoint: event.locationInWindow,
            startScreenLocation: clickStartScreenLocation ?? NSEvent.mouseLocation,
            scrollOrigin: clickScrollOrigin,
            lastSelection: targetRange
        )
        lastPointerMouseDownPathDecision = .directSelection
        return "directSelection"
    }

    func directPointerSelectionFallbackReason(
        event: NSEvent,
        context: PointerTextHitContext,
        sourcePasteCooldownMS: Double?
    ) -> String {
        if sourcePasteCooldownMS != nil { return "sourcePasteCooldown" }
        if configuration.editingMode != .wysiwyg { return "notWYSIWYG" }
        if event.clickCount != 1 { return "multiClick" }
        if !event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
            return "modifiedClick"
        }
        if hasMarkedText() { return "hasMarkedText" }
        guard context.chosenDisplayIndex != NSNotFound else { return "invalidHitIndex" }
        let index = min(max(0, context.chosenDisplayIndex), context.displayLength)
        if shouldDeferPointerStaticClickSelectionCorrection(at: index) {
            return "interactiveAttribute"
        }
        return "eligible"
    }

    private func directPointerSelectionRange(in context: PointerTextHitContext) -> NSRange? {
        guard let layoutBridge,
              let index = pointerStaticClickInsertionIndex(in: context) else {
            return nil
        }
        return layoutBridge.clampedDisplayRange(NSRange(location: index, length: 0))
    }

    private func renderedTableSourceSelection(from hit: RenderedTablePointerCellHit) -> NSRange? {
        if let sourceLocation = hit.sourceLocation {
            return NSRange(location: sourceLocation, length: 0)
        }
        if let sourceRange = hit.sourceRange {
            return NSRange(location: sourceRange.location, length: 0)
        }
        return nil
    }

    private func activateRenderedTablePointerSelectionIfHit(
        event: NSEvent,
        context: PointerTextHitContext,
        sourcePasteCooldownMS: Double?,
        clickScrollOrigin: NSPoint?,
        clickStartScreenLocation: NSPoint?
    ) -> Bool {
        guard sourcePasteCooldownMS == nil,
              configuration.editingMode == .wysiwyg,
              event.clickCount == 1,
              event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
              !hasMarkedText(),
              let tableHit = context.renderedTableHit,
              let coordinator = delegate as? NativeTextViewCoordinator else {
            return false
        }
        if shouldForwardDirectPointerEventToInputContext(event),
           inputContext?.handleEvent(event) == true {
            directPointerSelectionSession = nil
            lastPointerMouseDownPathDecision = .specialHandler(outcome: "inputContext")
            return true
        }

        window?.makeFirstResponder(self)
        coordinator.selectionEntryOrigin = .pointer
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)

        let displayLocation = tableHit.cellHit?.displayLocation
            ?? tableHit.displayRange.location
        let displaySelection = layoutBridge?.clampedDisplayRange(NSRange(location: displayLocation, length: 0))
            ?? NSRange(location: min(max(0, displayLocation), (string as NSString).length), length: 0)
        let sourceSelection = tableHit.cellHit.flatMap(renderedTableSourceSelection(from:))
            ?? tableHit.sourceRange.map { NSRange(location: $0.location, length: 0) }
        let beforeSelection = selectedRange()
        installRenderedTablePointerSourceSelectionOverride(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection
        )
        let result = setSelectedRangeIfNeeded(displaySelection)
        if result == .applied {
            refreshInsertionPointAfterPointerSelectionCorrection(
                from: beforeSelection,
                to: displaySelection
            )
        }
        coordinator.applyRenderedTablePointerSelection(
            textView: self,
            displaySelection: displaySelection,
            sourceSelection: sourceSelection
        )
        directPointerSelectionSession = DirectPointerSelectionSession(
            anchorLocation: displaySelection.location,
            startWindowPoint: event.locationInWindow,
            startScreenLocation: clickStartScreenLocation ?? NSEvent.mouseLocation,
            scrollOrigin: clickScrollOrigin,
            lastSelection: displaySelection
        )
        lastPointerMouseDownPathDecision = .specialHandler(outcome: "renderedTableSelection")
        markdownEditorUITestLog(
            "Rendered table pointer selection consumed. displaySelection=(\(displaySelection.location), \(displaySelection.length)), sourceSelection=\(sourceSelection.map { "\($0.location),\($0.length)" } ?? "nil"), tableDisplayRange=\(tableHit.displayRange.location),\(tableHit.displayRange.length), tableRect=\(formatDebugRect(tableHit.tableRect))"
        )
        return true
    }

    private func displaySelectionTouchesRenderedTable(_ selection: NSRange) -> Bool {
        guard configuration.editingMode == .wysiwyg,
              let textStorage,
              textStorage.length > 0,
              selection.location != NSNotFound else {
            return false
        }
        let location = min(max(0, selection.location), textStorage.length - 1)
        let probeRange: NSRange
        if selection.length > 0 {
            probeRange = NSIntersectionRange(
                selection,
                NSRange(location: 0, length: textStorage.length)
            )
        } else {
            probeRange = NSRange(location: location, length: 1)
        }
        guard probeRange.length > 0 else { return false }
        var found = false
        textStorage.enumerateAttribute(.markdownRenderedTableLayoutID, in: probeRange, options: []) { value, _, stop in
            guard value != nil else { return }
            found = true
            stop.pointee = true
        }
        return found
    }

    private func directPointerMovementSinceStart(
        event: NSEvent,
        session: DirectPointerSelectionSession
    ) -> CGFloat {
        max(
            pointerMovementSince(session.startScreenLocation),
            max(
                abs(event.locationInWindow.x - session.startWindowPoint.x),
                abs(event.locationInWindow.y - session.startWindowPoint.y)
            )
        )
    }

    private func directPointerDragSelection(
        from session: DirectPointerSelectionSession,
        to context: PointerTextHitContext
    ) -> NSRange? {
        guard let layoutBridge,
              let currentIndex = pointerStaticClickInsertionIndex(in: context) else {
            return nil
        }
        let anchor = min(max(0, session.anchorLocation), context.displayLength)
        let current = min(max(0, currentIndex), context.displayLength)
        let location = min(anchor, current)
        let length = abs(current - anchor)
        return layoutBridge.clampedDisplayRange(NSRange(location: location, length: length))
    }

    private func shouldForwardDirectPointerEventToInputContext(_ event: NSEvent) -> Bool {
        guard event.eventNumber > 0 else { return false }
        guard event.cgEvent != nil else { return false }
        guard let eventWindow = event.window else { return false }
        return eventWindow === window
    }

    private func pointerClickDebugSnapshot(
        context: PointerTextHitContext?,
        beforeSelection: NSRange
    ) -> String {
        guard let context else {
            return "Pointer click: hitContext=nil beforeSelection=\(beforeSelection.location),\(beforeSelection.length)"
        }
        let tableHit = context.renderedTableCellHit.map {
            let sourceRange = $0.sourceRange.map { "\($0.location),\($0.length)" } ?? "none"
            let sourceLocation = $0.sourceLocation.map(String.init) ?? "none"
            return "tableCellHit=column:\($0.column),display:\($0.displayRange.location),\($0.displayRange.length),location:\($0.displayLocation),source:\(sourceRange),sourceLocation:\(sourceLocation),contentOffset:\($0.contentCharacterOffset),frame:\(formatDebugRect($0.frameRect)),content:\(formatDebugRect($0.contentRect))"
        } ?? "tableCellHit=none"
        return "Pointer click: window=\(formatDebugPoint(context.windowPoint)) local=\(formatDebugPoint(context.localPoint)) clip=\(context.clipPoint.map(formatDebugPoint) ?? "nil") viewport=\(context.viewportPoint.map(formatDebugPoint) ?? "nil") content=\(formatDebugPoint(context.containerPoint)) viewportContent=\(context.viewportContentPoint.map(formatDebugPoint) ?? "nil") scroll=\(formatDebugPoint(context.scrollOffset)) contentHitIndex=\(context.fractionHitIndex) contentCaretIndex=\(context.caretHitIndex) nearestCaretIndex=\(context.nearestCaretIndex) contentFraction=\(formatDebugNumber(context.fraction)) viewportHitIndex=\(context.viewportFractionHitIndex) viewportCaretIndex=\(context.viewportCaretHitIndex) viewportFraction=\(formatDebugNumber(context.viewportFraction)) \(tableHit) beforeSelection=\(beforeSelection.location),\(beforeSelection.length)"
    }

    private func sourcePastePointerCooldownRemainingMilliseconds(now: Date = Date()) -> Double? {
        guard let deadline = suppressPointerStaticClickCorrectionUntil else {
            return nil
        }
        let remaining = deadline.timeIntervalSince(now)
        guard remaining > 0 else {
            suppressPointerStaticClickCorrectionUntil = nil
            return nil
        }
        return remaining * 1_000
    }

    func ensurePointerHitTestingLayout() {
        guard let layoutBridge else {
            textLayoutManager?.textViewportLayoutController.layoutViewport()
            return
        }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        if let visibleRange = layoutBridge.visibleCharacterRange(in: visibleRect) {
            let safeRange = NSIntersectionRange(visibleRange, fullRange)
            if safeRange.length > 0 {
                layoutBridge.ensureLayout(for: safeRange)
                return
            }
        }
        textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    func pointerContentPoint(forWindowPoint windowPoint: NSPoint) -> CGPoint {
        convert(windowPoint, from: nil)
    }

    func pointerStaticClickInsertionIndex(in context: PointerTextHitContext) -> Int? {
        let index = context.chosenDisplayIndex
        guard index != NSNotFound else { return nil }
        return min(max(0, index), context.displayLength)
    }

    func pointerStaticClickInsertionIndex(forWindowPoint windowPoint: NSPoint) -> Int? {
        guard let context = makePointerTextHitContext(windowPoint: windowPoint) else {
            return nil
        }
        return pointerStaticClickInsertionIndex(in: context)
    }

    private func pointerStaticClickSelectionCorrection(
        for event: NSEvent,
        context: PointerTextHitContext
    ) -> PointerStaticClickSelectionCorrection? {
        if let remainingMS = sourcePastePointerCooldownRemainingMilliseconds() {
            markdownEditorLogger.debug(
                "Pointer static click correction skipped. reason=sourcePasteCooldown, remainingMS=\(remainingMS, privacy: .public)"
            )
            return nil
        }
        let disallowedModifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
        guard event.clickCount == 1,
              disallowedModifiers.isEmpty,
              !hasMarkedText(),
              let index = pointerStaticClickInsertionIndex(in: context),
              !shouldDeferPointerStaticClickSelectionCorrection(at: index) else {
            return nil
        }
        return PointerStaticClickSelectionCorrection(
            selectionRange: NSRange(location: index, length: 0),
            sourceSelectionRange: context.renderedTableCellHit?.sourceLocation.map {
                NSRange(location: $0, length: 0)
            },
            viewPoint: context.localPoint
        )
    }

    private func applyPointerStaticClickSelectionCorrection(
        _ correction: PointerStaticClickSelectionCorrection?,
        startScreenLocation: NSPoint?,
        mutationRevision: Int
    ) -> Bool {
        guard let correction,
              !hasMarkedText() else {
            return false
        }
        guard pointerMouseDownMutationRevision == mutationRevision else {
            markdownEditorLogger.debug(
                "Pointer static click correction skipped. reason=displayMutationDuringMouseDown, target=\(correction.selectionRange.location, privacy: .public), revisionBefore=\(mutationRevision, privacy: .public), revisionAfter=\(self.pointerMouseDownMutationRevision, privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public))"
            )
            return false
        }
        if let startScreenLocation,
           pointerMovementSince(startScreenLocation) > configuration.dragSelection.movementThreshold {
            return false
        }
        let currentRange = selectedRange()
        guard currentRange.length == 0,
              currentRange.location != correction.selectionRange.location else {
            return false
        }
        if shouldKeepAppKitPointerSelection(currentRange, insteadOf: correction) {
            return false
        }
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        installRenderedTablePointerSourceSelectionOverride(
            displaySelection: correction.selectionRange,
            sourceSelection: correction.sourceSelectionRange
        )
        setSelectedRangeIfNeeded(correction.selectionRange)
        refreshInsertionPointAfterPointerSelectionCorrection(
            from: currentRange,
            to: correction.selectionRange
        )
        markdownEditorLogger.debug(
            "Pointer static click selection corrected. from=\(currentRange.location, privacy: .public), to=\(correction.selectionRange.location, privacy: .public)"
        )
        return true
    }

    private func shouldKeepAppKitPointerSelection(
        _ currentRange: NSRange,
        insteadOf correction: PointerStaticClickSelectionCorrection
    ) -> Bool {
        let indexDelta = abs(currentRange.location - correction.selectionRange.location)
        // This correction is only for TextKit's small collapsed-caret off-by-one cases.
        // Source-reveal geometry can make caret rects and hit indices disagree by whole blocks.
        let correctionLimit = 2
        guard indexDelta <= correctionLimit else {
            markdownEditorLogger.debug(
                "Pointer static click correction skipped. reason=indexDeltaTooLarge, selected=(\(currentRange.location, privacy: .public), \(currentRange.length, privacy: .public)), target=(\(correction.selectionRange.location, privacy: .public), \(correction.selectionRange.length, privacy: .public)), delta=\(indexDelta, privacy: .public), limit=\(correctionLimit, privacy: .public), click=\(self.formatDebugPoint(correction.viewPoint), privacy: .public)"
            )
            markdownEditorUITestLog(
                "Pointer static click correction skipped. reason=indexDeltaTooLarge, selected=(\(currentRange.location), \(currentRange.length)), target=(\(correction.selectionRange.location), \(correction.selectionRange.length)), delta=\(indexDelta), limit=\(correctionLimit), click=\(formatDebugPoint(correction.viewPoint))"
            )
            return true
        }

        return false
    }

    private func installRenderedTablePointerSourceSelectionOverride(
        from context: PointerTextHitContext,
        displaySelection: NSRange
    ) {
        let sourceSelection = context.renderedTableCellHit?.sourceLocation.map {
            NSRange(location: $0, length: 0)
        }
        installRenderedTablePointerSourceSelectionOverride(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection
        )
    }

    private func installRenderedTablePointerSourceSelectionOverride(
        displaySelection: NSRange,
        sourceSelection: NSRange?
    ) {
        guard displaySelection.length == 0,
              let sourceSelection,
              let coordinator = delegate as? NativeTextViewCoordinator else {
            (delegate as? NativeTextViewCoordinator)?.pendingRenderedTablePointerSourceSelection = nil
            return
        }
        coordinator.pendingRenderedTablePointerSourceSelection = NativeTextViewCoordinator.RenderedTablePointerSourceSelection(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            createdAt: Date()
        )
        markdownEditorUITestLog(
            "Rendered table pointer source selection override. displaySelection=(\(displaySelection.location), \(displaySelection.length)), sourceSelection=(\(sourceSelection.location), \(sourceSelection.length))"
        )
    }

    private func shouldDeferPointerStaticClickSelectionCorrection(at index: Int) -> Bool {
        guard let textStorage,
              textStorage.length > 0 else {
            return false
        }
        let attributeIndex = min(max(0, index), textStorage.length - 1)
        if textStorage.attribute(.link, at: attributeIndex, effectiveRange: nil) != nil {
            return true
        }
        if textStorage.attribute(.attachment, at: attributeIndex, effectiveRange: nil) != nil {
            return true
        }
        return false
    }

    func pointerStaticClickScrollOrigin(for event: NSEvent) -> NSPoint? {
        guard event.clickCount == 1,
              !event.modifierFlags.contains(.shift),
              let scrollView = enclosingScrollView else {
            return nil
        }
        return scrollView.contentView.bounds.origin
    }

    func restorePointerStaticClickScrollPosition(
        to origin: NSPoint?,
        startScreenLocation: NSPoint?,
        armMomentumSuppression: Bool = true
    ) {
        guard let origin,
              let startScreenLocation,
              let scrollView = enclosingScrollView,
              pointerMovementSince(startScreenLocation) <= configuration.dragSelection.movementThreshold else {
            return
        }
        let restoreIssuedAt = Date()
        if armMomentumSuppression {
            beginPostClickMomentumScrollSuppression(
                origin: origin,
                duration: 0.9,
                reason: "staticClick"
            )
        }
        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        for delay in [0, 16, 50, 120] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView,
                      !self.didReceiveScrollWheel(since: restoreIssuedAt),
                      self.pointerMovementSince(startScreenLocation) <= self.configuration.dragSelection.movementThreshold else {
                    return
                }
                self.restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
            }
        }
    }

    func preservePointerScrollDuringMutation<T>(
        reason: String,
        anchorBeforeRange: NSRange? = nil,
        anchorAfterRange: (() -> NSRange?)? = nil,
        maxAnchorDelta: CGFloat? = nil,
        flushLayoutAfterRestore: Bool = true,
        _ mutation: () -> T
    ) -> T {
        guard isHandlingPointerMouseDown,
              let scrollView = enclosingScrollView else {
            return mutation()
        }

        let origin = scrollView.contentView.bounds.origin
        let beforeAnchorRect = anchorBeforeRange.flatMap {
            viewRect(forCharacterRange: $0, using: layoutBridge)
        }
        let initialLockDeadline = Date().addingTimeInterval(0.35)
        pointerMouseDownMutationRevision &+= 1
        let initialOrigin = clampedPointerScrollOrigin(origin, in: scrollView)
        pointerScrollLockOrigin = initialOrigin
        pointerScrollLockUntil = initialLockDeadline
        beginPostClickMomentumScrollSuppression(
            origin: initialOrigin,
            duration: 1.0,
            reason: reason
        )
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = initialLockDeadline
        markdownEditorLogger.debug(
            "Pointer mutation scroll lock begin. reason=\(reason, privacy: .public), revision=\(self.pointerMouseDownMutationRevision, privacy: .public), origin=\(self.formatDebugPoint(origin), privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), textLength=\((self.string as NSString).length, privacy: .public)"
        )
        markdownEditorLogger.debug(
            "Pointer layout snapshot. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).beforeMutation", ranges: anchorBeforeRange.map { [("anchorBefore", $0)] } ?? []), privacy: .public)"
        )
        let result = mutation()
        let afterAnchorRange = anchorAfterRange?()
        if afterAnchorRange != nil {
            markdownEditorLogger.debug(
                "Pointer layout snapshot. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).afterMutationBeforeAnchorFlush", ranges: afterAnchorRange.map { [("anchorAfter", $0)] } ?? []), privacy: .public)"
            )
            flushPointerMutationVisibleLayout(reason: "\(reason).anchorPreflight", in: scrollView)
            restorePointerStaticClickScrollPosition(to: initialOrigin, in: scrollView)
        }
        markdownEditorLogger.debug(
            "Pointer layout snapshot. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).afterMutationBeforeRestore", ranges: afterAnchorRange.map { [("anchorAfter", $0)] } ?? []), privacy: .public)"
        )
        let lockDeadline = Date().addingTimeInterval(0.35)
        var lockOrigin = initialOrigin
        let afterAnchorRect = afterAnchorRange.flatMap {
            viewRect(forCharacterRange: $0, using: layoutBridge)
        }
        if let beforeAnchorRect,
           let afterAnchorRect {
            let deltaY = afterAnchorRect.minY - beforeAnchorRect.minY
            let maxPlausibleDelta = maxAnchorDelta ?? max(scrollView.contentView.bounds.height * 0.5, 160)
            let anchorDeltaIsPlausible = deltaY.isFinite
                && abs(deltaY) > 0.5
                && abs(deltaY) <= maxPlausibleDelta
            let proposedLockY = lockOrigin.y + deltaY
            let topAnchorSuppressed = anchorDeltaIsPlausible
                && shouldSuppressTopEdgePointerAnchorCorrection(
                    initialOrigin: initialOrigin,
                    proposedY: proposedLockY,
                    in: scrollView
                )
            if anchorDeltaIsPlausible,
               !topAnchorSuppressed {
                lockOrigin.y = proposedLockY
            } else if topAnchorSuppressed {
                markdownEditorLogger.debug(
                    "Pointer mutation top-edge anchor suppressed. reason=\(reason, privacy: .public), initial=\(self.formatDebugPoint(initialOrigin), privacy: .public), proposedY=\(proposedLockY, privacy: .public), deltaY=\(deltaY, privacy: .public)"
                )
            }
            markdownEditorLogger.debug(
                "Pointer mutation scroll anchor range. reason=\(reason, privacy: .public), beforeRange=(\(anchorBeforeRange?.location ?? NSNotFound, privacy: .public), \(anchorBeforeRange?.length ?? 0, privacy: .public)), afterRange=(\(afterAnchorRange?.location ?? NSNotFound, privacy: .public), \(afterAnchorRange?.length ?? 0, privacy: .public)), beforeRect=\(self.formatDebugRect(beforeAnchorRect), privacy: .public), afterRect=\(self.formatDebugRect(afterAnchorRect), privacy: .public), deltaY=\(deltaY, privacy: .public), maxDelta=\(maxPlausibleDelta, privacy: .public), applied=\(anchorDeltaIsPlausible && !topAnchorSuppressed, privacy: .public), topSuppressed=\(topAnchorSuppressed, privacy: .public), adjustedOrigin=\(self.formatDebugPoint(lockOrigin), privacy: .public)"
            )
        }
        let unclampedLockOrigin = lockOrigin
        lockOrigin = clampedPointerScrollOrigin(lockOrigin, in: scrollView)
        if !isSameScrollOrigin(unclampedLockOrigin, lockOrigin) {
            markdownEditorLogger.debug(
                "Pointer mutation scroll origin clamped. reason=\(reason, privacy: .public), before=\(self.formatDebugPoint(unclampedLockOrigin), privacy: .public), after=\(self.formatDebugPoint(lockOrigin), privacy: .public)"
            )
        }
        pointerScrollLockOrigin = lockOrigin
        pointerScrollLockUntil = lockDeadline
        beginPostClickMomentumScrollSuppression(
            origin: lockOrigin,
            duration: 1.0,
            reason: reason
        )
        suppressAutoRevealUntil = lockDeadline
        let afterMutation = scrollView.contentView.bounds.origin
        markdownEditorLogger.debug(
            "Pointer mutation scroll anchor. reason=\(reason, privacy: .public), before=\(self.formatDebugPoint(origin), privacy: .public), target=\(self.formatDebugPoint(lockOrigin), privacy: .public), afterMutation=\(self.formatDebugPoint(afterMutation), privacy: .public)"
        )
        restorePointerStaticClickScrollPosition(to: lockOrigin, in: scrollView)
        if flushLayoutAfterRestore {
            flushPointerMutationVisibleLayout(reason: reason, in: scrollView)
            restorePointerStaticClickScrollPosition(to: lockOrigin, in: scrollView)
        } else {
            markdownEditorLogger.debug(
                "Pointer mutation visible layout flush deferred. reason=\(reason, privacy: .public), target=\(self.formatDebugPoint(lockOrigin), privacy: .public)"
            )
        }
        for delay in [0, 16, 50, 120, 220] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView else {
                    return
                }
                let current = scrollView.contentView.bounds.origin
                guard let activeOrigin = self.activePointerScrollLockOrigin,
                      self.isSameScrollOrigin(activeOrigin, lockOrigin) else {
                    markdownEditorLogger.debug(
                        "Pointer mutation scroll lock skipped. reason=\(reason, privacy: .public), delayMS=\(delay, privacy: .public), current=\(self.formatDebugPoint(current), privacy: .public), target=\(self.formatDebugPoint(lockOrigin), privacy: .public), activeOrigin=\(self.activePointerScrollLockOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public)"
                    )
                    return
                }
                markdownEditorLogger.debug(
                    "Pointer mutation scroll lock tick. reason=\(reason, privacy: .public), delayMS=\(delay, privacy: .public), current=\(self.formatDebugPoint(current), privacy: .public), target=\(self.formatDebugPoint(lockOrigin), privacy: .public)"
                )
                self.restorePointerStaticClickScrollPosition(to: lockOrigin, in: scrollView)
                if flushLayoutAfterRestore && (delay == 0 || delay == 16) {
                    self.flushPointerMutationVisibleLayout(reason: "\(reason)-tick-\(delay)", in: scrollView)
                    self.restorePointerStaticClickScrollPosition(to: lockOrigin, in: scrollView)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(260)) { [weak self] in
            guard let self,
                  self.pointerScrollLockUntil == lockDeadline else {
                return
            }
            markdownEditorLogger.debug(
                "Pointer mutation scroll lock end. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(lockOrigin), privacy: .public), current=\(self.enclosingScrollView.map { self.formatDebugPoint($0.contentView.bounds.origin) } ?? "nil", privacy: .public)"
            )
            self.pointerScrollLockOrigin = nil
            self.pointerScrollLockUntil = nil
        }
        return result
    }

    func restorePostClickSuppressedBoundsChangeIfNeeded(currentEvent event: NSEvent?) -> Bool {
        guard let suppressUntil = suppressPostClickMomentumScrollUntil,
              let origin = suppressPostClickMomentumScrollOrigin,
              Date() < suppressUntil,
              let scrollView = enclosingScrollView else {
            return false
        }

        if let event, event.type == .scrollWheel {
            if isExplicitUserScrollDuringPostClickSuppression(event) {
                clearPostClickMomentumScrollSuppression(reason: "explicitUserScroll")
                recordUserScrollWheelEvent(event)
                return false
            }
            let shouldSuppress = isProtectedPostClickScrollStart(event) || isPostClickMomentumCandidate(event)
            if !shouldSuppress && isFreshUserScrollStart(event) {
                clearPostClickMomentumScrollSuppression(reason: "freshScrollStart")
                recordUserScrollWheelEvent(event)
                return false
            }
            guard shouldSuppress else {
                return false
            }
        }

        let before = scrollView.contentView.bounds.origin
        guard abs(before.x - origin.x) > 0.5 || abs(before.y - origin.y) > 0.5 else {
            return false
        }

        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        suppressPostClickMomentumScrollUntil = Date().addingTimeInterval(0.35)
        suppressPostClickMomentumScrollOrigin = origin
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.35)
        markdownEditorLogger.debug(
            "Post-click momentum bounds restored. before=\(self.formatDebugPoint(before), privacy: .public), restored=\(self.formatDebugPoint(origin), privacy: .public), \(self.debugScrollEventDescription(event), privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public))"
        )
        markdownEditorUITestLog(
            "Post-click momentum bounds restored. before=\(self.formatDebugPoint(before)), restored=\(self.formatDebugPoint(origin)), \(self.debugScrollEventDescription(event)), selected=(\(self.selectedRange().location), \(self.selectedRange().length))"
        )
        return true
    }

    func beginInitialWYSIWYGTopLock(
        origin: NSPoint,
        selection: NSRange,
        duration: TimeInterval = 1.2,
        reason: String
    ) {
        guard let scrollView = enclosingScrollView else { return }

        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(duration)
        initialWYSIWYGTopLockOrigin = origin
        initialWYSIWYGTopLockSelection = selection
        initialWYSIWYGTopLockStartedAt = startedAt
        initialWYSIWYGTopLockUntil = deadline
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = deadline
        markdownEditorLogger.debug(
            "Initial WYSIWYG top lock armed. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(origin), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), durationMS=\(duration * 1_000, privacy: .public)"
        )
        restoreInitialWYSIWYGTopPosition(to: origin, in: scrollView, reason: "\(reason)-begin", event: nil)

        for delay in [0, 16, 50, 120, 260, 500, 900] where Double(delay) <= duration * 1_000 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView,
                      self.initialWYSIWYGTopLockUntil == deadline else {
                    return
                }
                if self.didReceiveScrollWheel(since: startedAt) {
                    self.clearInitialWYSIWYGTopLock(reason: "\(reason)-userScroll", expectedDeadline: deadline)
                    return
                }
                guard self.activeInitialWYSIWYGTopLockOrigin != nil else { return }
                self.restoreInitialWYSIWYGTopPosition(to: origin, in: scrollView, reason: "\(reason)-tick-\(delay)", event: NSApplication.shared.currentEvent)
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int((duration + 0.05) * 1_000))) { [weak self] in
            self?.clearInitialWYSIWYGTopLock(reason: "\(reason)-deadline", expectedDeadline: deadline)
        }
    }

    func restoreInitialWYSIWYGTopBoundsChangeIfNeeded(currentEvent event: NSEvent?) -> Bool {
        guard let origin = activeInitialWYSIWYGTopLockOrigin,
              let scrollView = enclosingScrollView else {
            return false
        }

        if event?.type == .scrollWheel {
            clearInitialWYSIWYGTopLock(reason: "scrollWheel", expectedDeadline: nil)
            return false
        }

        let before = scrollView.contentView.bounds.origin
        guard abs(before.x - origin.x) > 0.5 || abs(before.y - origin.y) > 0.5 else {
            return false
        }

        restoreInitialWYSIWYGTopPosition(to: origin, in: scrollView, reason: "boundsDidChange", event: event)
        return true
    }

    var activeInitialWYSIWYGTopLockSelection: NSRange? {
        guard activeInitialWYSIWYGTopLockOrigin != nil,
              let selection = initialWYSIWYGTopLockSelection else {
            return nil
        }
        return selection
    }

    var activeInitialWYSIWYGTopLockOrigin: NSPoint? {
        guard let origin = initialWYSIWYGTopLockOrigin,
              let deadline = initialWYSIWYGTopLockUntil else {
            return nil
        }
        guard Date() < deadline else {
            clearInitialWYSIWYGTopLock(reason: "expired", expectedDeadline: deadline)
            return nil
        }
        return origin
    }

    func clearInitialWYSIWYGTopLock(reason: String, expectedDeadline: Date?) {
        guard initialWYSIWYGTopLockOrigin != nil || initialWYSIWYGTopLockUntil != nil else {
            return
        }
        if let expectedDeadline,
           initialWYSIWYGTopLockUntil != expectedDeadline {
            return
        }
        markdownEditorLogger.debug(
            "Initial WYSIWYG top lock cleared. reason=\(reason, privacy: .public), current=\(self.enclosingScrollView.map { self.formatDebugPoint($0.contentView.bounds.origin) } ?? "nil", privacy: .public)"
        )
        initialWYSIWYGTopLockOrigin = nil
        initialWYSIWYGTopLockSelection = nil
        initialWYSIWYGTopLockStartedAt = nil
        initialWYSIWYGTopLockUntil = nil
    }

    private func restoreInitialWYSIWYGTopPosition(
        to origin: NSPoint,
        in scrollView: NSScrollView,
        reason: String,
        event: NSEvent?
    ) {
        let before = scrollView.contentView.bounds.origin
        guard abs(before.x - origin.x) > 0.5 || abs(before.y - origin.y) > 0.5 else {
            return
        }
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        (scrollView as? ClampedScrollView)?.clampToInsets()
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.35)
        markdownEditorLogger.debug(
            "Initial WYSIWYG top restored. reason=\(reason, privacy: .public), before=\(self.formatDebugPoint(before), privacy: .public), restored=\(self.formatDebugPoint(origin), privacy: .public), \(self.debugScrollEventDescription(event), privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public))"
        )
        markdownEditorUITestLog(
            "Initial WYSIWYG top restored. reason=\(reason), before=\(self.formatDebugPoint(before)), restored=\(self.formatDebugPoint(origin)), \(self.debugScrollEventDescription(event)), selected=(\(self.selectedRange().location), \(self.selectedRange().length))"
        )
    }

    func preserveTypingScrollDuringMutation<T>(
        reason: String,
        _ mutation: () -> T
    ) -> T {
        guard let scrollView = enclosingScrollView else {
            return mutation()
        }

        let origin = scrollView.contentView.bounds.origin
        beginTypingViewportAnchor(
            origin: origin,
            selection: selectedRange(),
            reason: reason,
            duration: reason == "plainTypingFastPath" ? 0.9 : 0.28
        )
        let mutationStart = CFAbsoluteTimeGetCurrent()
        let result = mutation()
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - mutationStart) * 1_000
        let afterMutation = scrollView.contentView.bounds.origin
        let scrollChanged = abs(afterMutation.x - origin.x) > 0.5
            || abs(afterMutation.y - origin.y) > 0.5
        let caretVisible = typingScrollPreserveCaretIsVisible()
        let decision: String
        if !scrollChanged, caretVisible {
            decision = "skipNoChangeVisible"
        } else {
            decision = scrollChanged ? "restoreChanged" : "fallbackNoBridge"
            restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        }
        if isSourcePasteDiagnosticsActive || elapsedMS > 8 || scrollChanged {
            markdownEditorLogger.debug(
                "Typing mutation scroll anchor. reason=\(reason, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), decision=\(decision, privacy: .public), before=\(self.formatDebugPoint(origin), privacy: .public), afterMutation=\(self.formatDebugPoint(afterMutation), privacy: .public), caretVisible=\(caretVisible, privacy: .public)"
            )
        }
        return result
    }

    func beginTypingViewportAnchor(
        origin: NSPoint,
        selection: NSRange,
        reason: String,
        duration: TimeInterval
    ) {
        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(duration)
        typingViewportAnchorOrigin = origin
        typingViewportAnchorSelection = selection
        typingViewportAnchorStartedAt = startedAt
        typingViewportAnchorUntil = deadline
        typingViewportAnchorReason = reason
        typingViewportAnchorCaretWasVisible = typingScrollPreserveCaretIsVisible()
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = deadline
        suppressTypingRevealUntil = deadline
        typingRevealScrollOrigin = origin
        if isSourcePasteDiagnosticsActive {
            markdownEditorLogger.debug(
                "Typing viewport anchor armed. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(origin), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), durationMS=\(duration * 1_000, privacy: .public), caretVisible=\(self.typingViewportAnchorCaretWasVisible, privacy: .public)"
            )
        }
    }

    func restoreTypingViewportAnchorBoundsChangeIfNeeded(
        previousOrigin: NSPoint,
        currentOrigin: NSPoint,
        currentEvent event: NSEvent?
    ) -> Bool {
        guard let origin = activeTypingViewportAnchorOrigin,
              let deadline = typingViewportAnchorUntil,
              let startedAt = typingViewportAnchorStartedAt,
              let scrollView = enclosingScrollView else {
            return false
        }

        if event?.type == .scrollWheel {
            clearTypingViewportAnchor(reason: "scrollWheel", expectedDeadline: nil)
            return false
        }
        if didReceiveScrollWheel(since: startedAt) {
            clearTypingViewportAnchor(reason: "userScroll", expectedDeadline: nil)
            return false
        }

        guard abs(currentOrigin.x - origin.x) > 0.5 || abs(currentOrigin.y - origin.y) > 0.5 else {
            return false
        }

        let visibleHeight = max(scrollView.contentView.bounds.height, 1)
        let presentationOrigin = scrollView.contentView.layer?.presentation()?.bounds.origin
        let previousMatchesAnchor = abs(previousOrigin.x - origin.x) <= 2
            && abs(previousOrigin.y - origin.y) <= 2
        let presentationMatchesAnchor = presentationOrigin.map {
            abs($0.x - origin.x) <= 2 && abs($0.y - origin.y) <= 2
        } ?? false
        let resetToTop = currentOrigin.y <= 1 && origin.y > max(visibleHeight, 100)
        let largeJump = abs(currentOrigin.y - origin.y) > max(visibleHeight * 0.75, 240)
        let protectedTypingReset = largeJump
            && (previousMatchesAnchor || presentationMatchesAnchor || typingViewportAnchorCaretWasVisible)

        guard resetToTop || protectedTypingReset else {
            if isSourcePasteDiagnosticsActive {
                markdownEditorLogger.debug(
                    "Typing viewport anchor observed non-reset bounds change. reason=\(self.typingViewportAnchorReason ?? "unknown", privacy: .public), previous=\(self.formatDebugPoint(previousOrigin), privacy: .public), current=\(self.formatDebugPoint(currentOrigin), privacy: .public), anchor=\(self.formatDebugPoint(origin), privacy: .public), presentation=\(presentationOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), caretWasVisible=\(self.typingViewportAnchorCaretWasVisible, privacy: .public), \(self.debugScrollEventDescription(event), privacy: .public)"
                )
            }
            return false
        }

        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = deadline
        suppressTypingRevealUntil = deadline
        typingRevealScrollOrigin = origin
        let selectedRange = selectedRange()
        markdownEditorLogger.debug(
            "Typing viewport anchor restored. reason=\(self.typingViewportAnchorReason ?? "unknown", privacy: .public), previous=\(self.formatDebugPoint(previousOrigin), privacy: .public), current=\(self.formatDebugPoint(currentOrigin), privacy: .public), restored=\(self.formatDebugPoint(origin), privacy: .public), presentation=\(presentationOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), resetToTop=\(resetToTop, privacy: .public), protectedTypingReset=\(protectedTypingReset, privacy: .public), caretWasVisible=\(self.typingViewportAnchorCaretWasVisible, privacy: .public), selected=(\(selectedRange.location, privacy: .public), \(selectedRange.length, privacy: .public)), \(self.debugScrollEventDescription(event), privacy: .public)"
        )
        markdownEditorUITestLog(
            "Typing viewport anchor restored. reason=\(self.typingViewportAnchorReason ?? "unknown"), previous=\(self.formatDebugPoint(previousOrigin)), current=\(self.formatDebugPoint(currentOrigin)), restored=\(self.formatDebugPoint(origin)), presentation=\(presentationOrigin.map { self.formatDebugPoint($0) } ?? "nil"), resetToTop=\(resetToTop), protectedTypingReset=\(protectedTypingReset), caretWasVisible=\(self.typingViewportAnchorCaretWasVisible), selected=(\(selectedRange.location), \(selectedRange.length)), \(self.debugScrollEventDescription(event))"
        )
        return true
    }

    private var activeTypingViewportAnchorOrigin: NSPoint? {
        guard let origin = typingViewportAnchorOrigin,
              let deadline = typingViewportAnchorUntil else {
            return nil
        }
        guard Date() < deadline else {
            clearTypingViewportAnchor(reason: "expired", expectedDeadline: deadline)
            return nil
        }
        return origin
    }

    private func clearTypingViewportAnchor(reason: String, expectedDeadline: Date?) {
        guard typingViewportAnchorOrigin != nil || typingViewportAnchorUntil != nil else {
            return
        }
        let shouldLog = isSourcePasteDiagnosticsActive || reason != "expired"
        if shouldLog {
            markdownEditorLogger.debug(
                "Typing viewport anchor cleared. reason=\(reason, privacy: .public), origin=\(self.typingViewportAnchorOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), selection=\(self.typingViewportAnchorSelection.map { "\($0.location),\($0.length)" } ?? "nil", privacy: .public), expectedDeadlineMatch=\(expectedDeadline == nil || expectedDeadline == self.typingViewportAnchorUntil, privacy: .public)"
            )
        }
        typingViewportAnchorOrigin = nil
        typingViewportAnchorSelection = nil
        typingViewportAnchorStartedAt = nil
        typingViewportAnchorUntil = nil
        typingViewportAnchorReason = nil
        typingViewportAnchorCaretWasVisible = false
    }

    func preserveKeyboardScrollIfSelectionIsDistant(
        reason: String,
        selection requestedSelection: NSRange? = nil,
        duration: TimeInterval = 0.38
    ) {
        func traceFields(currentScroll: CGPoint? = nil) -> String {
            (delegate as? NativeTextViewCoordinator)?.keyboardNavigationTraceDebugFields(
                textView: self,
                currentScroll: currentScroll
            ) ?? "keyboardTraceID=0"
        }
        func shouldLogKeyboardDecision() -> Bool {
            guard let coordinator = delegate as? NativeTextViewCoordinator,
                  coordinator.lastKeyboardNavigationTraceID > 0 else {
                return isSourcePasteDiagnosticsActive
            }
            return isSourcePasteDiagnosticsActive
                || CFAbsoluteTimeGetCurrent() - coordinator.lastKeyboardNavigationTraceStartedAt < 1.5
        }
        func logDecision(
            _ decision: String,
            selection: NSRange,
            visibleRange: NSRange?,
            distance: Int? = nil,
            threshold: Int? = nil
        ) {
            guard shouldLogKeyboardDecision() else { return }
            markdownEditorLogger.debug(
                "Keyboard scroll preserve decision. reason=\(reason, privacy: .public), decision=\(decision, privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), visibleRange=\(self.formatDebugRange(visibleRange), privacy: .public), distance=\(distance.map(String.init) ?? "nil", privacy: .public), threshold=\(threshold.map(String.init) ?? "nil", privacy: .public), \(traceFields(), privacy: .public), visibility={\(self.keyboardNavigationVisibilitySnapshot(reason: "scrollPreserve.\(decision)", selection: selection), privacy: .public)}"
            )
        }

        let selection = requestedSelection ?? selectedRange()
        guard let scrollView = enclosingScrollView else {
            logDecision("missingScrollView", selection: selection, visibleRange: nil)
            return
        }
        guard let visibleRange = layoutBridge?.visibleDisplayRange(in: visibleRect),
              visibleRange.location != NSNotFound,
              visibleRange.length > 0 else {
            logDecision("missingVisibleRange", selection: selection, visibleRange: nil)
            return
        }
        guard selection.location != NSNotFound else {
            logDecision("invalidSelection", selection: selection, visibleRange: visibleRange)
            return
        }
        if selection.length > 0,
           NSIntersectionRange(selection, visibleRange).length > 0 {
            logDecision("selectionIntersectsVisibleRange", selection: selection, visibleRange: visibleRange)
            return
        }

        let selectionStart = selection.location
        let selectionEnd = max(selection.location, NSMaxRange(selection))
        let distance: Int
        if selectionEnd < visibleRange.location {
            distance = visibleRange.location - selectionEnd
        } else if selectionStart > NSMaxRange(visibleRange) {
            distance = selectionStart - NSMaxRange(visibleRange)
        } else {
            logDecision("selectionWithinVisibleRange", selection: selection, visibleRange: visibleRange)
            return
        }

        let threshold = max(600, visibleRange.length * 2)
        guard distance > threshold else {
            logDecision(
                "distanceBelowThreshold",
                selection: selection,
                visibleRange: visibleRange,
                distance: distance,
                threshold: threshold
            )
            return
        }

        let origin = scrollView.contentView.bounds.origin
        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(duration)
        let lockOrigin = clampedPointerScrollOrigin(origin, in: scrollView)
        pointerScrollLockOrigin = lockOrigin
        pointerScrollLockUntil = deadline
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = deadline
        suppressTypingRevealUntil = deadline
        markdownEditorLogger.debug(
            "Keyboard distant selection scroll lock armed. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(lockOrigin), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), visibleRange=(\(visibleRange.location, privacy: .public), \(visibleRange.length, privacy: .public)), distance=\(distance, privacy: .public), threshold=\(threshold, privacy: .public), \(traceFields(currentScroll: lockOrigin), privacy: .public), visibility={\(self.keyboardNavigationVisibilitySnapshot(reason: "scrollPreserve.armed", selection: selection), privacy: .public)}"
        )

        for delay in [0, 16, 50, 120, 220, 360] where Double(delay) <= duration * 1_000 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView else {
                    return
                }
                if self.didReceiveScrollWheel(since: startedAt) {
                    self.clearPointerScrollLock(reason: "\(reason)-userScroll", expectedDeadline: deadline)
                    return
                }
                guard let activeOrigin = self.activePointerScrollLockOrigin,
                      self.isSameScrollOrigin(activeOrigin, lockOrigin) else {
                    return
                }
                self.restorePointerStaticClickScrollPosition(to: lockOrigin, in: scrollView)
                if self.isSourcePasteDiagnosticsActive || shouldLogKeyboardDecision() {
                    markdownEditorLogger.debug(
                        "Keyboard distant selection scroll lock tick. reason=\(reason, privacy: .public), delayMS=\(delay, privacy: .public), origin=\(self.formatDebugPoint(lockOrigin), privacy: .public), \(traceFields(currentScroll: scrollView.contentView.bounds.origin), privacy: .public), visibility={\(self.keyboardNavigationVisibilitySnapshot(reason: "scrollPreserve.tick.\(delay)", selection: selection), privacy: .public)}"
                    )
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
            self?.clearPointerScrollLock(reason: "\(reason)-deadline", expectedDeadline: deadline)
        }
    }

    private func typingScrollPreserveCaretIsVisible() -> Bool {
        guard let visibleRange = layoutBridge?.visibleDisplayRange(in: visibleRect) else {
            return false
        }
        let selection = selectedRange()
        guard selection.location != NSNotFound else { return false }
        return selection.location >= visibleRange.location
            && selection.location <= NSMaxRange(visibleRange)
    }

    func preservePointerScrollAfterConsumedStaticClick(
        reason: String,
        duration: TimeInterval = 0.7
    ) {
        guard isHandlingPointerMouseDown,
              let scrollView = enclosingScrollView else {
            return
        }

        let origin = scrollView.contentView.bounds.origin
        let lockStart = Date()
        let lockDeadline = lockStart.addingTimeInterval(duration)
        pointerScrollLockOrigin = origin
        pointerScrollLockUntil = lockDeadline
        beginPostClickMomentumScrollSuppression(
            origin: origin,
            duration: duration,
            reason: reason
        )
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = lockDeadline
        markdownEditorLogger.debug(
            "Pointer consumed click scroll lock begin. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(origin), privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), textLength=\((self.string as NSString).length, privacy: .public)"
        )
        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)

        for delay in [0, 16, 50, 120, 220, 350, 500, 700] where Double(delay) <= duration * 1_000 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView else {
                    return
                }
                if self.didReceiveScrollWheel(since: lockStart) {
                    self.clearPointerScrollLock(
                        reason: "\(reason)-userScroll",
                        expectedDeadline: lockDeadline
                    )
                    return
                }
                let current = scrollView.contentView.bounds.origin
                guard let activeOrigin = self.activePointerScrollLockOrigin,
                      self.isSameScrollOrigin(activeOrigin, origin) else {
                    markdownEditorLogger.debug(
                        "Pointer consumed click scroll lock skipped. reason=\(reason, privacy: .public), delayMS=\(delay, privacy: .public), current=\(self.formatDebugPoint(current), privacy: .public), target=\(self.formatDebugPoint(origin), privacy: .public), activeOrigin=\(self.activePointerScrollLockOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public)"
                    )
                    return
                }
                markdownEditorLogger.debug(
                    "Pointer consumed click scroll lock tick. reason=\(reason, privacy: .public), delayMS=\(delay, privacy: .public), current=\(self.formatDebugPoint(current), privacy: .public), target=\(self.formatDebugPoint(origin), privacy: .public)"
                )
                self.restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int((duration + 0.02) * 1_000))) { [weak self] in
            self?.clearPointerScrollLock(
                reason: "\(reason)-deadline",
                expectedDeadline: lockDeadline
            )
        }
    }

    private func beginPostClickMomentumScrollSuppression(
        origin: NSPoint,
        duration: TimeInterval,
        reason: String
    ) {
        let now = Date()
        let deadline = now.addingTimeInterval(duration)
        if let existingDeadline = suppressPostClickMomentumScrollUntil,
           existingDeadline > deadline,
           let existingOrigin = suppressPostClickMomentumScrollOrigin,
           isSameScrollOrigin(existingOrigin, origin) {
            if suppressPostClickMomentumScrollStartedAt == nil {
                suppressPostClickMomentumScrollStartedAt = now
            }
            return
        }
        suppressPostClickMomentumScrollOrigin = origin
        suppressPostClickMomentumScrollUntil = deadline
        suppressPostClickMomentumScrollStartedAt = now
        markdownEditorLogger.debug(
            "Post-click momentum suppression armed. reason=\(reason, privacy: .public), origin=\(self.formatDebugPoint(origin), privacy: .public), durationMS=\(duration * 1_000, privacy: .public)"
        )
    }

    func consumePostClickMomentumScrollIfNeeded(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel,
              let suppressUntil = suppressPostClickMomentumScrollUntil,
              let origin = suppressPostClickMomentumScrollOrigin,
              Date() < suppressUntil,
              let scrollView = enclosingScrollView else {
            return false
        }

        if isExplicitUserScrollDuringPostClickSuppression(event) {
            clearPostClickMomentumScrollSuppression(reason: "explicitUserScroll")
            recordUserScrollWheelEvent(event)
            return false
        }

        let shouldSuppress = isProtectedPostClickScrollStart(event) || isPostClickMomentumCandidate(event)
        if !shouldSuppress && isFreshUserScrollStart(event) {
            clearPostClickMomentumScrollSuppression(reason: "freshScrollStart")
            recordUserScrollWheelEvent(event)
            return false
        }

        guard shouldSuppress else {
            return false
        }

        let before = scrollView.contentView.bounds.origin
        if abs(before.x - origin.x) > 0.5 || abs(before.y - origin.y) > 0.5 {
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        suppressPostClickMomentumScrollUntil = Date().addingTimeInterval(0.35)
        suppressPostClickMomentumScrollOrigin = origin
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.35)
        markdownEditorLogger.debug(
            "Post-click momentum scroll suppressed. before=\(self.formatDebugPoint(before), privacy: .public), restored=\(self.formatDebugPoint(origin), privacy: .public), \(self.debugScrollEventDescription(event), privacy: .public), selected=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public))"
        )
        markdownEditorUITestLog(
            "Post-click momentum scroll suppressed. before=\(self.formatDebugPoint(before)), restored=\(self.formatDebugPoint(origin)), \(self.debugScrollEventDescription(event)), selected=(\(self.selectedRange().location), \(self.selectedRange().length))"
        )
        return true
    }

    func recordUserScrollWheelEvent(_ event: NSEvent) {
        lastScrollWheelEventAt = Date()
        clearInitialWYSIWYGTopLock(reason: "userScroll", expectedDeadline: nil)
        clearPostClickMomentumScrollSuppression(reason: "userScroll")
        if pointerScrollLockOrigin != nil {
            clearPointerScrollLock(reason: "scrollWheel", expectedDeadline: nil)
        }
    }

    func pointerScrollLockOriginForClamp(currentEvent: NSEvent?) -> NSPoint? {
        if currentEvent?.type == .scrollWheel {
            return nil
        }
        return activePointerScrollLockOrigin
    }

    private func clampedPointerScrollOrigin(_ origin: NSPoint, in scrollView: NSScrollView) -> NSPoint {
        let minY = minimumPointerScrollY(in: scrollView)
        let maxY = max(minY, scrollableContentHeight - scrollView.contentView.bounds.height)
        var clamped = origin
        clamped.y = min(max(origin.y, minY), maxY)
        return clamped
    }

    private func minimumPointerScrollY(in scrollView: NSScrollView) -> CGFloat {
        -scrollView.contentInsets.top
    }

    private func shouldSuppressTopEdgePointerAnchorCorrection(
        initialOrigin: NSPoint,
        proposedY: CGFloat,
        in scrollView: NSScrollView
    ) -> Bool {
        let minY = minimumPointerScrollY(in: scrollView)
        let topTolerance: CGFloat = 8
        guard initialOrigin.y <= minY + topTolerance else {
            return false
        }
        return proposedY > initialOrigin.y + topTolerance
    }

    private func flushPointerMutationVisibleLayout(reason: String, in scrollView: NSScrollView) {
        let start = CFAbsoluteTimeGetCurrent()
        let before = scrollView.contentView.bounds.origin
        markdownEditorLogger.debug(
            "Pointer layout flush step. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).flush.before"), privacy: .public)"
        )
        layoutSubtreeIfNeeded()
        textLayoutManager?.textViewportLayoutController.layoutViewport()
        markdownEditorLogger.debug(
            "Pointer layout flush step. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).flush.afterViewport"), privacy: .public)"
        )
        ensureVisibleLayout()
        markdownEditorLogger.debug(
            "Pointer layout flush step. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).flush.afterEnsureVisible"), privacy: .public)"
        )
        setNeedsDisplay(visibleRect)
        displayIfNeeded()
        scrollView.contentView.setNeedsDisplay(scrollView.contentView.bounds)
        scrollView.contentView.displayIfNeeded()
        layoutSubtreeIfNeeded()
        let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        let after = scrollView.contentView.bounds.origin
        markdownEditorLogger.debug(
            "Pointer mutation visible layout flushed. reason=\(reason, privacy: .public), elapsedMS=\(elapsedMS, privacy: .public), before=\(self.formatDebugPoint(before), privacy: .public), after=\(self.formatDebugPoint(after), privacy: .public), visible=\(self.formatDebugRect(self.visibleRect), privacy: .public), textLength=\((self.string as NSString).length, privacy: .public)"
        )
        markdownEditorLogger.debug(
            "Pointer layout flush step. \(self.pointerLayoutDebugSnapshot(reason: "\(reason).flush.afterDisplay"), privacy: .public)"
        )
    }

    func pointerLayoutDebugSnapshot(reason: String, ranges: [(String, NSRange)] = []) -> String {
        let nsText = string as NSString
        let textLength = nsText.length
        let scrollView = enclosingScrollView
        let clipBounds = scrollView?.contentView.bounds ?? .zero
        let selected = selectedRange()
        let visible = visibleRect
        let textContainerSize = textContainer?.size ?? .zero
        let visibleRange = layoutBridge?.visibleCharacterRange(in: visible)
        let topProbe = pointerVisibleProbeIndex(fraction: 0.05, in: visible)
        let midProbe = pointerVisibleProbeIndex(fraction: 0.50, in: visible)
        let bottomProbe = pointerVisibleProbeIndex(fraction: 0.95, in: visible)
        let rangeSummaries = ([("selection", selected)] + ranges).map {
            pointerRangeGeometryDebugSummary(name: $0.0, range: $0.1, scrollOrigin: clipBounds.origin)
        }.joined(separator: ";")

        return "reason=\(reason), scroll=\(formatDebugPoint(clipBounds.origin)), clip=\(formatDebugRect(clipBounds)), visible=\(formatDebugRect(visible)), frame=\(formatDebugRect(frame)), bounds=\(formatDebugRect(bounds)), containerOrigin=\(formatDebugPoint(textContainerOrigin)), containerInset=\(formatDebugSize(textContainerInset)), containerSize=\(formatDebugSize(textContainerSize)), scrollableHeight=\(formatDebugNumber(scrollableContentHeight)), baseHeight=\(formatDebugNumber(baseContentHeight)), overscroll=\(formatDebugNumber(activeBottomOverscroll)), visibleRange=\(formatDebugRange(visibleRange)), probes=(top:\(topProbe), mid:\(midProbe), bottom:\(bottomProbe)), selected=(\(selected.location), \(selected.length)), textLength=\(textLength), ranges=[\(rangeSummaries)]"
    }

    func keyboardNavigationVisibilitySnapshot(
        reason: String,
        selection requestedSelection: NSRange? = nil,
        ranges: [(String, NSRange)] = []
    ) -> String {
        let nsText = string as NSString
        let textLength = nsText.length
        let scrollView = enclosingScrollView
        let clipBounds = scrollView?.contentView.bounds ?? .zero
        let visible = visibleRect
        let selection = requestedSelection ?? selectedRange()
        let visibleDisplayRange = layoutBridge?.visibleDisplayRange(in: visible)
        let visibleCharacterRange = layoutBridge?.visibleCharacterRange(in: visible)
        let caretRect = selection.length == 0 ? insertionPointRect(forCollapsedSelection: selection) : nil
        let caretViewportRect = caretRect.map {
            CGRect(
                x: $0.origin.x - clipBounds.origin.x,
                y: $0.origin.y - clipBounds.origin.y,
                width: $0.width,
                height: $0.height
            )
        }
        let caretVisibleByRect = caretRect.map { rect in
            guard !rect.isNull, !rect.isInfinite, rect.height > 0 else { return false }
            return (rect.maxY >= visible.minY && rect.minY <= visible.maxY)
                || (rect.maxY >= clipBounds.minY && rect.minY <= clipBounds.maxY)
        } ?? false
        let caretVisibleByDisplayRange = visibleDisplayRange.map { range in
            guard range.location != NSNotFound else { return false }
            return selection.location >= range.location && selection.location <= NSMaxRange(range)
        } ?? false
        let caretVerticalDistance = caretRect.map { rect -> String in
            "above=\(formatDebugNumber(rect.minY - visible.minY)),below=\(formatDebugNumber(visible.maxY - rect.maxY))"
        } ?? "nil"
        let indicator = subviews.first { String(describing: type(of: $0)) == "NSTextInsertionIndicator" }
        let indicatorFrame = indicator.map { formatDebugRect($0.frame) } ?? "nil"
        let indicatorViewportFrame = indicator.map {
            formatDebugRect(
                CGRect(
                    x: $0.frame.origin.x - clipBounds.origin.x,
                    y: $0.frame.origin.y - clipBounds.origin.y,
                    width: $0.frame.width,
                    height: $0.frame.height
                )
            )
        } ?? "nil"
        let indicatorHidden = indicator?.isHidden ?? false
        let rangeSummaries = ranges.map {
            pointerRangeGeometryDebugSummary(name: $0.0, range: $0.1, scrollOrigin: clipBounds.origin)
        }.joined(separator: ";")
        let visualViewport = keyboardVisualViewportSnapshot(
            reason: reason,
            selection: selection
        )

        return "reason=\(reason), scroll=\(formatDebugPoint(clipBounds.origin)), clip=\(formatDebugRect(clipBounds)), visible=\(formatDebugRect(visible)), selection=(\(selection.location),\(selection.length)), textLength=\(textLength), visibleDisplayRange=\(formatDebugRange(visibleDisplayRange)), visibleCharacterRange=\(formatDebugRange(visibleCharacterRange)), caretRect=\(caretRect.map(formatDebugRect) ?? "nil"), caretViewport=\(caretViewportRect.map(formatDebugRect) ?? "nil"), caretVisibleByRect=\(caretVisibleByRect), caretVisibleByDisplayRange=\(caretVisibleByDisplayRange), caretVerticalDistance=(\(caretVerticalDistance)), insertionIndicatorFrame=\(indicatorFrame), insertionIndicatorViewport=\(indicatorViewportFrame), insertionIndicatorHidden=\(indicatorHidden), visualViewport={\(visualViewport)}, ranges=[\(rangeSummaries)]"
    }

    func keyboardVisualViewportSnapshot(
        reason: String,
        selection requestedSelection: NSRange? = nil
    ) -> String {
        let scrollView = enclosingScrollView
        let clipView = scrollView?.contentView
        let selection = requestedSelection ?? selectedRange()
        let visible = visibleRect
        let windowVisible = convert(visible, to: nil)
        let screenVisible = window?.convertToScreen(windowVisible)
        let textPresentationFrame = layer?.presentation()?.frame
        let textPresentationBounds = layer?.presentation()?.bounds
        let clipPresentationBounds = clipView?.layer?.presentation()?.bounds
        let documentView = scrollView?.documentView
        let textContainerSize = textContainer?.size ?? .zero
        let lineFragmentPadding = textContainer?.lineFragmentPadding ?? 0
        let indicator = subviews.first { String(describing: type(of: $0)) == "NSTextInsertionIndicator" }
        let indicatorWindowFrame = indicator.flatMap { view -> CGRect? in
            guard let superview = view.superview else { return nil }
            return superview.convert(view.frame, to: nil)
        }
        let indicatorScreenFrame = indicatorWindowFrame.flatMap { rect in
            window?.convertToScreen(rect)
        }
        let contentInsets = scrollView.map {
            "top=\(formatDebugNumber($0.contentInsets.top)),left=\(formatDebugNumber($0.contentInsets.left)),bottom=\(formatDebugNumber($0.contentInsets.bottom)),right=\(formatDebugNumber($0.contentInsets.right))"
        } ?? "nil"
        let scrollElasticity = scrollView.map {
            "vertical=\($0.verticalScrollElasticity.rawValue),horizontal=\($0.horizontalScrollElasticity.rawValue)"
        } ?? "nil"
        let verticalScroller = scrollView?.verticalScroller.map {
            "value=\(formatDebugNumber(CGFloat($0.doubleValue))),knob=\(formatDebugNumber(CGFloat($0.knobProportion))),hidden=\($0.isHidden)"
        } ?? "nil"
        let visibleDisplayRange = layoutBridge?.visibleDisplayRange(in: visible)
        let visibleCharacterRange = layoutBridge?.visibleCharacterRange(in: visible)
        let caretRect = selection.length == 0 ? insertionPointRect(forCollapsedSelection: selection) : nil
        let caretWindow = caretRect.map { convert($0, to: nil) }
        let caretScreen = caretWindow.flatMap { window?.convertToScreen($0) }

        return "reason=\(reason), scrollViewFrame=\(scrollView.map { formatDebugRect($0.frame) } ?? "nil"), scrollViewBounds=\(scrollView.map { formatDebugRect($0.bounds) } ?? "nil"), contentInsets={\(contentInsets)}, elasticity={\(scrollElasticity)}, verticalScroller={\(verticalScroller)}, clipFrame=\(clipView.map { formatDebugRect($0.frame) } ?? "nil"), clipBounds=\(clipView.map { formatDebugRect($0.bounds) } ?? "nil"), clipDocumentVisible=\(clipView.map { formatDebugRect($0.documentVisibleRect) } ?? "nil"), clipPresentationBounds=\(clipPresentationBounds.map(formatDebugRect) ?? "nil"), documentViewFrame=\(documentView.map { formatDebugRect($0.frame) } ?? "nil"), documentViewBounds=\(documentView.map { formatDebugRect($0.bounds) } ?? "nil"), textFrame=\(formatDebugRect(frame)), textBounds=\(formatDebugRect(bounds)), textPresentationFrame=\(textPresentationFrame.map(formatDebugRect) ?? "nil"), textPresentationBounds=\(textPresentationBounds.map(formatDebugRect) ?? "nil"), visible=\(formatDebugRect(visible)), visibleWindow=\(formatDebugRect(windowVisible)), visibleScreen=\(screenVisible.map(formatDebugRect) ?? "nil"), containerOrigin=\(formatDebugPoint(textContainerOrigin)), containerInset=\(formatDebugSize(textContainerInset)), containerSize=\(formatDebugSize(textContainerSize)), lineFragmentPadding=\(formatDebugNumber(lineFragmentPadding)), scrollableHeight=\(formatDebugNumber(scrollableContentHeight)), baseHeight=\(formatDebugNumber(baseContentHeight)), overscroll=\(formatDebugNumber(activeBottomOverscroll)), visibleDisplayRange=\(formatDebugRange(visibleDisplayRange)), visibleCharacterRange=\(formatDebugRange(visibleCharacterRange)), selection=(\(selection.location),\(selection.length)), caretRect=\(caretRect.map(formatDebugRect) ?? "nil"), caretWindow=\(caretWindow.map(formatDebugRect) ?? "nil"), caretScreen=\(caretScreen.map(formatDebugRect) ?? "nil"), insertionIndicatorFrame=\(indicator.map { formatDebugRect($0.frame) } ?? "nil"), insertionIndicatorWindow=\(indicatorWindowFrame.map(formatDebugRect) ?? "nil"), insertionIndicatorScreen=\(indicatorScreenFrame.map(formatDebugRect) ?? "nil"), insertionIndicatorHidden=\(indicator?.isHidden ?? false), windowKey=\(window?.isKeyWindow ?? false), firstResponderIsTextView=\(window?.firstResponder === self)"
    }

    private func pointerVisibleProbeIndex(fraction: CGFloat, in visible: CGRect) -> Int {
        guard let layoutBridge else { return NSNotFound }
        let clampedFraction = min(max(fraction, 0), 1)
        let viewPoint = CGPoint(
            x: visible.midX,
            y: visible.minY + visible.height * clampedFraction
        )
        let contentPoint = CGPoint(
            x: viewPoint.x - textContainerOrigin.x,
            y: viewPoint.y - textContainerOrigin.y
        )
        return layoutBridge.characterIndex(at: contentPoint) ?? NSNotFound
    }

    private func pointerRangeGeometryDebugSummary(
        name: String,
        range: NSRange,
        scrollOrigin: CGPoint
    ) -> String {
        guard range.location != NSNotFound else {
            return "\(name)=range=(NSNotFound,\(range.length))"
        }
        let queryRange = pointerGeometryQueryRange(for: range)
        let contentRect = queryRange.flatMap { layoutBridge?.contentRect(for: $0) }
        let documentRect = contentRect.map {
            CGRect(
                x: $0.origin.x + textContainerOrigin.x,
                y: $0.origin.y + textContainerOrigin.y,
                width: $0.width,
                height: $0.height
            )
        }
        let viewportRect = documentRect.map {
            CGRect(
                x: $0.origin.x - scrollOrigin.x,
                y: $0.origin.y - scrollOrigin.y,
                width: $0.width,
                height: $0.height
            )
        }
        let helperRect = queryRange.flatMap { viewRect(forCharacterRange: $0, using: layoutBridge) }
        return "\(name)=range=(\(range.location),\(range.length)),query=\(formatDebugRange(queryRange)),content=\(contentRect.map(formatDebugRect) ?? "nil"),document=\(documentRect.map(formatDebugRect) ?? "nil"),viewport=\(viewportRect.map(formatDebugRect) ?? "nil"),helper=\(helperRect.map(formatDebugRect) ?? "nil")"
    }

    private func pointerGeometryQueryRange(for range: NSRange) -> NSRange? {
        let textLength = (string as NSString).length
        guard textLength > 0 else { return nil }
        let location = min(max(range.location, 0), textLength - 1)
        let length = range.length > 0 ? min(range.length, textLength - location) : 1
        guard length > 0 else { return nil }
        return NSRange(location: location, length: length)
    }

    func debugScrollEventDescription(_ event: NSEvent?) -> String {
        guard let event else {
            return "event=nil"
        }
        let base = "event=\(event.type), eventRaw=\(event.type.rawValue)"
        guard event.type == .scrollWheel else {
            return "\(base), scrollDetails=unavailable"
        }
        return "\(base), phase=\(debugPhaseDescription(event.phase)), momentumPhase=\(debugPhaseDescription(event.momentumPhase)), precise=\(event.hasPreciseScrollingDeltas), delta=\(formatDebugPoint(CGPoint(x: event.scrollingDeltaX, y: event.scrollingDeltaY))), inverted=\(event.isDirectionInvertedFromDevice)"
    }

    var activePointerScrollLockOrigin: NSPoint? {
        guard let origin = pointerScrollLockOrigin,
              let deadline = pointerScrollLockUntil else {
            return nil
        }
        guard Date() < deadline else {
            pointerScrollLockOrigin = nil
            pointerScrollLockUntil = nil
            return nil
        }
        return origin
    }

    private func didReceiveScrollWheel(since date: Date) -> Bool {
        guard let lastScrollWheelEventAt else { return false }
        return lastScrollWheelEventAt >= date
    }

    private func isFreshUserScrollStart(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel,
              event.momentumPhase.isEmpty else {
            return false
        }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            return true
        }
        return !event.hasPreciseScrollingDeltas
    }

    private func isExplicitUserScrollDuringPostClickSuppression(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel,
              event.momentumPhase.isEmpty else {
            return false
        }
        let deltaMagnitude = scrollDeltaMagnitude(event)
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            return deltaMagnitude > 2.0
        }
        return deltaMagnitude >= 8.0
    }

    private func isProtectedPostClickScrollStart(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel,
              event.hasPreciseScrollingDeltas,
              event.momentumPhase.isEmpty,
              event.phase.contains(.began) || event.phase.contains(.mayBegin),
              let startedAt = suppressPostClickMomentumScrollStartedAt else {
            return false
        }
        let deltaMagnitude = scrollDeltaMagnitude(event)
        guard deltaMagnitude <= 2.0 else {
            return false
        }
        let elapsed = Date().timeIntervalSince(startedAt)
        let recentlyScrolledBeforeClick = lastScrollWheelEventAt.map { startedAt.timeIntervalSince($0) <= 1.0 } ?? false
        return elapsed <= (recentlyScrolledBeforeClick ? 0.9 : 0.35)
    }

    private func isPostClickMomentumCandidate(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel else {
            return false
        }
        if !event.momentumPhase.isEmpty {
            return true
        }
        guard scrollDeltaMagnitude(event) <= 4.0 else {
            return false
        }
        if event.hasPreciseScrollingDeltas,
           !event.phase.contains(.began),
           !event.phase.contains(.mayBegin) {
            return true
        }
        return false
    }

    private func scrollDeltaMagnitude(_ event: NSEvent) -> CGFloat {
        max(abs(event.scrollingDeltaX), abs(event.scrollingDeltaY))
    }

    private func clearPostClickMomentumScrollSuppression(reason: String) {
        guard suppressPostClickMomentumScrollOrigin != nil || suppressPostClickMomentumScrollUntil != nil else {
            return
        }
        markdownEditorLogger.debug(
            "Post-click momentum suppression cleared. reason=\(reason, privacy: .public), current=\(self.enclosingScrollView.map { self.formatDebugPoint($0.contentView.bounds.origin) } ?? "nil", privacy: .public)"
        )
        suppressPostClickMomentumScrollOrigin = nil
        suppressPostClickMomentumScrollUntil = nil
        suppressPostClickMomentumScrollStartedAt = nil
    }

    private func clearPointerScrollLock(reason: String, expectedDeadline: Date?) {
        guard pointerScrollLockOrigin != nil || pointerScrollLockUntil != nil else {
            return
        }
        if let expectedDeadline,
           pointerScrollLockUntil != expectedDeadline {
            return
        }
        markdownEditorLogger.debug(
            "Pointer scroll lock cleared. reason=\(reason, privacy: .public), current=\(self.enclosingScrollView.map { self.formatDebugPoint($0.contentView.bounds.origin) } ?? "nil", privacy: .public)"
        )
        pointerScrollLockOrigin = nil
        pointerScrollLockUntil = nil
    }

    private func pointerMovementSince(_ startScreenLocation: NSPoint) -> CGFloat {
        let current = NSEvent.mouseLocation
        return max(abs(current.x - startScreenLocation.x), abs(current.y - startScreenLocation.y))
    }

    private func isSameScrollOrigin(_ lhs: NSPoint, _ rhs: NSPoint) -> Bool {
        abs(lhs.x - rhs.x) <= 0.5 && abs(lhs.y - rhs.y) <= 0.5
    }

    private func debugPhaseDescription(_ phase: NSEvent.Phase) -> String {
        guard !phase.isEmpty else {
            return "none"
        }
        var parts: [String] = []
        if phase.contains(.began) { parts.append("began") }
        if phase.contains(.stationary) { parts.append("stationary") }
        if phase.contains(.changed) { parts.append("changed") }
        if phase.contains(.ended) { parts.append("ended") }
        if phase.contains(.cancelled) { parts.append("cancelled") }
        if phase.contains(.mayBegin) { parts.append("mayBegin") }
        return parts.isEmpty ? "\(phase.rawValue)" : parts.joined(separator: "|")
    }

    private func restorePointerStaticClickScrollPosition(to origin: NSPoint, in scrollView: NSScrollView) {
        let current = scrollView.contentView.bounds.origin
        guard abs(current.x - origin.x) > 0.5 || abs(current.y - origin.y) > 0.5 else {
            return
        }
        markdownEditorLogger.debug(
            "Pointer static click scroll restore. from=\(self.formatDebugPoint(current), privacy: .public), to=\(self.formatDebugPoint(origin), privacy: .public)"
        )
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func publishPointerClickDebug(_ snapshot: String, outcome: String) {
        let afterSelection = selectedRange()
        let activationDetail = lastPointerActivationDetail.map { " activation=\($0)" } ?? ""
        let debug = "\(snapshot) outcome=\(outcome)\(activationDetail) afterSelection=\(afterSelection.location),\(afterSelection.length)"
        guard configuration.services.bus.renderedElementBoxesDidChange != nil else {
            markdownEditorLogger.debug("\(debug, privacy: .public)")
            markdownEditorUITestLog(debug)
            return
        }
        markdownEditorLogger.debug("\(debug, privacy: .public)")
        markdownEditorUITestLog(debug)
        print("[MarkdownPointerClick] \(debug)")
        NotificationCenter.default.post(
            name: Notification.Name("MarkdownEngineAppKitPointerClickDebug"),
            object: self,
            userInfo: ["debug": debug]
        )
    }

    func formatDebugPoint(_ point: CGPoint) -> String {
        "\(formatDebugNumber(point.x)),\(formatDebugNumber(point.y))"
    }

    func formatDebugRect(_ rect: CGRect) -> String {
        "\(formatDebugNumber(rect.origin.x)),\(formatDebugNumber(rect.origin.y)),\(formatDebugNumber(rect.width)),\(formatDebugNumber(rect.height))"
    }

    func formatDebugSize(_ size: CGSize) -> String {
        "\(formatDebugNumber(size.width)),\(formatDebugNumber(size.height))"
    }

    func formatDebugRange(_ range: NSRange?) -> String {
        guard let range else { return "nil" }
        return "\(range.location),\(range.length)"
    }

    func formatDebugNumber(_ value: CGFloat) -> String {
        if value.isNaN {
            return "nan"
        }
        if !value.isFinite {
            return value > 0 ? "inf" : "-inf"
        }
        if abs(value) >= CGFloat.greatestFiniteMagnitude / 2 {
            return "greatest"
        }
        if abs(value) >= 1_000_000 {
            return String(format: "%.1e", Double(value))
        }
        return String(format: "%.1f", Double(value))
    }

    func performDragBoostTick() {
        guard let window = self.window,
              let scrollView = enclosingScrollView,
              let start = dragStartMouseScreenLoc else { return }

        let mouseScreen = NSEvent.mouseLocation
        let dragPolicy = configuration.dragSelection
        // Require real drag movement so a static click at the window edge doesn't scroll.
        guard max(abs(mouseScreen.x - start.x), abs(mouseScreen.y - start.y)) > dragPolicy.movementThreshold else { return }

        let mouseInWin = window.convertPoint(fromScreen: mouseScreen)
        let direction: CGFloat
        if mouseInWin.y <= dragPolicy.edgeTriggerDistance {
            direction = 1.0
        } else if mouseInWin.y >= window.frame.height - dragPolicy.edgeTriggerDistance {
            direction = -1.0
        } else {
            return
        }

        let origin = scrollView.contentView.bounds.origin
        scrollView.contentView.scroll(to: NSPoint(x: origin.x, y: origin.y + dragPolicy.scrollStepPerTick * direction))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        (scrollView as? ClampedScrollView)?.clampToInsets()
    }
}
