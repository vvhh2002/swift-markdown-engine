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

        if selectActiveTaskListItemEndIfHit(localPoint: localPoint, displayLocation: index, bridge: bridge) {
            return true
        }
        if activateInactiveTaskListItemEndIfHit(localPoint: localPoint, displayLocation: index, bridge: bridge) {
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
            guard hitRect.contains(localPoint) else {
                return activateTaskListItemSourceIfHitOutsideCheckbox(
                    displayLocation: effectiveRange.location,
                    localPoint: localPoint,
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
            if containsDisplayLocation(displayLocation, in: displayRange),
               pointHorizontallyFallsWithinEndHit(localPoint, in: hitRect) {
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

        if let characterHit = taskEndHits.first(where: {
            containsDisplayLocation(displayLocation, in: $0.displayRange)
                && pointHorizontallyFallsWithinEndHit(localPoint, in: $0.hitRect)
        }) {
            return activateInactiveTaskListItemEnd(characterHit.displayRange, coordinator: coordinator)
        }

        if let directHit = taskEndHits.first(where: { containsPointConsideringScroll(localPoint, in: $0.hitRect) }) {
            return activateInactiveTaskListItemEnd(directHit.displayRange, coordinator: coordinator)
        }

        guard !sourceRevealBlockEndDirectlyContains(
            localPoint,
            excludingTaskListItems: true,
            parsed: parsed,
            displayState: displayState,
            bridge: bridge
        ) else {
            return false
        }

        guard let scrollAdjustedHit = nearestTaskListItemEndHit(
            localPoint: localPoint,
            candidates: taskEndHits
        ) else {
            return false
        }

        return activateInactiveTaskListItemEnd(scrollAdjustedHit, coordinator: coordinator)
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
            return containsPointConsideringScroll(localPoint, in: hitRect)
        }
    }

    private func nearestTaskListItemEndHit(
        localPoint: CGPoint,
        candidates: [(displayRange: NSRange, hitRect: CGRect)]
    ) -> NSRange? {
        var best: (displayRange: NSRange, distance: CGFloat)?
        for candidate in candidates {
            guard let distance = nearestVerticalDistance(from: localPoint, to: candidate.hitRect) else {
                continue
            }
            if best == nil || distance < best!.distance {
                best = (candidate.displayRange, distance)
            }
        }
        return best?.displayRange
    }

    private func sourceRevealBlockEndHitRect(
        for displayRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        guard displayRange.length > 0,
              let rect = viewRect(forCharacterRange: displayRange, using: bridge),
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
        setSelectedRange(selection)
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
        var rect = viewRect(forCharacterRange: displayRange, using: bridge) ?? .zero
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

    private func pointHorizontallyFallsWithinEndHit(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.origin.x.isFinite,
              rect.width.isFinite,
              rect.width > 0 else {
            return false
        }

        let candidates: [CGFloat]
        if let scrollView = enclosingScrollView {
            let offsetX = scrollView.contentView.bounds.origin.x
            candidates = [point.x, point.x + offsetX, point.x - offsetX]
        } else {
            candidates = [point.x]
        }
        return candidates.contains { x in
            x >= rect.minX - 8 && x <= rect.maxX + 8
        }
    }

    private func nearestVerticalDistance(from point: CGPoint, to rect: CGRect) -> CGFloat? {
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.origin.x.isFinite,
              rect.origin.y.isFinite,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 0,
              rect.height > 0 else {
            return nil
        }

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
        let visibleWidth = enclosingScrollView?.contentView.bounds.width ?? visibleRect.width
        let visibleEndX = max(rect.maxX, visibleTextEndX(forWidth: visibleWidth))
        let verticalTolerance = max(rect.height / 2, 44)
        let distances = candidates.compactMap { candidate -> CGFloat? in
            guard candidate.x >= rect.minX - horizontalSlop,
                  candidate.x <= visibleEndX + horizontalSlop else {
                return nil
            }
            let distance = abs(candidate.y - rect.midY)
            return distance <= verticalTolerance ? distance : nil
        }
        return distances.min()
    }
}
