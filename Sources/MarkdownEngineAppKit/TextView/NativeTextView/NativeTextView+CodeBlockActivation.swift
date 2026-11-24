//
//  NativeTextView+CodeBlockActivation.swift
//  MarkdownEngine
//
//  Click handling for inactive WYSIWYG source-visible blocks.
//

import AppKit
import MarkdownEngineCore
import OSLog

private let sourceBlockActivationLogger = Logger(
    subsystem: "MarkdownEngineAppKit",
    category: "SourceBlockActivation"
)

private struct SourceBlockHitCandidate {
    let displayRange: NSRange
    let tokenIndex: Int?
    let textRect: CGRect?
    let hitRect: CGRect?
    let endHitRect: CGRect?
}

struct SourceRevealClickContext {
    let localPoint: CGPoint
    let visualPoint: CGPoint
    let containerPoint: CGPoint
    let hitIndex: Int
    let caretHitIndex: Int
    let fractionHitIndex: Int
    let fraction: CGFloat
    let hitIndices: [Int]
    let visibleRange: NSRange?
    let displayLength: Int
    let displayText: NSString
}

enum SourceRevealCandidateFilterResult: Equatable {
    case continuePreciseHitTest
    case skipNoNearbySourceAttributes
}

private struct SourceBlockRangeKey: Hashable {
    let location: Int
    let length: Int

    init(_ range: NSRange) {
        location = range.location
        length = range.length
    }
}

extension NativeTextView {
    func makeSourceRevealClickContext(event: NSEvent) -> SourceRevealClickContext? {
        guard let pointerContext = makePointerTextHitContext(event: event) else {
            return nil
        }
        return makeSourceRevealClickContext(from: pointerContext)
    }

    func makeSourceRevealClickContext(from pointerContext: PointerTextHitContext) -> SourceRevealClickContext? {
        guard configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator,
              let state = coordinator.displayState,
              state.mode == .wysiwyg else {
            return nil
        }

        return SourceRevealClickContext(
            localPoint: pointerContext.localPoint,
            visualPoint: pointerContext.visualPoint,
            containerPoint: pointerContext.containerPoint,
            hitIndex: pointerContext.caretHitIndex,
            caretHitIndex: pointerContext.caretHitIndex,
            fractionHitIndex: pointerContext.fractionHitIndex,
            fraction: pointerContext.fraction,
            hitIndices: pointerContext.hitIndices,
            visibleRange: pointerContext.visibleRange,
            displayLength: (state.display as NSString).length,
            displayText: state.display as NSString
        )
    }

    func activateWYSIWYGInlineSourceStartIfHit(event: NSEvent) -> Bool {
        guard let context = makeSourceRevealClickContext(event: event) else {
            return false
        }
        return activateWYSIWYGInlineSourceStartIfHit(event: event, context: context)
    }

