//
//  NativeTextView+PointerHitContext.swift
//  MarkdownEngine
//
//  Shared pointer hit-test context for WYSIWYG click hot paths.
//

import AppKit

struct PointerTextHitContext {
    let windowPoint: CGPoint
    let localPoint: CGPoint
    let clipPoint: CGPoint?
    let viewportPoint: CGPoint?
    let visualPoint: CGPoint
    let containerPoint: CGPoint
    let viewportContentPoint: CGPoint?
    let scrollOffset: CGPoint
    let fractionHitIndex: Int
    let caretHitIndex: Int
    let nearestCaretIndex: Int
    let viewportFractionHitIndex: Int
    let viewportCaretHitIndex: Int
    let fraction: CGFloat
    let viewportFraction: CGFloat
    let hitIndices: [Int]
    let visibleRange: NSRange?
    let displayLength: Int
    let displayText: NSString

    var chosenDisplayIndex: Int {
        if nearestCaretIndex != NSNotFound { return nearestCaretIndex }
        if caretHitIndex != NSNotFound { return caretHitIndex }
        return fractionHitIndex
    }
}

extension NativeTextView {
    func makePointerTextHitContext(
        event: NSEvent,
        includeHitTesting: Bool = true
    ) -> PointerTextHitContext? {
        makePointerTextHitContext(
            windowPoint: event.locationInWindow,
            includeHitTesting: includeHitTesting
        )
    }

    func makePointerTextHitContext(
        windowPoint: NSPoint,
        includeHitTesting: Bool = true
    ) -> PointerTextHitContext? {
        let localPoint = pointerContentPoint(forWindowPoint: windowPoint)
        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let clipPoint = enclosingScrollView?.contentView.convert(windowPoint, from: nil)
        let viewportPoint = clipPoint.map {
            CGPoint(x: $0.x - scrollOffset.x, y: $0.y - scrollOffset.y)
        }
        let visualPoint = viewportPoint ?? localPoint
        let containerPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )
        let viewportContentPoint = viewportPoint.map {
            CGPoint(x: $0.x - textContainerOrigin.x, y: $0.y - textContainerOrigin.y)
        }

        let displayText: NSString = {
            if configuration.editingMode == .wysiwyg,
               let state = (delegate as? NativeTextViewCoordinator)?.displayState,
               state.mode == .wysiwyg {
                return state.display as NSString
            }
            return string as NSString
        }()
        let displayLength = displayText.length

        var fraction: CGFloat = 0
        var viewportFraction: CGFloat = 0
        let fractionHitIndex: Int
        let caretHitIndex: Int
        let nearestCaretIndex: Int
        let viewportFractionHitIndex: Int
        let viewportCaretHitIndex: Int
        let visibleRange: NSRange?

        if includeHitTesting, let layoutBridge, let textContainer {
            visibleRange = layoutBridge.visibleDisplayRange(in: visibleRect)
            fractionHitIndex = layoutBridge.characterIndex(
                for: containerPoint,
                in: textContainer,
                fractionOfDistanceBetweenInsertionPoints: &fraction
            )
            caretHitIndex = layoutBridge.characterIndex(at: containerPoint) ?? NSNotFound
            nearestCaretIndex = layoutBridge.nearestCaretIndex(at: containerPoint) ?? NSNotFound
            if let viewportContentPoint {
                viewportFractionHitIndex = layoutBridge.characterIndex(
                    for: viewportContentPoint,
                    in: textContainer,
                    fractionOfDistanceBetweenInsertionPoints: &viewportFraction
                )
                viewportCaretHitIndex = layoutBridge.characterIndex(at: viewportContentPoint) ?? NSNotFound
            } else {
                viewportFractionHitIndex = NSNotFound
                viewportCaretHitIndex = NSNotFound
            }
        } else {
            visibleRange = nil
            fractionHitIndex = NSNotFound
            caretHitIndex = NSNotFound
            nearestCaretIndex = NSNotFound
            viewportFractionHitIndex = NSNotFound
            viewportCaretHitIndex = NSNotFound
        }

        var hitIndices: [Int] = []
        for index in [nearestCaretIndex, caretHitIndex, fractionHitIndex] where index != NSNotFound {
            if !hitIndices.contains(index) {
                hitIndices.append(index)
            }
        }

        return PointerTextHitContext(
            windowPoint: windowPoint,
            localPoint: localPoint,
            clipPoint: clipPoint,
            viewportPoint: viewportPoint,
            visualPoint: visualPoint,
            containerPoint: containerPoint,
            viewportContentPoint: viewportContentPoint,
            scrollOffset: scrollOffset,
            fractionHitIndex: fractionHitIndex,
            caretHitIndex: caretHitIndex,
            nearestCaretIndex: nearestCaretIndex,
            viewportFractionHitIndex: viewportFractionHitIndex,
            viewportCaretHitIndex: viewportCaretHitIndex,
            fraction: fraction,
            viewportFraction: viewportFraction,
            hitIndices: hitIndices,
            visibleRange: visibleRange,
            displayLength: displayLength,
            displayText: displayText
        )
    }
}
