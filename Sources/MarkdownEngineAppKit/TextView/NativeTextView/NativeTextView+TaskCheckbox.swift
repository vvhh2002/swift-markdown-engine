//
//  NativeTextView+TaskCheckbox.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Hit-test for `[ ]` / `[x]` checkbox glyphs and toggle the underlying text
//  + `.taskCheckbox` attribute, then nudge the coordinator to restyle the
//  enclosing paragraph.
//

import AppKit
import MarkdownEngineCore

extension NativeTextView {
    func toggleTaskCheckboxIfHit(event: NSEvent) -> Bool? {
        guard let textContainer = textContainer,
              let bridge = layoutBridge,
              let storage = textStorage else { return nil }
        let fullRange = NSRange(location: 0, length: storage.length)
        if let visibleRange = bridge.visibleCharacterRange(in: visibleRect),
           NSIntersectionRange(visibleRange, fullRange).length > 0 {
            bridge.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
        } else if let textLayoutManager {
            textLayoutManager.textViewportLayoutController.layoutViewport()
        }
        let localPoint = convert(event.locationInWindow, from: nil)
        let visualPoint = taskCheckboxViewportPoint(for: event) ?? localPoint
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )

        var fraction: CGFloat = 0
        let index = bridge.characterIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )

        if selectActiveTaskListItemEndIfHit(localPoint: visualPoint, displayLocation: index, bridge: bridge) {
            return true
        }
        if activateInactiveTaskListItemEndIfHit(localPoint: visualPoint, displayLocation: index, bridge: bridge) {
            return true
        }

        guard index != NSNotFound, index < storage.length else { return nil }

        var effectiveRange = NSRange(location: 0, length: 0)
        guard storage.attribute(.taskCheckbox, at: index, effectiveRange: &effectiveRange) is Bool,
              effectiveRange.length > 0 else { return nil }
        let checkboxGlyphRange = NSRange(location: effectiveRange.location, length: 1)
        if let checkboxRect = viewRect(forCharacterRange: checkboxGlyphRange, using: bridge),
           checkboxRect.isNull == false,
           checkboxRect.isInfinite == false,
           checkboxRect.width.isFinite,
           checkboxRect.height.isFinite {
            let hitRect = CGRect(
                x: checkboxRect.minX - 6,
                y: checkboxRect.minY - 6,
                width: min(max(checkboxRect.height + 12, 28), 44),
                height: checkboxRect.height + 12
            )
            guard hitRect.contains(visualPoint) else {
                return activateTaskListItemSourceIfHitOutsideCheckbox(
                    displayLocation: effectiveRange.location,
                    localPoint: visualPoint,
                    bridge: bridge
                ) ? true : nil
            }
        }

        let nsText = storage.string as NSString
        let checkboxText = nsText.substring(with: effectiveRange)
        let usesDisplayGlyph = checkboxText == MarkdownDisplayService.checkedTaskCharacter
            || checkboxText == MarkdownDisplayService.uncheckedTaskCharacter
        guard usesDisplayGlyph
            || checkboxText.range(of: #"\[[ xX]\]"#, options: .regularExpression) != nil else {
            return nil
        }

        if let coord = delegate as? NativeTextViewCoordinator,
           coord.applyTaskCheckboxToggle(displayRange: effectiveRange, in: self) {
            return true
        }
        return true
    }

    private func taskCheckboxViewportPoint(for event: NSEvent) -> CGPoint? {
        guard let clipView = enclosingScrollView?.contentView else { return nil }
        let pointInClipBounds = clipView.convert(event.locationInWindow, from: nil)
        return CGPoint(
            x: pointInClipBounds.x - clipView.bounds.origin.x,
            y: pointInClipBounds.y - clipView.bounds.origin.y
        )
    }

    private func selectActiveTaskListItemEndIfHit(
        localPoint: CGPoint,
        displayLocation: Int,
        bridge: LayoutBridge
    ) -> Bool {
        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let displayState = coordinator.displayState,
              displayState.mode == .wysiwyg else {
            return false
        }

        let parsed = coordinator.parsedDocument(for: displayState.storage)
        for node in parsed.markup.descendants(includingSelf: true) {
            guard case .listItem(_, _, _, let checked) = node.kind,
                  checked != nil,
                  let tokenIndex = node.tokenIndex,
                  (displayState.activeTokenIndices.contains(tokenIndex)
                      || coordinator.activeTokenIndices.contains(tokenIndex)),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  let hitRect = taskListItemEndHitRect(for: displayRange, using: bridge) else {
                continue
            }
            guard containsDisplayLocation(displayLocation, in: displayRange) else {
                continue
            }
            if pointFallsInSourceEndBand(localPoint, displayRange: displayRange, bridge: bridge) {
                return selectTaskListItemSourceEnd(
                    displayRange: displayRange,
                    coordinator: coordinator
                )
            }
            if containsDisplayLocation(displayLocation, in: displayRange),
               (pointHorizontallyFallsWithinEndHit(localPoint, in: hitRect)
                   || pointFallsAfterSourceEnd(localPoint, displayRange: displayRange, bridge: bridge)) {
                return selectTaskListItemSourceEnd(
                    displayRange: displayRange,
                    coordinator: coordinator
                )
            }
            guard containsPointConsideringScroll(localPoint, in: hitRect) else {
                continue
            }

            return selectTaskListItemSourceEnd(
                displayRange: displayRange,
                coordinator: coordinator
            )
        }

        return false
    }

    private func activateInactiveTaskListItemEndIfHit(
        localPoint: CGPoint,
        displayLocation: Int,
        bridge: LayoutBridge
    ) -> Bool {
        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let displayState = coordinator.displayState,
              displayState.mode == .wysiwyg else {
            return false
        }

        let parsed = coordinator.parsedDocument(for: displayState.storage)
        let taskEndHits = parsed.markup.descendants(includingSelf: true).compactMap { node -> (displayRange: NSRange, hitRect: CGRect)? in
            guard case .listItem(_, _, _, let checked) = node.kind,
                  checked != nil,
                  let tokenIndex = node.tokenIndex,
                  !displayState.activeTokenIndices.contains(tokenIndex),
                  !coordinator.activeTokenIndices.contains(tokenIndex),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  let hitRect = taskListItemEndHitRect(for: displayRange, using: bridge) else {
                return nil
            }
            return (displayRange, hitRect)
        }
        let displayLocationHits = taskEndHits.filter {
            containsDisplayLocation(displayLocation, in: $0.displayRange)
        }

        if let directEndBandHit = displayLocationHits.first(where: {
            pointFallsInSourceEndBand(localPoint, displayRange: $0.displayRange, bridge: bridge)
        }) {
            return activateInactiveTaskListItemEnd(directEndBandHit.displayRange, coordinator: coordinator)
        }

        if let lineEndHit = displayLocationHits.first(where: {
            pointFallsInTaskLineEndBand(localPoint, displayRange: $0.displayRange, bridge: bridge)
        }) {
            return activateInactiveTaskListItemEnd(lineEndHit.displayRange, coordinator: coordinator)
        }

        if let characterHit = displayLocationHits.first(where: {
            pointHorizontallyFallsWithinEndHit(localPoint, in: $0.hitRect)
                || pointFallsAfterSourceEnd(localPoint, displayRange: $0.displayRange, bridge: bridge)
        }) {
            return activateInactiveTaskListItemEnd(characterHit.displayRange, coordinator: coordinator)
        }

        if let directHit = displayLocationHits.first(where: { containsPointConsideringScroll(localPoint, in: $0.hitRect) }) {
            return activateInactiveTaskListItemEnd(directHit.displayRange, coordinator: coordinator)
        }

        return false
    }

    private func containsDisplayLocation(_ location: Int, in range: NSRange) -> Bool {
        location != NSNotFound
            && location >= range.location
            && location <= NSMaxRange(range)
    }

    private func activateInactiveTaskListItemEnd(
        _ displayRange: NSRange,
        coordinator: NativeTextViewCoordinator
    ) -> Bool {
        coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: NSMaxRange(displayRange), length: 0),
            in: self
        )
    }

    private func sourceRevealBlockEndDirectlyContains(
        _ localPoint: CGPoint,
        excludingTaskListItems: Bool,
        parsed: NativeTextViewCoordinator.ParsedDocument,
        displayState: MarkdownDisplayState,
        bridge: LayoutBridge
    ) -> Bool {
        parsed.markup.descendants(includingSelf: true).contains { node in
            if excludingTaskListItems,
               case .listItem(_, _, _, let checked) = node.kind,
               checked != nil {
                return false
            }
            guard node.isSourceRevealBlockWhenActive,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  let hitRect = sourceRevealBlockEndHitRect(for: displayRange, using: bridge) else {
                return false
            }
            return hitRect.contains(localPoint)
        }
    }

    private func sourceRevealBlockEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard displayRange.length > 0,
              let rect = sourceEndAnchorRect(for: displayRange, using: bridge),
              rect.isNull == false,
              rect.isInfinite == false,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 0,
              rect.height > 0 else {
            return nil
        }

        let visibleWidth = enclosingScrollView?.contentView.bounds.width ?? visibleRect.width
        let visibleEndX = max(rect.maxX + 44, visibleTextEndX(forWidth: visibleWidth))
        let endHitStartX = rect.maxX - 24
        return CGRect(
            x: endHitStartX,
            y: rect.minY - 8,
            width: max(28, visibleEndX - endHitStartX),
            height: rect.height + 32
        )
    }

    private func activateTaskListItemSourceIfHitOutsideCheckbox(
        displayLocation: Int,
        localPoint: CGPoint,
        bridge: LayoutBridge
    ) -> Bool {
        guard let coordinator = delegate as? NativeTextViewCoordinator,
              let displayState = coordinator.displayState,
              displayState.mode == .wysiwyg else {
            return false
        }

        let parsed = coordinator.parsedDocument(for: displayState.storage)
        for node in parsed.markup.descendants(includingSelf: true) {
            guard case .listItem(_, _, _, let checked) = node.kind,
                  checked != nil,
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                  displayLocation >= displayRange.location,
                  displayLocation <= NSMaxRange(displayRange) else {
                continue
            }

            let activationLocation: Int
            if let itemRect = viewRect(forCharacterRange: displayRange, using: bridge),
               itemRect.isNull == false,
               itemRect.isInfinite == false,
               itemRect.width.isFinite,
               itemRect.height.isFinite,
               localPoint.x >= itemRect.maxX {
                activationLocation = NSMaxRange(displayRange)
            } else {
                activationLocation = min(max(displayLocation, displayRange.location), NSMaxRange(displayRange))
            }

            if coordinator.activateWYSIWYGSourceBlockForEditing(
                displayRange: NSRange(location: activationLocation, length: 0),
                in: self
            ) {
                return true
            }

            if let tokenIndex = node.tokenIndex,
               (displayState.activeTokenIndices.contains(tokenIndex)
                   || coordinator.activeTokenIndices.contains(tokenIndex)),
               activationLocation >= NSMaxRange(displayRange) {
                return selectTaskListItemSourceEnd(
                    displayRange: displayRange,
                    coordinator: coordinator
                )
            }
        }

        return false
    }

    private func selectTaskListItemSourceEnd(
        displayRange: NSRange,
        coordinator: NativeTextViewCoordinator
    ) -> Bool {
        let textLength = (string as NSString).length
        let selection = NSRange(
            location: min(NSMaxRange(displayRange), textLength),
            length: 0
        )
        window?.makeFirstResponder(self)
        coordinator.isProgrammaticEdit = true
        defer { coordinator.isProgrammaticEdit = false }
        setSelectedRangeIfNeeded(selection)
        coordinator.previousCaretLocation = selection.location
        return true
    }

    private func taskListItemEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard displayRange.length > 0 else {
            return nil
        }
        var rect = sourceEndAnchorRect(for: displayRange, using: bridge) ?? .zero
        if rect.isNull
            || rect.isInfinite
            || !rect.width.isFinite
            || !rect.height.isFinite
            || rect.width <= 0
            || rect.height <= 0 {
            let paragraphRange = (string as NSString).paragraphRange(for: displayRange)
            rect = viewRect(forCharacterRange: paragraphRange, using: bridge) ?? .zero
        }
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 0,
              rect.height > 0 else {
            return nil
        }

        let visibleWidth = enclosingScrollView?.contentView.bounds.width ?? visibleRect.width
        let visibleEndX = max(rect.maxX + 44, visibleTextEndX(forWidth: visibleWidth))
        let endHitStartX = rect.maxX - 24
        rect = CGRect(
            x: endHitStartX,
            y: rect.minY - 8,
            width: max(28, visibleEndX - endHitStartX),
            height: rect.height + 32
        )
        return rect
    }

    private func sourceEndAnchorRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        let displayText = string as NSString
        let displayLength = displayText.length
        let lower = min(max(displayRange.location, 0), displayLength)
        var cursor = min(max(NSMaxRange(displayRange), lower), displayLength)
        while cursor > lower {
            let candidate = NSRange(location: cursor - 1, length: 1)
            let value = displayText.substring(with: candidate)
            cursor -= 1
            guard value != "\n", value != "\r" else {
                continue
            }
            if let rect = viewRect(forCharacterRange: candidate, using: bridge),
               rect.isNull == false,
               rect.isInfinite == false,
               rect.width.isFinite,
               rect.height.isFinite,
               rect.width > 0,
               rect.height > 0 {
                if rect.width > max(baseFont.pointSize * 3, 40),
                   let estimated = estimatedSourceEndAnchorRect(for: displayRange, using: bridge) {
                    return estimated
                }
                return rect
            }
        }
        if let estimated = estimatedSourceEndAnchorRect(for: displayRange, using: bridge) {
            return estimated
        }
        return viewRect(forCharacterRange: displayRange, using: bridge)
    }

    private func estimatedSourceEndAnchorRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        let displayText = string as NSString
        let displayLength = displayText.length
        guard displayLength > 0,
              displayRange.location >= 0,
              displayRange.location < displayLength else {
            return nil
        }

        let paragraphRange = displayText.paragraphRange(
            for: NSRange(
                location: displayRange.location,
                length: min(max(displayRange.length, 0), displayLength - displayRange.location)
            )
        )
        let lineStart = max(paragraphRange.location, displayRange.location)
        let lineEnd = min(NSMaxRange(displayRange), NSMaxRange(paragraphRange), displayLength)
        guard lineEnd > lineStart else { return nil }

        let linePrefix = displayText.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart))
        let attributes: [NSAttributedString.Key: Any] = [.font: baseFont]
        let measuredWidth = ceil((linePrefix as NSString).size(withAttributes: attributes).width)
        let lineAnchorRange = NSRange(location: lineStart, length: min(1, displayLength - lineStart))
        let lineRect = viewRect(forCharacterRange: lineAnchorRange, using: bridge)
            ?? viewRect(forCharacterRange: paragraphRange, using: bridge)
        guard let lineRect,
              lineRect.isNull == false,
              lineRect.isInfinite == false,
              lineRect.origin.x.isFinite,
              lineRect.origin.y.isFinite,
              lineRect.height.isFinite,
              lineRect.height > 0 else {
            return nil
        }

        let height = max(lineRect.height, baseFont.pointSize + 4)
        return CGRect(
            x: lineRect.minX + measuredWidth,
            y: lineRect.midY - (height / 2),
            width: 1,
            height: height
        )
    }

    private func visibleTextEndX(forWidth visibleWidth: CGFloat) -> CGFloat {
        let contentOffsetX = enclosingScrollView?.contentView.bounds.origin.x ?? 0
        let containerWidth = textContainer?.containerSize.width ?? 0
        return max(
            visibleWidth,
            bounds.width,
            containerWidth,
            textContainerOrigin.x - contentOffsetX + visibleWidth
        ) + 48
    }

    private func containsPointConsideringScroll(_ point: CGPoint, in rect: CGRect) -> Bool {
        rect.contains(point)
    }

    private func pointHorizontallyFallsWithinEndHit(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.origin.x.isFinite,
              rect.width.isFinite,
              rect.width > 0 else {
            return false
        }

        return point.x >= rect.minX - 8 && point.x <= rect.maxX + 8
    }

    private func pointFallsAfterSourceEnd(
        _ point: CGPoint,
        displayRange: NSRange,
        bridge: LayoutBridge
    ) -> Bool {
        guard let anchorRect = sourceEndAnchorRect(for: displayRange, using: bridge),
              anchorRect.isNull == false,
              anchorRect.isInfinite == false,
              anchorRect.origin.x.isFinite,
              anchorRect.width.isFinite,
              anchorRect.width > 0 else {
            return false
        }

        return point.x >= anchorRect.maxX - 8
    }

    private func pointFallsInTaskLineEndBand(
        _ point: CGPoint,
        displayRange: NSRange,
        bridge: LayoutBridge
    ) -> Bool {
        guard let lineRect = viewRect(forCharacterRange: displayRange, using: bridge),
              lineRect.isNull == false,
              lineRect.isInfinite == false,
              lineRect.origin.x.isFinite,
              lineRect.origin.y.isFinite,
              lineRect.width.isFinite,
              lineRect.height.isFinite,
              lineRect.width > 0,
              lineRect.height > 0 else {
            return false
        }

        let verticalTolerance = max(lineRect.height / 2, 24)
        guard abs(point.y - lineRect.midY) <= verticalTolerance else {
            return false
        }
        let visibleWidth = enclosingScrollView?.contentView.bounds.width ?? visibleRect.width
        let visibleEndX = max(lineRect.maxX + 44, visibleTextEndX(forWidth: visibleWidth))
        return point.x >= lineRect.maxX - 16 && point.x <= visibleEndX + 8
    }

    private func pointFallsInSourceEndBand(
        _ point: CGPoint,
        displayRange: NSRange,
        bridge: LayoutBridge
    ) -> Bool {
        guard let anchorRect = sourceEndAnchorRect(for: displayRange, using: bridge),
              anchorRect.isNull == false,
              anchorRect.isInfinite == false,
              anchorRect.origin.x.isFinite,
              anchorRect.origin.y.isFinite,
              anchorRect.width.isFinite,
              anchorRect.height.isFinite,
              anchorRect.width > 0,
              anchorRect.height > 0 else {
            return false
        }

        let verticalTolerance = max(anchorRect.height / 2, 44)
        guard abs(point.y - anchorRect.midY) <= verticalTolerance else {
            return false
        }
        return pointFallsAfterSourceEnd(point, displayRange: displayRange, bridge: bridge)
    }

}
