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

extension NativeTextView {
    func activateWYSIWYGCodeBlockIfHit(event: NSEvent) -> Bool {
        guard event.clickCount <= 1,
              !event.modifierFlags.contains(.shift),
              configuration.editingMode == .wysiwyg else {
            return false
        }

        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let state = coordinator.displayState,
              state.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer,
              let textLayoutManager,
              let textContentStorage else {
            sourceBlockActivationLogger.debug("Source block click skipped: editor state is unavailable")
            return false
        }

        let fullRange = NSRange(location: 0, length: textStorage?.length ?? string.utf16.count)
        if let visibleRange = bridge.visibleCharacterRange(in: visibleRect),
           NSIntersectionRange(visibleRange, fullRange).length > 0 {
            bridge.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
        } else {
            bridge.ensureLayout(for: NSRange(location: min(selectedRange().location, fullRange.length), length: 0))
        }

        let localPoint = convert(event.locationInWindow, from: nil)
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )

        let activeInlineRanges = activeSourceInlineDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        if let displayRange = activeInlineRanges.first(where: {
            guard let rect = activeInlineSourceEndHitRect(for: $0, using: bridge) else { return false }
            return containsPointConsideringScroll(localPoint, in: rect)
        }) {
            return selectActiveSourceEnd(
                displayRange: displayRange,
                coordinator: coordinator,
                reason: "active-inline-end-visual-rect"
            )
        }

        let activeBlockRanges = activeSourceBlockDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        if let displayRange = activeBlockRanges.first(where: {
            guard let rect = sourceBlockEndHitRect(
                for: $0,
                textContainer: textContainer,
                bridge: bridge,
                displayText: state.display as NSString
            ) else { return false }
            return containsPointConsideringScroll(localPoint, in: rect)
        }) {
            return selectActiveSourceEnd(
                displayRange: displayRange,
                coordinator: coordinator,
                reason: "active-block-end-visual-rect"
            )
        }

