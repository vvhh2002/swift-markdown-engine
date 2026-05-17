//
//  NativeTextView+CodeBlockActivation.swift
//  MarkdownEngine
//
//  Click handling for inactive WYSIWYG fenced code blocks.
//

import AppKit
import MarkdownEngineCore
import OSLog

private let codeBlockActivationLogger = Logger(
    subsystem: "MarkdownEngineAppKit",
    category: "CodeBlockActivation"
)

extension NativeTextView {
    func activateWYSIWYGCodeBlockIfHit(event: NSEvent) -> Bool {
        guard event.clickCount == 1,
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
            codeBlockActivationLogger.debug("Code block click skipped: editor state is unavailable")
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

        let inactiveRanges = inactiveCodeBlockDisplayRanges(
            displayState: state,
            coordinator: coordinator
        )
        codeBlockActivationLogger.debug(
            "Code block click hit-test. hitIndex=\(hitIndex, privacy: .public), point=(\(localPoint.x, privacy: .public), \(localPoint.y, privacy: .public)), inactiveRanges=\(inactiveRanges.count, privacy: .public)"
        )
        if hitIndex != NSNotFound,
           let displayRange = inactiveRanges.first(where: { containsDisplayLocation(hitIndex, in: $0) }),
           activateInactiveCodeBlock(
               displayRange: displayRange,
               hitIndex: hitIndex,
               coordinator: coordinator,
               reason: "character-index"
           ) {
            return true
        }

        if let displayRange = inactiveRanges.first(where: {
            guard let rect = codeBlockHitRect(
                for: $0,
                textContainer: textContainer,
                bridge: bridge
            ) else { return false }
            return rect.contains(localPoint)
        }),
           activateInactiveCodeBlock(
               displayRange: displayRange,
               hitIndex: hitIndex,
               coordinator: coordinator,
               reason: "visual-rect"
           ) {
            return true
        }

        guard let fragment = textLayoutManager.textLayoutFragment(for: containerPoint),
              let fragmentRange = displayRange(for: fragment, in: textContentStorage),
              let displayRange = inactiveCodeBlockDisplayRange(
                  intersecting: fragmentRange,
                  inactiveDisplayRanges: inactiveRanges
              ) else {
            codeBlockActivationLogger.debug(
                "Code block click missed inactive ranges. hitIndex=\(hitIndex, privacy: .public), point=(\(localPoint.x, privacy: .public), \(localPoint.y, privacy: .public))"
            )
            return false
        }

        return activateInactiveCodeBlock(
            displayRange: displayRange,
            hitIndex: hitIndex,
            coordinator: coordinator,
            reason: "layout-fragment"
        )
    }

    private func activateInactiveCodeBlock(
        displayRange: NSRange,
        hitIndex: Int,
        coordinator: NativeTextViewCoordinator,
        reason: String
    ) -> Bool {
        let lower = displayRange.location
        let upper = max(lower, NSMaxRange(displayRange) - 1)
        let displayLocation = hitIndex == NSNotFound
            ? lower
            : min(max(hitIndex, lower), upper)
        let activated = coordinator.activateWYSIWYGCodeBlockForEditing(
            displayRange: NSRange(location: displayLocation, length: 0),
            in: self
        )
        codeBlockActivationLogger.debug(
            "Code block click \(activated ? "activated" : "rejected", privacy: .public) via \(reason, privacy: .public). displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), displayLocation=\(displayLocation, privacy: .public), hitIndex=\(hitIndex, privacy: .public)"
        )
        return activated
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

    private func inactiveCodeBlockDisplayRanges(
        displayState: MarkdownDisplayState,
        coordinator: NativeTextViewCoordinator
    ) -> [NSRange] {
        let parsed = coordinator.parsedDocument(for: displayState.storage)
        return parsed.tokens.enumerated().compactMap { index, token in
            guard token.kind == .codeBlock,
                  !displayState.activeTokenIndices.contains(index),
                  let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: token.range),
                  displayRange.length > 0 else {
                return nil
            }
            return displayRange
        }
    }

    private func inactiveCodeBlockDisplayRange(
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

    private func containsDisplayLocation(_ location: Int, in range: NSRange) -> Bool {
        location >= range.location && location < NSMaxRange(range)
    }

    private func codeBlockHitRect(
        for displayRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge
    ) -> CGRect? {
        var rect = bridge.boundingRect(forCharacterRange: displayRange, in: textContainer)
        guard rect.isNull == false,
              rect.isInfinite == false,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.height > 0 else {
            return nil
        }

        rect.origin.x = textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        rect.size.width = textContainer.containerSize.width
        return rect.insetBy(dx: -2, dy: -6)
    }
}
