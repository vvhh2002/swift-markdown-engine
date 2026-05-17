//
//  NativeTextView+CodeBlockActivation.swift
//  MarkdownEngine
//
//  Click handling for inactive WYSIWYG fenced code blocks.
//

import AppKit
import MarkdownEngineCore

extension NativeTextView {
    func activateWYSIWYGCodeBlockIfHit(event: NSEvent) -> Bool {
        guard event.clickCount == 1,
              !event.modifierFlags.contains(.shift),
              configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator,
              let state = coordinator.displayState,
              state.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer,
              let textLayoutManager,
              let textContentStorage else {
            return false
        }

        let localPoint = convert(event.locationInWindow, from: nil)
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )

        var fraction: CGFloat = 0
        let hitIndex = bridge.characterIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        if hitIndex != NSNotFound,
           hitIndex < (textStorage?.length ?? 0),
           textStorage?.attribute(.markdownCodeBlock, at: hitIndex, effectiveRange: nil) != nil,
           coordinator.activateWYSIWYGCodeBlockForEditing(
               displayRange: NSRange(location: hitIndex, length: 0),
               in: self
           ) {
            return true
        }

        guard let fragment = textLayoutManager.textLayoutFragment(for: containerPoint),
              let fragmentRange = displayRange(for: fragment, in: textContentStorage),
              fragmentRange.location < (textStorage?.length ?? 0),
              textStorage?.attribute(.markdownCodeBlock, at: fragmentRange.location, effectiveRange: nil) != nil,
              let displayRange = inactiveCodeBlockDisplayRange(
                  intersecting: fragmentRange,
                  displayState: state,
                  coordinator: coordinator
              ) else {
            return false
        }

        let lower = displayRange.location
        let upper = max(lower, NSMaxRange(displayRange) - 1)
        let displayLocation = hitIndex == NSNotFound
            ? lower
            : min(max(hitIndex, lower), upper)
        return coordinator.activateWYSIWYGCodeBlockForEditing(
            displayRange: NSRange(location: displayLocation, length: 0),
            in: self
        )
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

    private func inactiveCodeBlockDisplayRange(
        intersecting fragmentRange: NSRange,
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> NSRange? {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
        for (index, token) in parsed.tokens.enumerated() where token.kind == .codeBlock {
            guard !displayState.activeTokenIndices.contains(index),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: token.range),
                  NSIntersectionRange(displayRange, fragmentRange).length > 0 else {
                continue
            }
            return displayRange
        }
        return nil
    }
}
