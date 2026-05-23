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

extension NativeTextView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), isHidden == false, alphaValue > 0 else {
            return super.hitTest(point)
        }
        return super.hitTest(point) ?? self
    }

    override func mouseDown(with event: NSEvent) {
        (delegate as? NativeTextViewCoordinator)?.selectionEntryOrigin = .pointer
        lastPointerActivationDetail = nil
        let clickDebug = pointerClickDebugSnapshot(for: event)
        if let toggled = toggleTaskCheckboxIfHit(event: event), toggled {
            publishPointerClickDebug(clickDebug, outcome: "taskCheckbox")
            return
        }
        if activateWYSIWYGInlineSourceStartIfHit(event: event) {
            publishPointerClickDebug(clickDebug, outcome: "inlineSourceStart")
            return
        }
        if activateWYSIWYGCodeBlockIfHit(event: event) {
            publishPointerClickDebug(clickDebug, outcome: "sourceBlock")
            return
        }
        if remapClickInParagraphSpacing(event: event) {
            publishPointerClickDebug(clickDebug, outcome: "paragraphSpacingRemap")
            return
        }
        dragStartMouseScreenLoc = NSEvent.mouseLocation
        let boostTimer = Timer(timeInterval: 1.0 / configuration.dragSelection.ticksPerSecond, repeats: true) { [weak self] _ in
            self?.performDragBoostTick()
        }
        RunLoop.current.add(boostTimer, forMode: .common)
        defer {
            boostTimer.invalidate()
            dragStartMouseScreenLoc = nil
        }

        super.mouseDown(with: event)
        publishPointerClickDebug(clickDebug, outcome: "super")
    }

    private func pointerClickDebugSnapshot(for event: NSEvent) -> String {
        let beforeSelection = selectedRange()
        let windowPoint = event.locationInWindow
        let localPoint = convert(windowPoint, from: nil)
        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let clipBoundsPoint = enclosingScrollView?.contentView.convert(windowPoint, from: nil)
        let viewportPoint = clipBoundsPoint.map {
            CGPoint(x: $0.x - scrollOffset.x, y: $0.y - scrollOffset.y)
        }
        let contentPoint = CGPoint(
            x: localPoint.x - textContainerOrigin.x,
            y: localPoint.y - textContainerOrigin.y
        )
        let viewportContentPoint = viewportPoint.map {
            CGPoint(
                x: $0.x - textContainerOrigin.x,
                y: $0.y - textContainerOrigin.y
            )
        }
        var fraction: CGFloat = 0
        var viewportFraction: CGFloat = 0
        let contentHitIndex: Int
        let viewportHitIndex: Int
        let contentCaretIndex: Int
        let viewportCaretIndex: Int
        if let layoutBridge, let textContainer {
            contentHitIndex = layoutBridge.characterIndex(
                for: contentPoint,
                in: textContainer,
                fractionOfDistanceBetweenInsertionPoints: &fraction
            )
            contentCaretIndex = layoutBridge.characterIndex(at: contentPoint) ?? NSNotFound
            if let viewportContentPoint {
                viewportHitIndex = layoutBridge.characterIndex(
                    for: viewportContentPoint,
                    in: textContainer,
                    fractionOfDistanceBetweenInsertionPoints: &viewportFraction
                )
                viewportCaretIndex = layoutBridge.characterIndex(at: viewportContentPoint) ?? NSNotFound
            } else {
                viewportHitIndex = NSNotFound
                viewportCaretIndex = NSNotFound
            }
        } else {
            contentHitIndex = NSNotFound
            viewportHitIndex = NSNotFound
            contentCaretIndex = NSNotFound
            viewportCaretIndex = NSNotFound
        }

        return "Pointer click: window=\(formatDebugPoint(windowPoint)) local=\(formatDebugPoint(localPoint)) clip=\(clipBoundsPoint.map(formatDebugPoint) ?? "nil") viewport=\(viewportPoint.map(formatDebugPoint) ?? "nil") content=\(formatDebugPoint(contentPoint)) viewportContent=\(viewportContentPoint.map(formatDebugPoint) ?? "nil") scroll=\(formatDebugPoint(scrollOffset)) contentHitIndex=\(contentHitIndex) contentCaretIndex=\(contentCaretIndex) contentFraction=\(formatDebugNumber(fraction)) viewportHitIndex=\(viewportHitIndex) viewportCaretIndex=\(viewportCaretIndex) viewportFraction=\(formatDebugNumber(viewportFraction)) beforeSelection=\(beforeSelection.location),\(beforeSelection.length)"
    }

    private func publishPointerClickDebug(_ snapshot: String, outcome: String) {
        guard configuration.services.bus.renderedElementBoxesDidChange != nil else {
            return
        }
        let afterSelection = selectedRange()
        let activationDetail = lastPointerActivationDetail.map { " activation=\($0)" } ?? ""
        let debug = "\(snapshot) outcome=\(outcome)\(activationDetail) afterSelection=\(afterSelection.location),\(afterSelection.length)"
        print("[MarkdownPointerClick] \(debug)")
        NotificationCenter.default.post(
            name: Notification.Name("MarkdownEngineAppKitPointerClickDebug"),
            object: self,
            userInfo: ["debug": debug]
        )
    }

    private func formatDebugPoint(_ point: CGPoint) -> String {
        "\(formatDebugNumber(point.x)),\(formatDebugNumber(point.y))"
    }

    private func formatDebugNumber(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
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
