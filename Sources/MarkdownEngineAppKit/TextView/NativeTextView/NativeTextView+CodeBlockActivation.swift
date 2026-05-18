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
            sourceBlockActivationLogger.debug("Source block click skipped: editor state is unavailable")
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
            guard let rect = sourceBlockHitRect(
                for: $0,
                textContainer: textContainer,
                bridge: bridge,
                displayText: state.display as NSString
            ) else { return false }
            return rect.contains(localPoint)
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
        let upper = max(lower, NSMaxRange(displayRange) - 1)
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

    private func containsDisplayLocation(_ location: Int, in range: NSRange) -> Bool {
        location >= range.location && location < NSMaxRange(range)
    }

    private func sourceBlockHitRect(
        for displayRange: NSRange,
        textContainer: NSTextContainer,
        bridge: LayoutBridge,
        displayText: NSString
    ) -> CGRect? {
        var rect = bridge.boundingRect(forCharacterRange: displayRange, in: textContainer)
        if !isUsableHitRect(rect) {
            rect = estimatedSourceBlockLineRect(
                for: displayRange,
                displayText: displayText,
                textContainer: textContainer,
                bridge: bridge
            ) ?? .zero
        }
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
