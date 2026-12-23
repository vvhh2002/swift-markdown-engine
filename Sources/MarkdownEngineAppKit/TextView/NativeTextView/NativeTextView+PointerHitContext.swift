//
//  NativeTextView+PointerHitContext.swift
//  MarkdownEngine
//
//  Shared pointer hit-test context for WYSIWYG click hot paths.
//

import AppKit

struct RenderedTablePointerCellHit {
    let column: Int
    let displayRange: NSRange
    let displayLocation: Int
    let sourceRange: NSRange?
    let sourceLocation: Int?
    let contentCharacterOffset: Int
    let frameRect: CGRect
    let contentRect: CGRect
}

struct RenderedTablePointerHit {
    let displayRange: NSRange
    let sourceRange: NSRange?
    let tableRect: CGRect
    let cellHit: RenderedTablePointerCellHit?
}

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
    let renderedTableHit: RenderedTablePointerHit?
    let renderedTableCellHit: RenderedTablePointerCellHit?

    var chosenDisplayIndex: Int {
        if let renderedTableCellHit {
            return renderedTableCellHit.displayLocation
        }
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
        // The table layout measures its rects with the scroll offset taken off, as
        // `viewRect(forCharacterRange:)` does, so the point has to match.
        let renderedTableHit = includeHitTesting
            ? renderedTableHit(at: viewportPoint ?? localPoint, visibleRange: visibleRange)
            : nil
        let renderedTableCellHit = renderedTableHit?.cellHit

        var hitIndices: [Int] = []
        for index in [
            renderedTableCellHit?.displayLocation ?? NSNotFound,
            nearestCaretIndex,
            caretHitIndex,
            fractionHitIndex
        ] where index != NSNotFound {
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
            displayText: displayText,
            renderedTableHit: renderedTableHit,
            renderedTableCellHit: renderedTableCellHit
        )
    }

    /// - Parameter textViewPoint: A point in the text view's coordinates less the
    ///   scroll offset, the space `viewRect(forCharacterRange:)` returns rects in.
    func renderedTableHit(
        at textViewPoint: CGPoint,
        visibleRange: NSRange?
    ) -> RenderedTablePointerHit? {
        guard configuration.editingMode == .wysiwyg,
              let coordinator = delegate as? NativeTextViewCoordinator,
              let textStorage,
              textStorage.length > 0 else {
            return nil
        }
        let layouts = coordinator.renderedTableLayouts(
            intersecting: visibleRange,
            in: self
        )
        let rowFrames = layouts.flatMap(\.rowFrames)
        guard !rowFrames.isEmpty else { return nil }
        guard let rowFrame = rowFrames.first(where: {
            $0.rowRect.insetBy(dx: -2, dy: -2).contains(textViewPoint)
        }) else {
            return nil
        }
        let layout = layouts.first { layout in
            layout.rowFrames.contains { $0.row.displayRange == rowFrame.row.displayRange }
        } ?? RenderedTableLayout.layout(containing: rowFrame, among: rowFrames)
        guard let tableRect = layout.tableRect,
              tableRect.insetBy(dx: -3, dy: -3).contains(textViewPoint) else {
            return nil
        }

        let displayRange = RenderedTablePointerHit.displayRange(for: layout)
        let sourceRange = RenderedTablePointerHit.sourceRange(for: layout)
        guard let frame = rowFrame.cellFrames.first(where: {
            $0.frameRect.insetBy(dx: -1, dy: -2).contains(textViewPoint)
        }) else {
            return RenderedTablePointerHit(
                displayRange: displayRange,
                sourceRange: sourceRange,
                tableRect: tableRect,
                cellHit: nil
            )
        }
        let contentOffset = RenderedTableLayout.characterOffset(in: frame, at: textViewPoint)
        let displayOffset = RenderedTableLayout.displayOffset(
            forContentOffset: contentOffset,
            in: frame.cell
        )
        let displayLocation = min(
            NSMaxRange(frame.cell.displayRange),
            frame.cell.displayRange.location + displayOffset
        )
        let sourceText = coordinator.displayState?.storage
        let sourceLocation = sourceText.flatMap {
            RenderedTableLayout.sourceLocation(
                forContentOffset: contentOffset,
                in: frame.cell,
                sourceText: $0
            )
        }
        let cellHit = RenderedTablePointerCellHit(
            column: frame.cell.column,
            displayRange: frame.cell.displayRange,
            displayLocation: displayLocation,
            sourceRange: frame.cell.sourceRange,
            sourceLocation: sourceLocation,
            contentCharacterOffset: contentOffset,
            frameRect: frame.frameRect,
            contentRect: frame.contentRect
        )
        return RenderedTablePointerHit(
            displayRange: displayRange,
            sourceRange: sourceRange,
            tableRect: tableRect,
            cellHit: cellHit
        )
    }
}

private extension RenderedTablePointerHit {
    static func displayRange(for layout: RenderedTableLayout) -> NSRange {
        let starts = layout.rows.map(\.displayRange.location)
        let ends = layout.rows.map { NSMaxRange($0.displayRange) }
        guard let start = starts.min(), let end = ends.max(), end >= start else {
            return NSRange(location: 0, length: 0)
        }
        return NSRange(location: start, length: end - start)
    }

    static func sourceRange(for layout: RenderedTableLayout) -> NSRange? {
        let ranges = layout.cells.compactMap(\.sourceRange)
        guard let start = ranges.map(\.location).min(),
              let end = ranges.map({ NSMaxRange($0) }).max(),
              end >= start else {
            return nil
        }
        return NSRange(location: start, length: end - start)
    }
}