    func activateWYSIWYGInlineSourceStartIfHit(
        event: NSEvent,
        context: SourceRevealClickContext
    ) -> Bool {
        guard event.clickCount <= 1,
              !event.modifierFlags.contains(.shift),
              configuration.editingMode == .wysiwyg else {
            return false
        }

        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let state = coordinator.displayState,
              state.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer else {
            return false
        }
        guard sourceRevealInlineStartCandidateFilter(context) == .continuePreciseHitTest else {
            return false
        }
        let parsed = coordinator.parsedDocument(for: state.storage)
        guard let match = sourceRevealInlineStartHitMatch(
            hitPoints: sourceRevealVisualHitPointCandidates(
                localPoint: context.localPoint,
                viewportPoint: context.visualPoint
            ),
            hitIndices: context.hitIndices,
            visibleRange: context.visibleRange,
            displayLength: context.displayLength,
            displayState: state,
            coordinator: coordinator,
            parsed: parsed,
            textContainer: textContainer,
            bridge: bridge,
            displayText: context.displayText
        ) else {
            return false
        }

        let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: match.displayRange.location, length: 0),
            sourceSelection: NSRange(location: match.sourceRange.location, length: 0),
            in: self
        )
        lastPointerActivationDetail = "inlineStart displayRange=\(match.displayRange.location),\(match.displayRange.length) sourceRange=\(match.sourceRange.location),\(match.sourceRange.length) activated=\(activated)"
        sourceBlockActivationLogger.debug(
            "Inline source start click \(activated ? "activated" : "rejected", privacy: .public). displayRange=(\(match.displayRange.location, privacy: .public), \(match.displayRange.length, privacy: .public)), sourceRange=(\(match.sourceRange.location, privacy: .public), \(match.sourceRange.length, privacy: .public))"
        )
        return activated
    }

    func activateWYSIWYGCodeBlockIfHit(event: NSEvent) -> Bool {
        guard let context = makeSourceRevealClickContext(event: event) else {
            return false
        }
        return activateWYSIWYGCodeBlockIfHit(event: event, context: context)
    }

    func activateWYSIWYGCodeBlockIfHit(
        event: NSEvent,
        context: SourceRevealClickContext
    ) -> Bool {
        guard event.clickCount <= 1,
              !event.modifierFlags.contains(.shift),
              configuration.editingMode == .wysiwyg else {
            return false
        }

        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let state = coordinator.displayState,
              state.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer else {
            sourceBlockActivationLogger.debug("Source block click skipped: editor state is unavailable")
            return false
        }
        guard sourceBlockCandidateFilter(context) == .continuePreciseHitTest else {
            return false
        }
        let activationTimer = PerformancePhaseTimer()
        var clickContextCache: String?
        func clickContext() -> String {
            if let clickContextCache { return clickContextCache }
            let next = sourceBlockClickContext(context)
            clickContextCache = next
            return next
        }
        defer {
            let elapsedMS = activationTimer.totalMS
            if activationTimer.shouldLog(thresholdMS: 20) {
                sourceBlockActivationLogger.debug(
                    "Source block click handler slow. elapsedMS=\(elapsedMS, privacy: .public), textLength=\((self.string as NSString).length, privacy: .public), \(clickContext(), privacy: .public)"
                )
            }
        }
        let parsed = coordinator.parsedDocument(for: state.storage)
        let visualPoint = context.visualPoint
        let hitIndex = context.hitIndex
        let displayText = context.displayText
        if activeNonPointerSourceRevealBlockContains(
            hitIndex: hitIndex,
            displayState: state,
            coordinator: coordinator,
            parsed: parsed
        ) {
            return false
        }
        let trailingBlankInfo = sourceBlockTrailingBlankInfo(
            visualPoint: visualPoint,
            displayLength: context.displayLength,
            bridge: bridge
        )
        if trailingBlankInfo.isTrailingBlank,
           (hitIndex == NSNotFound || hitIndex >= context.displayLength) {
            window?.makeFirstResponder(self)
            lastPointerActivationDetail = "trailingBlankFallback contentBottomY=\(formatSourceBlockDebugOptionalNumber(trailingBlankInfo.contentBottomY)) tolerance=\(formatSourceBlockDebugNumber(trailingBlankInfo.tolerance)) \(clickContext())"
            sourceBlockActivationLogger.debug(
                "Source block click consumed in trailing blank. \(clickContext(), privacy: .public), contentBottomY=\(self.formatSourceBlockDebugOptionalNumber(trailingBlankInfo.contentBottomY), privacy: .public), tolerance=\(self.formatSourceBlockDebugNumber(trailingBlankInfo.tolerance), privacy: .public)"
            )
            return true
        }

        let activeInlineRanges = activeSourceInlineDisplayRanges(
            displayState: state,
            coordinator: coordinator,
            parsed: parsed
        )
        if let displayRange = activeInlineRanges.first(where: {
            guard containsInlineEndHitLocation(hitIndex, in: $0),
                  let rect = activeInlineSourceEndHitRect(for: $0, using: bridge) else { return false }
            return rect.contains(visualPoint)
        }) {
            return selectActiveSourceEnd(
                displayRange: displayRange,
                coordinator: coordinator,
                reason: "active-inline-end-visual-rect"
            )
        }

        let visibleDisplayRange = context.visibleRange
        let activeBlockRanges = filteredSourceBlockRanges(
            activeSourceBlockDisplayRanges(
                displayState: state,
                coordinator: coordinator,
                parsed: parsed
            ),
            visibleRange: visibleDisplayRange,
            hitIndex: hitIndex,
            displayLength: displayText.length
        )
        let activeBlockCandidates = sourceBlockHitCandidates(
            activeBlockRanges.map { ($0, nil) },
            textContainer: textContainer,
            bridge: bridge,
            displayText: displayText
        )
        if let candidate = activeBlockCandidates.first(where: {
            $0.endHitRect?.contains(visualPoint) == true
        }) {
            return selectActiveSourceEnd(
                displayRange: candidate.displayRange,
                coordinator: coordinator,
                reason: "active-block-end-visual-rect"
            )
        }

        let inactiveRanges = filteredSourceBlockRanges(
            inactiveSourceBlockDisplayRanges(
                displayState: state,
                coordinator: coordinator,
                parsed: parsed
            ),
            visibleRange: visibleDisplayRange,
            hitIndex: hitIndex,
            displayLength: displayText.length
        )
        let inactiveCandidates = sourceBlockHitCandidates(
            inactiveRanges.map { ($0, nil) },
            textContainer: textContainer,
            bridge: bridge,
            displayText: displayText
        )
        let inactiveVisualMatch = inactiveCandidates.first {
            $0.hitRect?.contains(visualPoint) == true
        }
        if let inactiveVisualMatch,
           activateInactiveSourceBlock(
               displayRange: inactiveVisualMatch.displayRange,
               hitIndex: visualDisplayLocation(
                   for: inactiveVisualMatch.displayRange,
                   hitIndex: hitIndex,
                   visualPoint: visualPoint,
                   bridge: bridge
               ),
               coordinator: coordinator,
               reason: "inactive-block-visual-rect",
               debugDetail: sourceBlockMatchDebugDetail(
                   rect: inactiveVisualMatch.hitRect ?? .zero,
                   textRect: inactiveVisualMatch.textRect,
                   clickContext: clickContext()
               )
           ) {
            return true
        }

        let inactiveInlineRanges = inactiveSourceInlineDisplayRanges(
            displayState: state,
            coordinator: coordinator,
            parsed: parsed
        )
        if let displayRange = inlineSourceEndHitMatch(
            visualPoint: visualPoint,
            hitIndex: hitIndex,
            displayRanges: inactiveInlineRanges,
            bridge: bridge
        ),
           activateInactiveSourceBlock(
               displayRange: displayRange,
               hitIndex: NSMaxRange(displayRange),
               coordinator: coordinator,
               reason: "inline-end-visual-rect"
           ) {
            return true
        }

        let allBlockRanges = filteredSourceBlockMatches(
            sourceRevealBlockDisplayRanges(
                displayState: state,
                coordinator: coordinator,
                parsed: parsed
            ),
            visibleRange: visibleDisplayRange,
            hitIndex: hitIndex,
            displayLength: displayText.length
        )
        let allBlockCandidates = sourceBlockHitCandidates(
            allBlockRanges.map { ($0.displayRange, $0.tokenIndex) },
            textContainer: textContainer,
            bridge: bridge,
            displayText: displayText
        )
        if let match = allBlockCandidates.first(where: {
            $0.endHitRect?.contains(visualPoint) == true
        }) {
            let isActive = match.tokenIndex.map {
                state.activeTokenIndices.contains($0) || coordinator.activeTokenIndices.contains($0)
            } ?? false
            if isActive {
                return selectActiveSourceEnd(
                    displayRange: match.displayRange,
                    coordinator: coordinator,
                    reason: "source-block-end-visual-rect"
                )
            }
            if activateInactiveSourceBlock(
                displayRange: match.displayRange,
                hitIndex: NSMaxRange(match.displayRange),
                coordinator: coordinator,
                reason: "source-block-end-visual-rect"
            ) {
                return true
            }
        }

        if let candidate = inactiveCandidates.first(where: {
            $0.endHitRect?.contains(visualPoint) == true
        }),
           activateInactiveSourceBlock(
               displayRange: candidate.displayRange,
               hitIndex: NSMaxRange(candidate.displayRange),
               coordinator: coordinator,
               reason: "block-end-visual-rect"
           ) {
            return true
        }

        if let candidate = inactiveCandidates.first(where: {
            $0.hitRect?.contains(visualPoint) == true
        }),
           activateInactiveSourceBlock(
               displayRange: candidate.displayRange,
               hitIndex: visualDisplayLocation(
                   for: candidate.displayRange,
                   hitIndex: hitIndex,
                   visualPoint: visualPoint,
                   bridge: bridge
               ),
               coordinator: coordinator,
               reason: "visual-rect"
            ) {
            return true
        }

        if let visualMatch = visualSourceRevealBlockHitMatch(
            visualPoint: visualPoint,
            displayState: state,
            coordinator: coordinator,
            parsed: parsed,
            visibleRange: visibleDisplayRange,
            hitIndex: hitIndex,
            bridge: bridge,
            textContainer: textContainer
        ),
           activateInactiveSourceBlock(
               displayRange: visualMatch.displayRange,
               hitIndex: visualBlockDisplayLocation(
                   for: visualMatch.displayRange,
                   hitIndex: hitIndex,
                   visualPoint: visualPoint,
                   textRect: visualMatch.textRect,
                   boxRect: visualMatch.boxRect
               ),
               coordinator: coordinator,
               reason: "ordinary-block-overlay-visual-rect"
           ) {
            return true
        }
        if ProcessInfo.processInfo.environment["INCHNOTE_UI_TESTING"] == "1" {
            sourceBlockActivationLogger.debug(
                "Source block click missed inactive ranges. \(clickContext(), privacy: .public), inactiveSummary=\(self.sourceBlockRangeDebugSummary(inactiveCandidates), privacy: .public)"
            )
        }
        return false
    }

    func consumeWYSIWYGTrailingBlankClickIfHit(event: NSEvent) -> Bool {
        guard event.clickCount == 1,
              event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
              !hasMarkedText(),
              configuration.editingMode == .wysiwyg,
              let bridge = layoutBridge else {
            return false
        }

        let displayLength = (string as NSString).length
        let localPoint = convert(event.locationInWindow, from: nil)
        let visualPoint = eventViewportPoint(event) ?? localPoint
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )
        let hitIndex = bridge.characterIndex(at: containerPoint) ?? NSNotFound
        let clickContext = sourceBlockClickContext(
            localPoint: localPoint,
            visualPoint: visualPoint,
            containerPoint: containerPoint,
            hitIndex: hitIndex,
            displayLength: displayLength,
            bridge: bridge
        )
        let trailingBlankInfo = sourceBlockTrailingBlankInfo(
            visualPoint: visualPoint,
            displayLength: displayLength,
            bridge: bridge
        )
        guard trailingBlankInfo.isTrailingBlank else {
            return false
        }

        preservePointerScrollAfterConsumedStaticClick(reason: "trailingBlank")
        window?.makeFirstResponder(self)
        lastPointerActivationDetail = "trailingBlank contentBottomY=\(formatSourceBlockDebugOptionalNumber(trailingBlankInfo.contentBottomY)) tolerance=\(formatSourceBlockDebugNumber(trailingBlankInfo.tolerance)) \(clickContext)"
        sourceBlockActivationLogger.debug(
            "Trailing blank click consumed. \(clickContext, privacy: .public), contentBottomY=\(self.formatSourceBlockDebugOptionalNumber(trailingBlankInfo.contentBottomY), privacy: .public), tolerance=\(self.formatSourceBlockDebugNumber(trailingBlankInfo.tolerance), privacy: .public)"
        )
        return true
    }

    func consumeWYSIWYGInvisibleTextClickIfHit(event: NSEvent) -> Bool {
        guard event.clickCount == 1,
              event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
              !hasMarkedText(),
              configuration.editingMode == .wysiwyg,
              let bridge = layoutBridge,
              let textStorage,
              textStorage.length > 0 else {
            return false
        }

        let localPoint = convert(event.locationInWindow, from: nil)
        let visualPoint = eventViewportPoint(event) ?? localPoint
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )
        let hitIndex = bridge.characterIndex(at: containerPoint) ?? NSNotFound
        guard let invisibleIndex = invisibleWYSIWYGTextIndex(
            near: hitIndex,
            textStorageLength: textStorage.length
        ) else {
            return false
        }

        preservePointerScrollAfterConsumedStaticClick(reason: "invisibleText")
        window?.makeFirstResponder(self)
        let remappedSelection = visibleWYSIWYGCaretLocation(
            near: invisibleIndex,
            textStorageLength: textStorage.length
        ).map { NSRange(location: $0, length: 0) }
        let beforeSelection = selectedRange()
        if let remappedSelection,
           beforeSelection.location != remappedSelection.location || beforeSelection.length != 0 {
            suppressAutoRevealOnce = true
            setSelectedRangeIfNeeded(remappedSelection)
        }
        let clickContext = sourceBlockClickContext(
            localPoint: localPoint,
            visualPoint: visualPoint,
            containerPoint: containerPoint,
            hitIndex: hitIndex,
            displayLength: (string as NSString).length,
            bridge: bridge
        )
        lastPointerActivationDetail = "invisibleText index=\(invisibleIndex) \(clickContext)"
        sourceBlockActivationLogger.debug(
            "Invisible WYSIWYG text click consumed. index=\(invisibleIndex, privacy: .public), remappedSelection=(\(remappedSelection?.location ?? NSNotFound, privacy: .public), \(remappedSelection?.length ?? 0, privacy: .public)), before=(\(beforeSelection.location, privacy: .public), \(beforeSelection.length, privacy: .public)), after=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), \(clickContext, privacy: .public)"
        )
        markdownEditorUITestLog(
            "Invisible WYSIWYG text click consumed. index=\(invisibleIndex), remappedSelection=(\(remappedSelection?.location ?? NSNotFound), \(remappedSelection?.length ?? 0)), before=(\(beforeSelection.location), \(beforeSelection.length)), after=(\(self.selectedRange().location), \(self.selectedRange().length)), \(clickContext)"
        )
        return true
    }

    func invisibleWYSIWYGTextIndex(near index: Int, textStorageLength: Int) -> Int? {
        guard index != NSNotFound,
              textStorageLength > 0,
              let textStorage else {
            return nil
        }
        let candidates = [
            min(max(0, index), textStorageLength - 1),
            min(max(0, index - 1), textStorageLength - 1)
        ]
        for candidate in candidates where isInvisibleWYSIWYGText(at: candidate, in: textStorage) {
            return candidate
        }
        return nil
    }

    private func visibleWYSIWYGCaretLocation(near index: Int, textStorageLength: Int) -> Int? {
        guard index != NSNotFound,
              textStorageLength > 0,
              let textStorage else {
            return nil
        }

        let clampedIndex = min(max(0, index), textStorageLength - 1)
        let searchLimit = min(textStorageLength, 80)
        let lowerBound = max(0, clampedIndex - searchLimit)
        let upperBound = min(textStorageLength - 1, clampedIndex + searchLimit)

        var previousVisible: Int?
        if clampedIndex > lowerBound {
            for candidate in stride(from: clampedIndex - 1, through: lowerBound, by: -1) {
                if !isInvisibleWYSIWYGText(at: candidate, in: textStorage) {
                    previousVisible = candidate
                    break
                }
            }
        }

        var nextVisible: Int?
        if clampedIndex < upperBound {
            for candidate in (clampedIndex + 1)...upperBound {
                if !isInvisibleWYSIWYGText(at: candidate, in: textStorage) {
                    nextVisible = candidate
                    break
                }
            }
        }

        switch (previousVisible, nextVisible) {
        case let (previous?, next?):
            let previousDistance = clampedIndex - previous
            let nextDistance = next - clampedIndex
            return nextDistance <= previousDistance
                ? next
                : min(previous + 1, textStorageLength)
        case let (previous?, nil):
            return min(previous + 1, textStorageLength)
        case let (nil, next?):
            return next
        case (nil, nil):
            return nil
        }
    }

    private func isInvisibleWYSIWYGText(at index: Int, in textStorage: NSTextStorage) -> Bool {
        guard index >= 0, index < textStorage.length else { return false }
        if let color = textStorage.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor,
           color.alphaComponent <= 0.01 {
            return true
        }
        if let font = textStorage.attribute(.font, at: index, effectiveRange: nil) as? NSFont,
           font.pointSize <= 0.5 {
            return true
        }
        return false
    }

    private func activateInactiveSourceBlock(
        displayRange: NSRange,
        hitIndex: Int,
        coordinator: NativeTextViewCoordinator,
        reason: String,
        debugDetail: String? = nil
    ) -> Bool {
        let lower = displayRange.location
        let upper = max(lower, NSMaxRange(displayRange))
        let displayLocation = hitIndex == NSNotFound
            ? lower
            : min(max(hitIndex, lower), upper)
        let detailSuffix = debugDetail.map { " \($0)" } ?? ""
        lastPointerActivationDetail = "activateInactive reason=\(reason) displayRange=\(displayRange.location),\(displayRange.length) displayLocation=\(displayLocation) hitIndex=\(hitIndex) activation=scheduled consumed=true\(detailSuffix)"
        sourceBlockActivationLogger.debug(
            "Source block click scheduled activation via \(reason, privacy: .public). displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), displayLocation=\(displayLocation, privacy: .public), hitIndex=\(hitIndex, privacy: .public)\(detailSuffix, privacy: .public)"
        )
        let activationDisplayRange = NSRange(location: displayLocation, length: 0)
        DispatchQueue.main.async { [weak self, weak coordinator] in
            guard let self,
                  let coordinator else { return }
            let asyncStart = CFAbsoluteTimeGetCurrent()
            let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
                displayRange: activationDisplayRange,
                in: self
            )
            var currentSelection = self.selectedRange()
            if activated,
               currentSelection.length == 0 {
                let insideOriginalBlock = currentSelection.location >= displayRange.location
                    && currentSelection.location <= NSMaxRange(displayRange)
                let nearClick = abs(currentSelection.location - displayLocation) <= 8
                if !insideOriginalBlock,
                   !nearClick {
                    let displayLength = (self.string as NSString).length
                    let clampedLocation = min(max(displayLocation, 0), displayLength)
                    let clampedSelection = NSRange(location: clampedLocation, length: 0)
                    self.setSelectedRangeIfNeeded(clampedSelection)
                    currentSelection = self.selectedRange()
                    markdownEditorUITestLog(
                        "Source block activation display selection clamped. displayLocation=\(displayLocation), afterSelection=\(currentSelection.location),\(currentSelection.length), originalDisplayRange=\(displayRange.location),\(displayRange.length)"
                    )
                }
            }
            if activated,
               let state = coordinator.displayState {
                coordinator.syncEditorSession(
                    storageText: state.storage,
                    displayState: state,
                    displaySelection: currentSelection
                )
            }
            let elapsedMS = (CFAbsoluteTimeGetCurrent() - asyncStart) * 1_000
            let message = "Source block async activation complete. reason=\(reason), displayRange=\(displayRange.location),\(displayRange.length), displayLocation=\(displayLocation), hitIndex=\(hitIndex), activated=\(activated), afterSelection=\(currentSelection.location),\(currentSelection.length), elapsedMS=\(elapsedMS)"
            sourceBlockActivationLogger.debug("\(message, privacy: .public)")
            markdownEditorUITestLog(message)
        }
        return true
    }

    private func selectActiveSourceEnd(
        displayRange: NSRange,
        coordinator: NativeTextViewCoordinator,
        reason: String
    ) -> Bool {
        let textLength = (string as NSString).length
        let selection = activeSourceEndSelection(
            for: displayRange,
            coordinator: coordinator,
            displayLength: textLength
        )
        preservePointerScrollDuringMutation(reason: "sourceBlockSelectActiveEnd") {
            window?.makeFirstResponder(self)
            coordinator.isProgrammaticEdit = true
            defer { coordinator.isProgrammaticEdit = false }
            setSelectedRangeIfNeeded(selection)
            coordinator.previousCaretLocation = selection.location
        }
        lastPointerActivationDetail = "selectActiveEnd reason=\(reason) displayRange=\(displayRange.location),\(displayRange.length) selection=\(selection.location),\(selection.length)"
        sourceBlockActivationLogger.debug(
            "Source block click selected active source end via \(reason, privacy: .public). displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public))"
        )
        return true
    }

    private func activeSourceEndSelection(
        for displayRange: NSRange,
        coordinator: NativeTextViewCoordinator,
        displayLength: Int
    ) -> NSRange {
        let fallbackLocation = min(max(0, NSMaxRange(displayRange)), displayLength)
        let fallbackSelection = NSRange(location: fallbackLocation, length: 0)
        guard let state = coordinator.displayState else { return fallbackSelection }

        let parsed = coordinator.parsedDocument(for: state.storage)
        guard let node = parsed.markup.descendants(includingSelf: true)
            .filter({ node in
                guard node.kind == .wikiLink,
                      node.isSourceRevealInlineWhenActive,
                      let tokenIndex = node.tokenIndex,
                      state.activeTokenIndices.contains(tokenIndex)
                        || coordinator.activeTokenIndices.contains(tokenIndex),
                      let nodeDisplayRange = state.mergedDisplayRange(intersectingStorageRange: node.range) else {
                    return false
                }
                return nodeDisplayRange.location == displayRange.location
                    && nodeDisplayRange.length == displayRange.length
            })
            .min(by: { $0.range.length < $1.range.length }),
              let contentRange = node.contentRange else {
            return fallbackSelection
        }

        let contentEndSelection = state.displayRange(
            forStorageRange: NSRange(location: NSMaxRange(contentRange), length: 0)
        )
        let location = min(max(0, contentEndSelection.location), displayLength)
        let length = min(
            contentEndSelection.length,
            max(0, displayLength - location)
        )
        return NSRange(location: location, length: length)
    }

    private func displayRange(
        for fragment: NSTextLayoutFragment,
        in contentStorage: NSTextContentStorage
    ) -> NSRange? {
        let start = contentStorage.offset(
            from: contentStorage.documentRange.location,
            to: fragment.rangeInElement.location
        )
        let end = contentStorage.offset(
            from: contentStorage.documentRange.location,
            to: fragment.rangeInElement.endLocation
        )
        guard start != NSNotFound, end != NSNotFound, end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private func inactiveSourceBlockDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator _: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> [NSRange] {
        guard displayStateHasVisibleSourceReveal(displayState) else {
            return []
        }
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard usesPointerSourceBlockActivation(node),
                  node.isSourceRevealBlockWhenActive,
                  let tokenIndex = node.tokenIndex,
                  !displayState.activeTokenIndices.contains(tokenIndex),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return displayRange
        }
    }

    private func activeSourceBlockDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> [NSRange] {
        guard displayStateHasVisibleSourceReveal(displayState) else {
            return []
        }
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard usesPointerSourceBlockActivation(node),
                  node.isSourceRevealBlockWhenActive,
                  let tokenIndex = node.tokenIndex,
                  (displayState.sourceRevealTokenIndices.contains(tokenIndex)
                      || displayState.sourceRevealRanges.contains(where: {
                          NSIntersectionRange($0, node.range).length > 0
                      })),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return displayRange
        }
    }

    private func filteredSourceBlockRanges(
        _ ranges: [NSRange],
        visibleRange: NSRange?,
        hitIndex: Int,
        displayLength: Int
    ) -> [NSRange] {
        let slop = 96
        if hitIndex != NSNotFound {
            return ranges.filter { range in
                sourceBlockRange(range, contains: hitIndex)
                    || abs(range.location - hitIndex) <= slop
                    || abs(NSMaxRange(range) - hitIndex) <= slop
            }
        }
        guard let visibleRange,
              visibleRange.location != NSNotFound else {
            return ranges
        }
        let expandedLocation = max(0, visibleRange.location - slop)
        let expandedEnd = min(displayLength, NSMaxRange(visibleRange) + slop)
        let expandedVisibleRange = NSRange(
            location: expandedLocation,
            length: max(0, expandedEnd - expandedLocation)
        )
        return ranges.filter { range in
            NSIntersectionRange(range, expandedVisibleRange).length > 0
                || sourceBlockRange(range, contains: hitIndex)
                || abs(range.location - hitIndex) <= slop
                || abs(NSMaxRange(range) - hitIndex) <= slop
        }
    }

    private func sourceBlockRange(_ range: NSRange, contains index: Int) -> Bool {
        guard index != NSNotFound else { return false }
        return index >= range.location && index <= NSMaxRange(range)
    }

    private func activeNonPointerSourceRevealBlockContains(
        hitIndex: Int,
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> Bool {
        guard hitIndex != NSNotFound else { return false }
        return parsed.markup.descendants(includingSelf: true).contains { node in
            guard !usesPointerSourceBlockActivation(node),
                  node.isSourceRevealBlockWhenActive,
                  let tokenIndex = node.tokenIndex,
                  displayState.activeTokenIndices.contains(tokenIndex)
                    || coordinator.activeTokenIndices.contains(tokenIndex),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                return false
            }
            return sourceBlockRange(displayRange, contains: hitIndex)
        }
    }

    private func sourceRevealRangeIsClickCandidate(
        _ range: NSRange,
        visibleRange: NSRange?,
        hitIndices: [Int],
        displayLength: Int,
        slop: Int
    ) -> Bool {
        if hitIndices.contains(where: { index in
            index != NSNotFound
                && (
                    sourceBlockRange(range, contains: index)
                        || abs(range.location - index) <= slop
                        || abs(NSMaxRange(range) - index) <= slop
                )
        }) {
            return true
        }
        guard hitIndices.allSatisfy({ $0 == NSNotFound }),
              let visibleRange,
              visibleRange.location != NSNotFound else {
            return false
        }
        let expandedLocation = max(0, visibleRange.location - slop)
        let expandedEnd = min(displayLength, NSMaxRange(visibleRange) + slop)
        let expandedVisibleRange = NSRange(
            location: expandedLocation,
            length: max(0, expandedEnd - expandedLocation)
        )
        return NSIntersectionRange(range, expandedVisibleRange).length > 0
    }

    private func filteredSourceBlockMatches(
        _ matches: [(displayRange: NSRange, tokenIndex: Int?)],
        visibleRange: NSRange?,
        hitIndex: Int,
        displayLength: Int
    ) -> [(displayRange: NSRange, tokenIndex: Int?)] {
        let filteredRanges = Set(filteredSourceBlockRanges(
            matches.map(\.displayRange),
            visibleRange: visibleRange,
            hitIndex: hitIndex,
            displayLength: displayLength
        ).map(SourceBlockRangeKey.init))
        return matches.filter { filteredRanges.contains(SourceBlockRangeKey($0.displayRange)) }
    }

    private func sourceBlockHitCandidates(
        _ ranges: [(displayRange: NSRange, tokenIndex: Int?)],
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString
    ) -> [SourceBlockHitCandidate] {
        ranges.map { match in
            let textRect = sourceBlockTextRect(for: match.displayRange, using: bridge)
            return SourceBlockHitCandidate(
                displayRange: match.displayRange,
                tokenIndex: match.tokenIndex,
                textRect: textRect,
                hitRect: sourceBlockHitRect(
                    for: match.displayRange,
                    textContainer: textContainer,
                    bridge: bridge,
                    displayText: displayText,
                    cachedTextRect: textRect
                ),
                endHitRect: sourceBlockEndHitRect(
                    for: match.displayRange,
                    textContainer: textContainer,
                    bridge: bridge,
                    displayText: displayText,
                    cachedTextRect: textRect
                )
            )
        }
    }

    private func inactiveSourceInlineDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator _: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> [NSRange] {
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealInlineWhenActive,
                  let tokenIndex = node.tokenIndex,
                  !displayState.activeTokenIndices.contains(tokenIndex),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return displayRange
        }
    }

    private func activeSourceInlineDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> [NSRange] {
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealInlineWhenActive,
                  let tokenIndex = node.tokenIndex,
                  (displayState.activeTokenIndices.contains(tokenIndex)
                      || coordinator.activeTokenIndices.contains(tokenIndex)),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return displayRange
        }
    }

    private func sourceRevealInlineStartHitMatch(
        hitPoints: [CGPoint],
        hitIndices: [Int],
        visibleRange: NSRange?,
        displayLength: Int,
        displayState: MarkdownDisplayState,
        coordinator _: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString
    ) -> (displayRange: NSRange, sourceRange: NSRange)? {
        var best: (displayRange: NSRange, sourceRange: NSRange, distance: CGFloat)?
        for node in parsed.markup.descendants(includingSelf: true) {
            guard node.isSourceRevealInlineWhenActive,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                continue
            }
            let indexHit = hitIndices.contains { containsInlineStartHitLocation($0, in: displayRange) }
            guard indexHit,
                  sourceRevealRangeIsClickCandidate(
                      displayRange,
                      visibleRange: visibleRange,
                      hitIndices: hitIndices,
                      displayLength: displayLength,
                      slop: 96
                  ),
                  let rect = inlineSourceStartHitRect(
                      for: displayRange,
                      textContainer: textContainer,
                      bridge: bridge,
                      displayText: displayText
                  ) else {
                continue
            }
            let visualHit = containsInlineStartVisualPoint(hitPoints, in: rect)
            let verticalHit = hitPoints.contains { containsPointVertically($0, in: rect) }
            let requiresPreciseVisualHit = displayRange.length <= 1
            guard indexHit && (visualHit || (!requiresPreciseVisualHit && verticalHit)) else { continue }
            let distance = hitPoints
                .map { abs($0.y - rect.midY) }
                .min() ?? .greatestFiniteMagnitude
            if best == nil || distance < best!.distance {
                best = (displayRange, node.range, distance)
            }
        }
        return best.map { ($0.displayRange, $0.sourceRange) }
    }

    private func sourceRevealVisualHitPointCandidates(localPoint: CGPoint, viewportPoint: CGPoint) -> [CGPoint] {
        uniquePoints([viewportPoint, localPoint])
    }

    private func sourceRevealHitIndexCandidates(
        localPoint: CGPoint,
        viewportPoint: CGPoint,
        textContainer: NSTextContainer,
        bridge: LayoutBridge
    ) -> [Int] {
        let containerPoints = sourceRevealContentHitPointCandidates(localPoint: localPoint, viewportPoint: viewportPoint)
            .map { point in
                CGPoint(
                    x: point.x - textContainerOrigin.x,
                    y: point.y - textContainerOrigin.y
                )
            }

        var indices: [Int] = []
        for containerPoint in containerPoints {
            let index = bridge.characterIndex(at: containerPoint) ?? NSNotFound
            guard index != NSNotFound, !indices.contains(index) else { continue }
            indices.append(index)
        }
        return indices
    }

    private func sourceRevealContentHitPointCandidates(localPoint _: CGPoint, viewportPoint: CGPoint) -> [CGPoint] {
        guard let scrollView = enclosingScrollView else {
            return [viewportPoint]
        }
        let contentOffset = scrollView.contentView.bounds.origin
        return [
            CGPoint(x: viewportPoint.x + contentOffset.x, y: viewportPoint.y + contentOffset.y)
        ]
    }

    private func eventViewportPoint(_ event: NSEvent) -> CGPoint? {
        guard let clipView = enclosingScrollView?.contentView else { return nil }
        let pointInClipBounds = clipView.convert(event.locationInWindow, from: nil)
        return CGPoint(
            x: pointInClipBounds.x - clipView.bounds.origin.x,
            y: pointInClipBounds.y - clipView.bounds.origin.y
        )
    }

    private func uniquePoints(_ points: [CGPoint]) -> [CGPoint] {
        var unique: [CGPoint] = []
        for point in points where !unique.contains(where: { abs($0.x - point.x) < 0.5 && abs($0.y - point.y) < 0.5 }) {
            unique.append(point)
        }
        return unique
    }

    private func containsInlineStartHitLocation(_ location: Int, in range: NSRange) -> Bool {
        guard location != NSNotFound else { return false }
        return location >= range.location
            && location <= min(NSMaxRange(range), range.location + 1)
    }

    private func containsPointVertically(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard isUsableHitRect(rect) else { return false }
        let verticalTolerance = max(rect.height / 2, 44)
        return abs(point.y - rect.midY) <= verticalTolerance
    }

    private func containsInlineStartVisualPoint(_ points: [CGPoint], in rect: CGRect) -> Bool {
        guard let viewportPoint = points.first else { return false }
        if rect.contains(viewportPoint) {
            return true
        }
        return points.dropFirst().contains { point in
            if abs(point.x - viewportPoint.x) < 0.5,
               abs(point.y - viewportPoint.y) < 0.5 {
                return rect.contains(point)
            }
            return containsPointConsideringScroll(point, in: rect)
        }
    }

    private func inactiveSourceBlockDisplayRange(
        intersecting fragmentRange: NSRange,
        inactiveDisplayRanges: [NSRange]
    ) -> NSRange? {
        for displayRange in inactiveDisplayRanges {
            guard NSIntersectionRange(displayRange, fragmentRange).length > 0 else {
                continue
            }
            return displayRange
        }
        return nil
    }

    private func inlineSourceEndHitMatch(
        visualPoint: CGPoint,
        hitIndex: Int,
        displayRanges: [NSRange],
        bridge: LayoutBridge
    ) -> NSRange? {
        var best: (range: NSRange, distance: CGFloat)?
        for displayRange in displayRanges {
            guard containsInlineEndHitLocation(hitIndex, in: displayRange),
                  let rect = inlineSourceEndHitRect(for: displayRange, using: bridge),
                  let distance = nearestVerticalDistance(from: visualPoint, to: rect) else {
                continue
            }
            if best == nil || distance < best!.distance {
                best = (displayRange, distance)
            }
        }
        return best?.range
    }

    private func nearestVerticalDistance(from point: CGPoint, to rect: CGRect) -> CGFloat? {
        guard isUsableHitRect(rect) else { return nil }
        let verticalTolerance = max(rect.height / 2, 44)
        let horizontalSlop: CGFloat = 8
        guard point.x >= rect.minX - horizontalSlop,
              point.x <= rect.maxX + horizontalSlop else {
            return nil
        }
        let distance = abs(point.y - rect.midY)
        return distance <= verticalTolerance ? distance : nil
    }

    private func sourceRevealBlockDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator _: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument
    ) -> [(displayRange: NSRange, tokenIndex: Int?)] {
        guard displayStateHasVisibleSourceReveal(displayState) else {
            return []
        }
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard usesPointerSourceBlockActivation(node),
                  node.isSourceRevealBlockWhenActive,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return (displayRange, node.tokenIndex)
        }
    }

    private func displayStateHasVisibleSourceReveal(_ displayState: MarkdownDisplayState) -> Bool {
        !displayState.sourceRevealTokenIndices.isEmpty || !displayState.sourceRevealRanges.isEmpty
    }

    private func visualSourceRevealBlockHitMatch(
        visualPoint: CGPoint,
        displayState: MarkdownDisplayState,
        coordinator _: NativeTextViewCoordinator,
        parsed: NativeTextViewCoordinator.ParsedDocument,
        visibleRange: NSRange?,
        hitIndex: Int,
        bridge: LayoutBridge,
        textContainer: NSTextContainer
    ) -> (displayRange: NSRange, textRect: CGRect?, boxRect: CGRect)? {
        let eligibleTokenIndices = Set(parsed.markup.descendants(includingSelf: true).compactMap { node -> Int? in
            guard !usesPointerSourceBlockActivation(node),
                  !suppressesPointerSourceBlockActivation(node),
                  node.isSourceRevealBlockWhenActive,
                  let tokenIndex = node.tokenIndex,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  sourceRevealRangeIsClickCandidate(
                      displayRange,
                      visibleRange: visibleRange,
                      hitIndices: [hitIndex],
                      displayLength: (displayState.display as NSString).length,
                      slop: 96
                  ) else {
                return nil
            }
            return tokenIndex
        })
        guard !eligibleTokenIndices.isEmpty else { return nil }

        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let visibleWidth = enclosingScrollView?.contentView.bounds.width ?? visibleRect.width
        let blockOriginX = max(0, textContainerOrigin.x - scrollOffset.x - 4)
        let blockWidth = max(
            visibleWidth - blockOriginX - 4,
            textContainer.containerSize.width,
            1
        )
        let visibleHeight = enclosingScrollView?.contentView.bounds.height ?? visibleRect.height
        let viewportRect = CGRect(x: 0, y: 0, width: visibleWidth, height: visibleHeight)
        let visibleDisplayRange = bridge.visibleCharacterRange(in: visibleRect)
        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: displayState,
            document: parsed.document,
            layoutBridge: bridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: MarkdownViewportLayoutCoordinator.contentToViewOffset(
                    contentOffset: scrollOffset,
                    contentOrigin: textContainerOrigin
                ),
                blockOriginX: blockOriginX,
                blockWidth: blockWidth,
                lineHeight: max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), baseFont.pointSize + 4),
                expandsBlockHitArea: true,
                includeTextRect: true,
                clampOriginToZero: false,
                visibleDisplayRange: visibleDisplayRange
            )
        )

        var best: (displayRange: NSRange, textRect: CGRect?, boxRect: CGRect, rank: Int, distance: CGFloat)?
        var nearest: (displayRange: NSRange, textRect: CGRect?, boxRect: CGRect, distance: CGFloat)?
        for box in boxes {
            guard let tokenIndex = box.tokenIndex,
                  eligibleTokenIndices.contains(tokenIndex),
                  isUsableHitRect(box.boxRect) else {
                continue
            }
            let textRect = box.textRect.flatMap { isUsableHitRect($0) ? $0 : nil }
            let visibleBox = box.boxRect.intersects(viewportRect)
            let visibleText = textRect?.intersects(viewportRect) == true
            guard visibleBox || visibleText else { continue }
            let anchorRect = textRect ?? box.boxRect
            let distance = abs(visualPoint.y - anchorRect.midY)
            if nearest == nil || distance < nearest!.distance {
                nearest = (box.displayRange, textRect, box.boxRect, distance)
            }
            let textHit = textRect?.contains(visualPoint) == true
            let boxHit = box.boxRect.contains(visualPoint)
            guard textHit || boxHit else { continue }
            let candidate = (
                displayRange: box.displayRange,
                textRect: textRect,
                boxRect: box.boxRect,
                rank: textHit ? 0 : 1,
                distance: distance
            )
            if let current = best {
                if candidate.rank < current.rank
                    || (candidate.rank == current.rank && candidate.distance < current.distance) {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
        if best == nil {
            if let nearest {
                lastPointerActivationDetail = "overlayMiss point=\(formatSourceBlockDebugPoint(visualPoint)) eligible=\(eligibleTokenIndices.count) nearestDisplay=\(nearest.displayRange.location),\(nearest.displayRange.length) nearestText=\(nearest.textRect.map(formatSourceBlockDebugRect) ?? "nil") nearestBox=\(formatSourceBlockDebugRect(nearest.boxRect)) nearestDistance=\(formatSourceBlockDebugNumber(nearest.distance))"
            } else {
                lastPointerActivationDetail = "overlayMiss point=\(formatSourceBlockDebugPoint(visualPoint)) eligible=\(eligibleTokenIndices.count) nearest=nil"
            }
        }
        return best.map { ($0.displayRange, $0.textRect, $0.boxRect) }
    }

    private func formatSourceBlockDebugPoint(_ point: CGPoint) -> String {
        "\(formatSourceBlockDebugNumber(point.x)),\(formatSourceBlockDebugNumber(point.y))"
    }

    private func formatSourceBlockDebugRect(_ rect: CGRect) -> String {
        "\(formatSourceBlockDebugNumber(rect.origin.x)),\(formatSourceBlockDebugNumber(rect.origin.y)),\(formatSourceBlockDebugNumber(rect.width)),\(formatSourceBlockDebugNumber(rect.height))"
    }

    private func formatSourceBlockDebugNumber(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private func formatSourceBlockDebugOptionalNumber(_ value: CGFloat?) -> String {
        value.map(formatSourceBlockDebugNumber) ?? "nil"
    }

    private func sourceBlockClickContext(
        _ context: SourceRevealClickContext
    ) -> String {
        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        return "local=\(formatSourceBlockDebugPoint(context.localPoint)) visual=\(formatSourceBlockDebugPoint(context.visualPoint)) container=\(formatSourceBlockDebugPoint(context.containerPoint)) scroll=\(formatSourceBlockDebugPoint(scrollOffset)) hitIndex=\(context.hitIndex) caretHit=\(context.caretHitIndex) fractionHit=\(context.fractionHitIndex) fraction=\(formatSourceBlockDebugNumber(context.fraction)) displayLength=\(context.displayLength) visibleRange=\(formatSourceBlockDebugRange(context.visibleRange)) hitAttrs=\(sourceBlockHitAttributeSummary(at: context.hitIndex)) fractionAttrs=\(sourceBlockHitAttributeSummary(at: context.fractionHitIndex))"
    }

    private func sourceRevealInlineStartCandidateFilter(
        _ context: SourceRevealClickContext
    ) -> SourceRevealCandidateFilterResult {
        sourceRevealAttributesNearHit(context, radius: 4, includeInline: true, includeBlock: true)
            ? .continuePreciseHitTest
            : .skipNoNearbySourceAttributes
    }

    private func sourceBlockCandidateFilter(
        _ context: SourceRevealClickContext
    ) -> SourceRevealCandidateFilterResult {
        sourceRevealAttributesNearHit(context, radius: 8, includeInline: false, includeBlock: true)
            ? .continuePreciseHitTest
            : .skipNoNearbySourceAttributes
    }

    private func sourceRevealAttributesNearHit(
        _ context: SourceRevealClickContext,
        radius: Int,
        includeInline: Bool,
        includeBlock: Bool
    ) -> Bool {
        guard let textStorage,
              textStorage.length > 0 else {
            return true
        }
        let hitIndices = context.hitIndices.isEmpty
            ? [context.hitIndex, context.caretHitIndex, context.fractionHitIndex]
            : context.hitIndices
        let validHitIndices = hitIndices.filter { $0 != NSNotFound }
        guard !validHitIndices.isEmpty else {
            return true
        }

        for hitIndex in validHitIndices {
            let lower = max(0, hitIndex - radius)
            let upper = min(textStorage.length - 1, hitIndex + radius)
            guard lower <= upper else { continue }
            for index in lower...upper where sourceRevealAttributeMatches(
                at: index,
                in: textStorage,
                includeInline: includeInline,
                includeBlock: includeBlock
            ) {
                return true
            }
        }
        return false
    }

    private func sourceRevealAttributeMatches(
        at index: Int,
        in textStorage: NSTextStorage,
        includeInline: Bool,
        includeBlock: Bool
    ) -> Bool {
        guard index >= 0, index < textStorage.length else { return false }
        if includeBlock {
            if textStorage.attribute(.markdownCodeBlock, at: index, effectiveRange: nil) != nil {
                return true
            }
            if textStorage.attribute(.markdownSourcePreviewContainer, at: index, effectiveRange: nil) != nil {
                return true
            }
            if textStorage.attribute(.markdownSourcePreviewLabel, at: index, effectiveRange: nil) != nil {
                return true
            }
        }
        if includeInline {
            if textStorage.attribute(.wikiLinkID, at: index, effectiveRange: nil) != nil {
                return true
            }
            if textStorage.attribute(.link, at: index, effectiveRange: nil) != nil {
                return true
            }
            if let color = textStorage.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor,
               color.alphaComponent <= 0.01 {
                return true
            }
            if let font = textStorage.attribute(.font, at: index, effectiveRange: nil) as? NSFont,
               font.pointSize <= 0.5 {
                return true
            }
        }
        return false
    }

    private func sourceBlockClickContext(
        localPoint: CGPoint,
        visualPoint: CGPoint,
        containerPoint: CGPoint,
        hitIndex: Int,
        displayLength: Int,
        bridge: LayoutBridge
    ) -> String {
        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let visibleRange = bridge.visibleCharacterRange(in: visibleRect)
        var fraction: CGFloat = 0
        let fractionHitIndex = textContainer.map {
            bridge.characterIndex(
                for: containerPoint,
                in: $0,
                fractionOfDistanceBetweenInsertionPoints: &fraction
            )
        } ?? NSNotFound
        let caretHitIndex = bridge.characterIndex(at: containerPoint) ?? NSNotFound
        return "local=\(formatSourceBlockDebugPoint(localPoint)) visual=\(formatSourceBlockDebugPoint(visualPoint)) container=\(formatSourceBlockDebugPoint(containerPoint)) scroll=\(formatSourceBlockDebugPoint(scrollOffset)) hitIndex=\(hitIndex) caretHit=\(caretHitIndex) fractionHit=\(fractionHitIndex) fraction=\(formatSourceBlockDebugNumber(fraction)) displayLength=\(displayLength) visibleRange=\(formatSourceBlockDebugRange(visibleRange)) hitAttrs=\(sourceBlockHitAttributeSummary(at: hitIndex)) fractionAttrs=\(sourceBlockHitAttributeSummary(at: fractionHitIndex))"
    }

    private func sourceBlockMatchDebugDetail(
        rect: CGRect,
        textRect: CGRect?,
        clickContext: String
    ) -> String {
        "rect=\(formatSourceBlockDebugRect(rect)) textRect=\(textRect.map(formatSourceBlockDebugRect) ?? "nil") \(clickContext)"
    }

    private func sourceBlockRangeDebugSummary(_ ranges: [NSRange], bridge: LayoutBridge) -> String {
        if ranges.isEmpty { return "[]" }
        let summaries = ranges.prefix(6).map { range in
            let textRect = sourceBlockTextRect(for: range, using: bridge)
            return "\(range.location),\(range.length):text=\(textRect.map(formatSourceBlockDebugRect) ?? "nil")"
        }
        let suffix = ranges.count > summaries.count ? ",..." : ""
        return "[" + summaries.joined(separator: ";") + suffix + "]"
    }

    private func sourceBlockRangeDebugSummary(_ candidates: [SourceBlockHitCandidate]) -> String {
        if candidates.isEmpty { return "[]" }
        let summaries = candidates.prefix(6).map { candidate in
            "\(candidate.displayRange.location),\(candidate.displayRange.length):text=\(candidate.textRect.map(formatSourceBlockDebugRect) ?? "nil")"
        }
        let suffix = candidates.count > summaries.count ? ",..." : ""
        return "[" + summaries.joined(separator: ";") + suffix + "]"
    }

    private func formatSourceBlockDebugRange(_ range: NSRange?) -> String {
        guard let range else { return "nil" }
        return "\(range.location),\(range.length)"
    }

    private func sourceBlockHitAttributeSummary(at index: Int) -> String {
        guard index != NSNotFound,
              let textStorage,
              textStorage.length > 0 else {
            return "nil"
        }
        let safeIndex = min(max(0, index), textStorage.length - 1)
        var parts: [String] = []
        if let color = textStorage.attribute(.foregroundColor, at: safeIndex, effectiveRange: nil) as? NSColor {
            parts.append("fgAlpha=\(formatSourceBlockDebugNumber(color.alphaComponent))")
        }
        if let font = textStorage.attribute(.font, at: safeIndex, effectiveRange: nil) as? NSFont {
            parts.append("font=\(formatSourceBlockDebugNumber(font.pointSize))")
        }
        if textStorage.attribute(.markdownSourcePreviewContainer, at: safeIndex, effectiveRange: nil) != nil {
            parts.append("sourcePreviewContainer")
        }
        if textStorage.attribute(.markdownSourcePreviewLabel, at: safeIndex, effectiveRange: nil) != nil {
            parts.append("sourcePreviewLabel")
        }
        if textStorage.attribute(.markdownCodeBlock, at: safeIndex, effectiveRange: nil) != nil {
            parts.append("codeBlock")
        }
        return parts.isEmpty ? "[]" : "[" + parts.joined(separator: ",") + "]"
    }

    func sourceBlockTrailingBlankInfo(
        visualPoint: CGPoint,
        displayLength: Int,
        bridge: LayoutBridge
    ) -> (isTrailingBlank: Bool, contentBottomY: CGFloat?, tolerance: CGFloat) {
        let lineHeight = max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), baseFont.pointSize + 4)
        let tolerance = max(lineHeight * 0.75, 12)
        let tailLength = min(displayLength, 512)
        guard displayLength > 0,
              let contentRect = sourceBlockTextRect(
                  for: NSRange(location: displayLength - tailLength, length: tailLength),
                  using: bridge
              ) else {
            return (false, nil, tolerance)
        }
        return (visualPoint.y > contentRect.maxY + tolerance, contentRect.maxY, tolerance)
    }

    private func usesPointerSourceBlockActivation(_ node: MarkdownMarkupNode) -> Bool {
        switch node.kind {
        case .codeBlock, .mermaidBlock:
            return true
        default:
            return false
        }
    }

    private func suppressesPointerSourceBlockActivation(_ node: MarkdownMarkupNode) -> Bool {
        if case .htmlBlock = node.kind {
            return true
        }
        return false
    }

    private func containsDisplayLocation(_ location: Int, in range: NSRange) -> Bool {
        location >= range.location && location <= NSMaxRange(range)
    }

    private func containsInlineEndHitLocation(_ location: Int, in range: NSRange) -> Bool {
        guard location != NSNotFound else { return false }
        let endBandStart = max(range.location, NSMaxRange(range) - 1)
        return location >= endBandStart && location <= NSMaxRange(range)
    }

    private func visualDisplayLocation(
        for displayRange: NSRange,
        hitIndex: Int,
        visualPoint: CGPoint,
        bridge: LayoutBridge
    ) -> Int {
        if displayRange.length > 1,
           hitIndex != NSNotFound,
           containsDisplayLocation(hitIndex, in: displayRange) {
            return hitIndex
        }
        guard let textRect = sourceBlockTextRect(for: displayRange, using: bridge),
              isUsableHitRect(textRect) else {
            return displayRange.location
        }
        return visualPoint.x >= textRect.midX ? NSMaxRange(displayRange) : displayRange.location
    }

    private func visualBlockDisplayLocation(
        for displayRange: NSRange,
        hitIndex: Int,
        visualPoint: CGPoint,
        textRect: CGRect?,
        boxRect: CGRect
    ) -> Int {
        if displayRange.length > 1,
           hitIndex != NSNotFound,
           containsDisplayLocation(hitIndex, in: displayRange) {
            return hitIndex
        }
        let anchorRect = textRect.flatMap { isUsableHitRect($0) ? $0 : nil } ?? boxRect
        guard isUsableHitRect(anchorRect) else { return displayRange.location }
        return visualPoint.x >= anchorRect.midX ? NSMaxRange(displayRange) : displayRange.location
    }

    private func containsActiveEndClickLocation(
        _ location: Int,
        in range: NSRange,
        displayText: NSString
    ) -> Bool {
        if containsDisplayLocation(location, in: range)
            || location == NSMaxRange(range) + 1 {
            return true
        }
        guard displayText.length > 0,
              range.location >= 0,
              range.location < displayText.length else {
            return false
        }
        let safeLength = min(max(range.length, 0), displayText.length - range.location)
        let paragraphRange = displayText.paragraphRange(
            for: NSRange(location: range.location, length: safeLength)
        )
        return location >= range.location
            && location <= NSMaxRange(paragraphRange)
    }

    private func inlineSourceEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard displayRange.length > 0,
              var rect = viewRect(forCharacterRange: displayRange, using: bridge),
              isUsableHitRect(rect) else {
            return nil
        }

        let lineHeight = max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), rect.height)
        let height = max(rect.height, lineHeight)
        let verticalPadding: CGFloat = 12
        rect = CGRect(
            x: rect.maxX - 24,
            y: rect.midY - (height / 2) - verticalPadding,
            width: 96,
            height: height + (verticalPadding * 2)
        )
        return rect
    }

    private func inlineSourceStartHitRect(
        for displayRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString
    ) -> CGRect? {
        var rect = viewRect(forCharacterRange: displayRange, using: bridge) ?? .zero
        if !isUsableHitRect(rect) {
            let estimatedRect = estimatedSourceBlockLineRect(
                for: displayRange,
                displayText: displayText,
                textContainer: textContainer,
                bridge: bridge
            ) ?? .zero
            rect = viewRectFromTextContainerRect(estimatedRect)
        }
        guard isUsableHitRect(rect) else { return nil }

        let verticalPadding: CGFloat = 8
        let horizontalSlop: CGFloat = 18
        if displayRange.length <= 1 {
            let startX = rect.minX - horizontalSlop
            let endX = rect.midX
            return CGRect(
                x: startX,
                y: rect.minY - verticalPadding,
                width: max(8, endX - startX),
                height: rect.height + (verticalPadding * 2)
            )
        }
        return CGRect(
            x: rect.minX - horizontalSlop,
            y: rect.minY - verticalPadding,
            width: horizontalSlop + 8,
            height: rect.height + (verticalPadding * 2)
        )
    }

    private func activeInlineSourceEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard var rect = inlineSourceEndHitRect(for: displayRange, using: bridge) else {
            return nil
        }
        let visibleOriginX = visibleTextContainerOriginX()
        let visibleWidth = enclosingScrollView?.contentView.bounds.width
            ?? visibleRect.width
        let visibleEndX = max(
            visibleOriginX + visibleWidth,
            bounds.width
        ) + 48
        let startX = max(visibleOriginX, rect.minX)
        rect.origin.x = startX
        rect.size.width = max(rect.width, visibleEndX - startX)
        return rect
    }

    private func sourceBlockHitRect(
        for displayRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString,
        cachedTextRect: CGRect? = nil
    ) -> CGRect? {
        let textRect = cachedTextRect ?? sourceBlockTextRect(for: displayRange, using: bridge)
        var rect = textRect.flatMap { isUsableHitRect($0) ? $0 : nil }
            ?? viewRect(forCharacterRange: displayRange, using: bridge)
            ?? .zero
        if !isUsableHitRect(rect) {
            let estimatedRect = estimatedSourceBlockLineRect(
                for: displayRange,
                displayText: displayText,
                textContainer: textContainer,
                bridge: bridge
            ) ?? .zero
            rect = viewRectFromTextContainerRect(estimatedRect)
        }
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.height > 0 else {
            return nil
        }

        let visibleOriginX = visibleTextContainerOriginX()
        let visibleWidth = enclosingScrollView?.contentView.bounds.width
            ?? visibleRect.width
        let visibleEndX = visibleWidth + 24
        rect.origin.x = visibleOriginX
        rect.size.width = max(
            rect.width,
            visibleEndX - visibleOriginX,
            textContainer.containerSize.width
        )
        return rect.insetBy(dx: -2, dy: -6)
    }

    private func sourceBlockEndHitRect(
        for displayRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString,
        cachedTextRect: CGRect? = nil
    ) -> CGRect? {
        let textRect = cachedTextRect ?? sourceBlockTextRect(for: displayRange, using: bridge)
        var rect = textRect.flatMap { isUsableHitRect($0) ? $0 : nil }
            ?? viewRect(forCharacterRange: displayRange, using: bridge)
            ?? .zero
        if !isUsableHitRect(rect) {
            let estimatedRect = estimatedSourceBlockLineRect(
                for: displayRange,
                displayText: displayText,
                textContainer: textContainer,
                bridge: bridge
            ) ?? .zero
            rect = viewRectFromTextContainerRect(estimatedRect)
        }
        guard isUsableHitRect(rect) else { return nil }

        let visibleOriginX = visibleTextContainerOriginX()
        let visibleWidth = enclosingScrollView?.contentView.bounds.width
            ?? visibleRect.width
        let visibleEndX = max(
            visibleOriginX + visibleWidth,
            bounds.width,
            textContainer.containerSize.width
        ) + 48
        let anchorRect = textRect.map { isUsableHitRect($0) ? $0 : rect } ?? rect
        let endHitStartX = anchorRect.maxX - 24
        return CGRect(
            x: endHitStartX,
            y: anchorRect.minY - 6,
            width: max(28, visibleEndX - endHitStartX),
            height: anchorRect.height + 12
        )
    }

    private func sourceBlockTextRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        let fragments = bridge.lineFragments(for: displayRange)
        guard var unionRect = fragments.first?.usedRect else { return nil }
        for fragment in fragments.dropFirst() {
            unionRect = unionRect.union(fragment.usedRect)
        }
        return viewRectFromTextContainerRect(unionRect)
    }

    private func viewRectFromTextContainerRect(_ rect: CGRect) -> CGRect {
        var converted = rect
        converted.origin.x += textContainerOrigin.x
        converted.origin.y += textContainerOrigin.y
        if let scrollView = enclosingScrollView {
            let contentOffset = scrollView.contentView.bounds.origin
            converted.origin.x -= contentOffset.x
            converted.origin.y -= contentOffset.y
        }
        return converted
    }

    private func visibleTextContainerOriginX() -> CGFloat {
        var originX = textContainerOrigin.x
        if let scrollView = enclosingScrollView {
            originX -= scrollView.contentView.bounds.origin.x
        }
        return max(0, originX)
    }

    private func containsPointConsideringScroll(_ point: CGPoint, in rect: CGRect) -> Bool {
        if rect.contains(point) {
            return true
        }
        guard let scrollView = enclosingScrollView else {
            return false
        }
        let contentOffset = scrollView.contentView.bounds.origin
        let visiblePoint = CGPoint(
            x: point.x - contentOffset.x,
            y: point.y - contentOffset.y
        )
        return rect.contains(visiblePoint)
    }

    private func estimatedSourceBlockLineRect(
        for displayRange: NSRange,
        displayText: NSString,
        textContainer: NSTextContainer,
        bridge: LayoutBridge
    ) -> CGRect? {
        let fullRange = NSRange(location: 0, length: displayText.length)
        guard let paragraphRange = clampedParagraphRange(containing: displayRange, in: displayText) else {
            return nil
        }
        let paragraphRect = bridge.boundingRect(forCharacterRange: paragraphRange, in: textContainer)
        if isUsableHitRect(paragraphRect) {
            return paragraphRect
        }

        let lineHeight = max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), baseFont.pointSize + 4)
        let previousRect = nearestUsableParagraphRect(
            before: paragraphRange.location,
            displayText: displayText,
            fullRange: fullRange,
            textContainer: textContainer,
            bridge: bridge
        )
        let nextRect = nearestUsableParagraphRect(
            after: NSMaxRange(paragraphRange),
            displayText: displayText,
            fullRange: fullRange,
            textContainer: textContainer,
            bridge: bridge
        )

        let y: CGFloat
        switch (previousRect, nextRect) {
        case let (previous?, next?) where next.minY > previous.maxY:
            y = previous.maxY + ((next.minY - previous.maxY - lineHeight) / 2)
        case let (previous?, _):
            y = previous.maxY + lineHeight * 0.6
        case let (_, next?):
            y = max(0, next.minY - lineHeight * 1.6)
        default:
            let lineIndex = displayText.substring(with: NSRange(location: 0, length: paragraphRange.location))
                .filter { $0 == "\n" }
                .count
            y = CGFloat(lineIndex) * lineHeight
        }

        return CGRect(
            x: 0,
            y: y,
            width: max(textContainer.containerSize.width, 1),
            height: lineHeight
        )
    }

    private func nearestUsableParagraphRect(
        before location: Int,
        displayText: NSString,
        fullRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor > fullRange.location {
            let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor - 1, length: 0))
            cursor = paragraphRange.location
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                continue
            }
            let rect = bridge.boundingRect(forCharacterRange: paragraphRange, in: textContainer)
            if isUsableHitRect(rect) { return rect }
        }
        return nil
    }

    private func nearestUsableParagraphRect(
        after location: Int,
        displayText: NSString,
        fullRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor < NSMaxRange(fullRange) {
            let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor, length: 0))
            cursor = max(NSMaxRange(paragraphRange), cursor + 1)
            guard paragraphRange.length > 0,
                  paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                continue
            }
            let rect = bridge.boundingRect(forCharacterRange: paragraphRange, in: textContainer)
            if isUsableHitRect(rect) { return rect }
        }
        return nil
    }

    private func clampedParagraphRange(containing range: NSRange, in text: NSString) -> NSRange? {
        guard text.length > 0 else { return nil }
        let location = min(max(0, range.location), text.length - 1)
        let length = min(max(0, range.length), max(0, text.length - location))
        return text.paragraphRange(for: NSRange(location: location, length: length))
    }

    private func paragraphHasVisibleContent(_ range: NSRange, in text: NSString) -> Bool {
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard safeRange.length > 0 else { return false }
        return !text.substring(with: safeRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func isUsableHitRect(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
            && rect.width > 0
            && rect.height > 0
    }
}
