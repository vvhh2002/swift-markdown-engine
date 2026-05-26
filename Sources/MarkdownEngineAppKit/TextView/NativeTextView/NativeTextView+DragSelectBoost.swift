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

private struct PointerStaticClickSelectionCorrection {
    let selectionRange: NSRange
}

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
        isHandlingPointerMouseDown = true
        defer { isHandlingPointerMouseDown = false }
        ensurePointerHitTestingLayout()
        let clickDebug = pointerClickDebugSnapshot(for: event)
        let clickScrollOrigin = pointerStaticClickScrollOrigin(for: event)
        let clickStartScreenLocation = clickScrollOrigin.map { _ in NSEvent.mouseLocation }
        let clickSelectionCorrection = pointerStaticClickSelectionCorrection(for: event)
        if clickScrollOrigin != nil {
            suppressAutoRevealOnce = true
            suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        }

        func finishPointerClickScrollPreservation() {
            guard clickScrollOrigin != nil else { return }
            suppressAutoRevealOnce = false
            restorePointerStaticClickScrollPosition(
                to: clickScrollOrigin,
                startScreenLocation: clickStartScreenLocation
            )
        }

        if let toggled = toggleTaskCheckboxIfHit(event: event), toggled {
            finishPointerClickScrollPreservation()
            publishPointerClickDebug(clickDebug, outcome: "taskCheckbox")
            return
        }
        if activateWYSIWYGInlineSourceStartIfHit(event: event) {
            finishPointerClickScrollPreservation()
            publishPointerClickDebug(clickDebug, outcome: "inlineSourceStart")
            return
        }
        if consumeWYSIWYGTrailingBlankClickIfHit(event: event) {
            finishPointerClickScrollPreservation()
            publishPointerClickDebug(clickDebug, outcome: "trailingBlank")
            return
        }
        if consumeWYSIWYGInvisibleTextClickIfHit(event: event) {
            finishPointerClickScrollPreservation()
            publishPointerClickDebug(clickDebug, outcome: "invisibleText")
            return
        }
        if activateWYSIWYGCodeBlockIfHit(event: event) {
            finishPointerClickScrollPreservation()
            publishPointerClickDebug(clickDebug, outcome: "sourceBlock")
            return
        }
        if remapClickInParagraphSpacing(event: event) {
            finishPointerClickScrollPreservation()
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
            finishPointerClickScrollPreservation()
        }

        super.mouseDown(with: event)
        let correctedSelection = applyPointerStaticClickSelectionCorrection(
            clickSelectionCorrection,
            startScreenLocation: clickStartScreenLocation
        )
        publishPointerClickDebug(clickDebug, outcome: correctedSelection ? "superCorrected" : "super")
    }

    private func pointerClickDebugSnapshot(for event: NSEvent) -> String {
        let beforeSelection = selectedRange()
        let windowPoint = event.locationInWindow
        let localPoint = pointerContentPoint(forWindowPoint: windowPoint)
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

    func ensurePointerHitTestingLayout() {
        guard let layoutBridge else {
            textLayoutManager?.textViewportLayoutController.layoutViewport()
            return
        }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        if let visibleRange = layoutBridge.visibleCharacterRange(in: visibleRect) {
            let safeRange = NSIntersectionRange(visibleRange, fullRange)
            if safeRange.length > 0 {
                layoutBridge.ensureLayout(for: safeRange)
                return
            }
        }
        textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    func pointerContentPoint(forWindowPoint windowPoint: NSPoint) -> CGPoint {
        convert(windowPoint, from: nil)
    }

    func pointerStaticClickInsertionIndex(forWindowPoint windowPoint: NSPoint) -> Int? {
        guard let layoutBridge,
              let textContainer else {
            return nil
        }
        let viewPoint = pointerContentPoint(forWindowPoint: windowPoint)
        let contentPoint = CGPoint(
            x: viewPoint.x - textContainerOrigin.x,
            y: viewPoint.y - textContainerOrigin.y
        )
        var fraction: CGFloat = 0
        let hitIndex = layoutBridge.characterIndex(
            for: contentPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        let index = hitIndex == NSNotFound
            ? layoutBridge.characterIndex(at: contentPoint)
            : hitIndex
        guard let index else { return nil }
        let length = (string as NSString).length
        return min(max(0, index), length)
    }

    private func pointerStaticClickSelectionCorrection(for event: NSEvent) -> PointerStaticClickSelectionCorrection? {
        let disallowedModifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
        guard event.clickCount == 1,
              disallowedModifiers.isEmpty,
              !hasMarkedText(),
              let index = pointerStaticClickInsertionIndex(forWindowPoint: event.locationInWindow),
              !shouldDeferPointerStaticClickSelectionCorrection(at: index) else {
            return nil
        }
        return PointerStaticClickSelectionCorrection(selectionRange: NSRange(location: index, length: 0))
    }

    private func applyPointerStaticClickSelectionCorrection(
        _ correction: PointerStaticClickSelectionCorrection?,
        startScreenLocation: NSPoint?
    ) -> Bool {
        guard let correction,
              !hasMarkedText() else {
            return false
        }
        if let startScreenLocation,
           pointerMovementSince(startScreenLocation) > configuration.dragSelection.movementThreshold {
            return false
        }
        let currentRange = selectedRange()
        guard currentRange.length == 0,
              currentRange.location != correction.selectionRange.location else {
            return false
        }
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        setSelectedRange(correction.selectionRange)
        markdownEditorLogger.debug(
            "Pointer static click selection corrected. from=\(currentRange.location, privacy: .public), to=\(correction.selectionRange.location, privacy: .public)"
        )
        return true
    }

    private func shouldDeferPointerStaticClickSelectionCorrection(at index: Int) -> Bool {
        guard let textStorage,
              textStorage.length > 0 else {
            return false
        }
        let attributeIndex = min(max(0, index), textStorage.length - 1)
        if textStorage.attribute(.link, at: attributeIndex, effectiveRange: nil) != nil {
            return true
        }
        if textStorage.attribute(.attachment, at: attributeIndex, effectiveRange: nil) != nil {
            return true
        }
        return false
    }

    func pointerStaticClickScrollOrigin(for event: NSEvent) -> NSPoint? {
        guard event.clickCount == 1,
              !event.modifierFlags.contains(.shift),
              let scrollView = enclosingScrollView else {
            return nil
        }
        return scrollView.contentView.bounds.origin
    }

    func restorePointerStaticClickScrollPosition(
        to origin: NSPoint?,
        startScreenLocation: NSPoint?
    ) {
        guard let origin,
              let startScreenLocation,
              let scrollView = enclosingScrollView,
              pointerMovementSince(startScreenLocation) <= configuration.dragSelection.movementThreshold else {
            return
        }
        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        for delay in [0, 16, 50, 120] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView,
                      self.pointerMovementSince(startScreenLocation) <= self.configuration.dragSelection.movementThreshold else {
                    return
                }
                self.restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
            }
        }
    }

    func preservePointerScrollDuringMutation<T>(
        reason: String,
        _ mutation: () -> T
    ) -> T {
        guard isHandlingPointerMouseDown,
              let scrollView = enclosingScrollView else {
            return mutation()
        }

        let origin = scrollView.contentView.bounds.origin
        let lockDeadline = Date().addingTimeInterval(0.24)
        pointerScrollLockOrigin = origin
        pointerScrollLockUntil = lockDeadline
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = lockDeadline
        let result = mutation()
        let afterMutation = scrollView.contentView.bounds.origin
        markdownEditorLogger.debug(
            "Pointer mutation scroll anchor. reason=\(reason, privacy: .public), before=\(self.formatDebugPoint(origin), privacy: .public), afterMutation=\(self.formatDebugPoint(afterMutation), privacy: .public)"
        )
        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        for delay in [0, 16, 50, 120, 220] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak scrollView] in
                guard let self,
                      let scrollView,
                      let activeOrigin = self.activePointerScrollLockOrigin,
                      self.isSameScrollOrigin(activeOrigin, origin) else {
                    return
                }
                self.restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(260)) { [weak self] in
            guard let self,
                  self.pointerScrollLockUntil == lockDeadline else {
                return
            }
            self.pointerScrollLockOrigin = nil
            self.pointerScrollLockUntil = nil
        }
        return result
    }

    func preserveTypingScrollDuringMutation<T>(
        reason: String,
        _ mutation: () -> T
    ) -> T {
        guard let scrollView = enclosingScrollView else {
            return mutation()
        }

        let origin = scrollView.contentView.bounds.origin
        suppressAutoRevealOnce = true
        suppressAutoRevealUntil = Date().addingTimeInterval(0.18)
        suppressTypingRevealUntil = Date().addingTimeInterval(0.18)
        typingRevealScrollOrigin = origin
        let result = mutation()
        let afterMutation = scrollView.contentView.bounds.origin
        markdownEditorLogger.debug(
            "Typing mutation scroll anchor. reason=\(reason, privacy: .public), before=\(self.formatDebugPoint(origin), privacy: .public), afterMutation=\(self.formatDebugPoint(afterMutation), privacy: .public)"
        )
        restorePointerStaticClickScrollPosition(to: origin, in: scrollView)
        return result
    }

    var activePointerScrollLockOrigin: NSPoint? {
        guard let origin = pointerScrollLockOrigin,
              let deadline = pointerScrollLockUntil else {
            return nil
        }
        guard Date() < deadline else {
            pointerScrollLockOrigin = nil
            pointerScrollLockUntil = nil
            return nil
        }
        return origin
    }

    private func pointerMovementSince(_ startScreenLocation: NSPoint) -> CGFloat {
        let current = NSEvent.mouseLocation
        return max(abs(current.x - startScreenLocation.x), abs(current.y - startScreenLocation.y))
    }

    private func isSameScrollOrigin(_ lhs: NSPoint, _ rhs: NSPoint) -> Bool {
        abs(lhs.x - rhs.x) <= 0.5 && abs(lhs.y - rhs.y) <= 0.5
    }

    private func restorePointerStaticClickScrollPosition(to origin: NSPoint, in scrollView: NSScrollView) {
        let current = scrollView.contentView.bounds.origin
        guard abs(current.x - origin.x) > 0.5 || abs(current.y - origin.y) > 0.5 else {
            return
        }
        markdownEditorLogger.debug(
            "Pointer static click scroll restore. from=\(self.formatDebugPoint(current), privacy: .public), to=\(self.formatDebugPoint(origin), privacy: .public)"
        )
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func publishPointerClickDebug(_ snapshot: String, outcome: String) {
        guard configuration.services.bus.renderedElementBoxesDidChange != nil else {
            markdownEditorLogger.debug("\(snapshot, privacy: .public) outcome=\(outcome, privacy: .public)")
            return
        }
        let afterSelection = selectedRange()
        let activationDetail = lastPointerActivationDetail.map { " activation=\($0)" } ?? ""
        let debug = "\(snapshot) outcome=\(outcome)\(activationDetail) afterSelection=\(afterSelection.location),\(afterSelection.length)"
        markdownEditorLogger.debug("\(debug, privacy: .public)")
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