        let inactiveInlineRanges = inactiveSourceInlineDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        if let displayRange = inlineSourceEndHitMatch(
            localPoint: localPoint,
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

        let allBlockRanges = sourceRevealBlockDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        if let match = allBlockRanges.first(where: {
            guard let rect = sourceBlockEndHitRect(
                for: $0.displayRange,
                textContainer: textContainer,
                bridge: bridge,
                displayText: state.display as NSString
            ) else { return false }
            return containsPointConsideringScroll(localPoint, in: rect)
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

        var fraction: CGFloat = 0
        let hitIndex = bridge.characterIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )

        let inactiveRanges = inactiveSourceBlockDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        sourceBlockActivationLogger.debug(
            "Source block click hit-test. hitIndex=\(hitIndex, privacy: .public), point=(\(localPoint.x, privacy: .public), \(localPoint.y, privacy: .public)), inactiveRanges=\(inactiveRanges.count, privacy: .public)"
        )
        if hitIndex != NSNotFound,
           let displayRange = inactiveRanges.first(where: { containsDisplayLocation(hitIndex, in: $0) }),
           activateInactiveSourceBlock(
               displayRange: displayRange,
               hitIndex: hitIndex,
               coordinator: coordinator,
               reason: "character-index"
           ) {
            return true
        }

        if let displayRange = inactiveRanges.first(where: {
            guard let rect = sourceBlockEndHitRect(
                for: $0,
                textContainer: textContainer,
                bridge: bridge,
                displayText: state.display as NSString
            ) else { return false }
            return containsPointConsideringScroll(localPoint, in: rect)
        }),
           activateInactiveSourceBlock(
               displayRange: displayRange,
               hitIndex: NSMaxRange(displayRange),
               coordinator: coordinator,
               reason: "block-end-visual-rect"
           ) {
            return true
        }

        if let displayRange = inactiveRanges.first(where: {
            guard let rect = sourceBlockHitRect(
                for: $0,
                textContainer: textContainer,
                bridge: bridge,
                displayText: state.display as NSString
            ) else { return false }
            return containsPointConsideringScroll(localPoint, in: rect)
        }),
           activateInactiveSourceBlock(
               displayRange: displayRange,
               hitIndex: hitIndex,
               coordinator: coordinator,
               reason: "visual-rect"
           ) {
            return true
        }

        guard let fragment = textLayoutManager.textLayoutFragment(for: containerPoint),
              let fragmentRange = displayRange(for: fragment, in: textContentStorage),
              let displayRange = inactiveSourceBlockDisplayRange(
                  intersecting: fragmentRange,
                  inactiveDisplayRanges: inactiveRanges
              ) else {
            sourceBlockActivationLogger.debug(
                "Source block click missed inactive ranges. hitIndex=\(hitIndex, privacy: .public), point=(\(localPoint.x, privacy: .public), \(localPoint.y, privacy: .public))"
            )
            return false
        }

        return activateInactiveSourceBlock(
            displayRange: displayRange,
            hitIndex: hitIndex,
            coordinator: coordinator,
            reason: "layout-fragment"
        )
    }

    private func activateInactiveSourceBlock(
        displayRange: NSRange,
        hitIndex: Int,
        coordinator: NativeTextViewCoordinator,
        reason: String
    ) -> Bool {
        let lower = displayRange.location
        let upper = max(lower, NSMaxRange(displayRange))
        let displayLocation = hitIndex == NSNotFound
            ? lower
            : min(max(hitIndex, lower), upper)
        let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: displayLocation, length: 0),
            in: self
        )
        sourceBlockActivationLogger.debug(
            "Source block click \(activated ? "activated" : "rejected", privacy: .public) via \(reason, privacy: .public). displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), displayLocation=\(displayLocation, privacy: .public), hitIndex=\(hitIndex, privacy: .public)"
        )
        return activated
    }

    private func selectActiveSourceEnd(
        displayRange: NSRange,
        coordinator: NativeTextViewCoordinator,
        reason: String
    ) -> Bool {
        let textLength = (string as NSString).length
        let location = min(max(0, NSMaxRange(displayRange)), textLength)
        let selection = NSRange(location: location, length: 0)
        window?.makeFirstResponder(self)
        coordinator.isProgrammaticEdit = true
        defer { coordinator.isProgrammaticEdit = false }
        setSelectedRange(selection)
        coordinator.previousCaretLocation = selection.location
        sourceBlockActivationLogger.debug(
            "Source block click selected active source end via \(reason, privacy: .public). displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public))"
        )
        return true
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
        coordinator: NativeTextViewCoordinator
    ) -> [NSRange] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealBlockWhenActive,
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
        coordinator: NativeTextViewCoordinator
    ) -> [NSRange] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealBlockWhenActive,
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

    private func inactiveSourceInlineDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> [NSRange] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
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
        coordinator: NativeTextViewCoordinator
    ) -> [NSRange] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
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
        localPoint: CGPoint,
        displayRanges: [NSRange],
        bridge: LayoutBridge
    ) -> NSRange? {
        var best: (range: NSRange, distance: CGFloat)?
        for displayRange in displayRanges {
            guard let rect = inlineSourceEndHitRect(for: displayRange, using: bridge),
                  let distance = nearestVerticalDistance(from: localPoint, to: rect) else {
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
        let candidates: [CGPoint]
        if let scrollView = enclosingScrollView {
            let offset = scrollView.contentView.bounds.origin
            candidates = [
                point,
                CGPoint(x: point.x + offset.x, y: point.y + offset.y),
                CGPoint(x: point.x - offset.x, y: point.y - offset.y)
            ]
        } else {
            candidates = [point]
        }
        let horizontalSlop: CGFloat = 8
        let distances = candidates.compactMap { candidate -> CGFloat? in
            guard candidate.x >= rect.minX - horizontalSlop,
                  candidate.x <= rect.maxX + horizontalSlop else {
                return nil
            }
            let distance = abs(candidate.y - rect.midY)
            return distance <= verticalTolerance ? distance : nil
        }
        return distances.min()
    }

    private func sourceRevealBlockDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> [(displayRange: NSRange, tokenIndex: Int?)] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
        return parsed.markup.descendants(includingSelf: true).compactMap { node in
            guard node.isSourceRevealBlockWhenActive,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayRange.length > 0 else {
                return nil
            }
            return (displayRange, node.tokenIndex)
        }
    }

    private func containsDisplayLocation(_ location: Int, in range: NSRange) -> Bool {
        location >= range.location && location <= NSMaxRange(range)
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

    private func activeInlineSourceEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard var rect = inlineSourceEndHitRect(for: displayRange, using: bridge) else {
            return nil
        }
        rect.size.width = max(rect.width, 96)
        return rect
    }

    private func sourceBlockHitRect(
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

        let visibleOriginX = visibleTextContainerOriginX()
        let visibleWidth = enclosingScrollView?.contentView.bounds.width
            ?? visibleRect.width
        let visibleEndX = max(
            visibleOriginX + visibleWidth,
            bounds.width,
            textContainer.containerSize.width
        ) + 48
        let endHitStartX = rect.maxX - 24
        return CGRect(
            x: endHitStartX,
            y: rect.minY - 6,
            width: max(28, visibleEndX - endHitStartX),
            height: rect.height + 12
        )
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

        let offset = scrollView.contentView.bounds.origin
        let plusOffset = CGPoint(x: point.x + offset.x, y: point.y + offset.y)
        if rect.contains(plusOffset) {
            return true
        }

        let minusOffset = CGPoint(x: point.x - offset.x, y: point.y - offset.y)
        return rect.contains(minusOffset)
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
            y: max(0, y),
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
