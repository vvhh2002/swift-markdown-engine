//
//  NativeTextView+FrameAndOverscroll.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Frame-size management, content-height measurement (TextKit-2 last-fragment
//  + end-segment pattern), bottom-overscroll application, and transient-shrink
//  scroll-position restoration.
//

import AppKit
import MarkdownEngineCore

extension NativeTextView {
    static let caretCenteringDebugNotification = Notification.Name("MarkdownEngineCaretCenteringDebug")

    /// Real content height including overscroll, excluding the click-below-text inflation.
    var scrollableContentHeight: CGFloat {
        max(ceil(baseContentHeight + activeBottomOverscroll), 0)
    }

    func recalcOverscroll(
        for scrollView: NSScrollView,
        targetWidth: CGFloat? = nil,
        debugTag: String = "?"
    ) {
        _ = debugTag
        scrollView.contentInsets.bottom = 0

        let lineHeight = layoutBridgeDefaultLineHeight(for: self.baseFont, using: layoutBridge)
        let measured = measuredBaseContentHeight(minimumHeight: lineHeight)
        let visibleHeight = scrollView.contentView.bounds.height
        let policy = BottomOverscrollPolicy(
            overscrollPercent: overscrollPercent,
            minOverscrollPoints: minOverscrollPoints,
            maxOverscrollPoints: maxOverscrollPoints,
            activationStartFraction: configuration.overscroll.activationStartFraction,
            activationRangeFraction: configuration.overscroll.activationRangeFraction
        )
        let resolvedOverscroll = policy.activeOverscroll(
            baseContentHeight: measured,
            visibleHeight: visibleHeight,
            lineHeight: lineHeight
        )

        let baseHeightChanged = abs(measured - baseContentHeight) > 0.5
        let overscrollChanged = abs(resolvedOverscroll - activeBottomOverscroll) > 0.5
        guard baseHeightChanged || overscrollChanged else { return }
        baseContentHeight = measured
        activeBottomOverscroll = resolvedOverscroll
        applyManagedFrameSize(width: targetWidth ?? frame.size.width)
    }

    func measuredBaseContentHeight(minimumHeight: CGFloat) -> CGFloat {
        let minimumContentHeight = ceil(max(minimumHeight, 0) + (textContainerInset.height * 2))
        guard let textLayoutManager else { return minimumContentHeight }

        let documentEnd = textLayoutManager.documentRange.endLocation

        // Anchor: ensure the last fragment is laid out (also gives a max-Y fallback
        // in case `enumerateTextSegments` misses the trailing extra-line fragment).
        var fragmentMaxY: CGFloat = 0
        textLayoutManager.enumerateTextLayoutFragments(
            from: documentEnd,
            options: [.reverse, .ensuresLayout, .ensuresExtraLineFragment]
        ) { fragment in
            fragmentMaxY = fragment.layoutFragmentFrame.maxY
            return false
        }

        // End-segment maxY = authoritative document height in TextKit 2.
        let segmentRange = NSTextRange(location: documentEnd)
        textLayoutManager.ensureLayout(for: segmentRange)
        var segmentMaxY: CGFloat = 0
        textLayoutManager.enumerateTextSegments(
            in: segmentRange,
            type: .standard,
            options: .middleFragmentsExcluded
        ) { _, rect, _, _ in
            segmentMaxY = max(segmentMaxY, rect.maxY)
            return true
        }

        let rawHeight = max(segmentMaxY, fragmentMaxY)
        let measuredHeight = ceil(rawHeight + (textContainerInset.height * 2))
        return max(measuredHeight, minimumContentHeight)
    }

    func applyManagedFrameSize(width: CGFloat) {
        let contentHeight = max(ceil(baseContentHeight + activeBottomOverscroll), 0)
        let scrollViewHeight = enclosingScrollView?.contentView.bounds.height ?? 0
        let targetSize = NSSize(
            width: max(width, 0),
            height: max(contentHeight, scrollViewHeight)
        )
        guard abs(targetSize.width - frame.size.width) > 0.5 || abs(targetSize.height - frame.size.height) > 0.5 else {
            return
        }
        isApplyingManagedFrameSize = true
        super.setFrameSize(targetSize)
        isApplyingManagedFrameSize = false
    }

    func syncManagedWidth(to scrollView: NSScrollView) {
        guard configuration.textLayout.lineWrapping == .wrap else {
            recalcOverscroll(for: scrollView, targetWidth: frame.size.width, debugTag: "syncManagedWidth-noWrap")
            return
        }
        let viewportWidth = scrollView.contentView.bounds.width
        guard viewportWidth.isFinite, viewportWidth > 0 else { return }
        if abs(viewportWidth - frame.size.width) > 0.5 {
            setFrameSize(NSSize(width: viewportWidth, height: frame.size.height))
        } else {
            recalcOverscroll(for: scrollView, targetWidth: viewportWidth, debugTag: "syncManagedWidth")
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        if isApplyingManagedFrameSize {
            super.setFrameSize(newSize)
            return
        }

        guard let scrollView = enclosingScrollView else {
            baseContentHeight = max(newSize.height, 0)
            super.setFrameSize(newSize)
            return
        }

        let widthChanged = abs(newSize.width - frame.size.width) > 0.5
        if widthChanged {
            isApplyingManagedFrameSize = true
            super.setFrameSize(NSSize(width: newSize.width, height: frame.size.height))
            isApplyingManagedFrameSize = false
        }

        recalcOverscroll(for: scrollView, targetWidth: newSize.width, debugTag: "setFrameSize")
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        if suppressAutoRevealOnce {
            suppressAutoRevealOnce = false
            return
        }
        super.scrollRangeToVisible(range)
    }

    func scheduleRevealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.revealSelectionInVisibleRect(policy: policy, reason: reason)
        }
    }

    func scheduleMinimalRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: configuration.caretReveal.minimalPolicy,
            reason: reason
        )
    }

    func scheduleJumpRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: configuration.caretReveal.centerIfFarAwayPolicy,
            reason: reason
        )
    }

    func scheduleCenterSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        revealCharacterRangeInVisibleRect(selectedRange(), policy: policy, reason: reason)
    }

    @discardableResult
    func centerSelectionInVisibleRect(reason: String) -> Bool {
        revealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealCharacterRangeInVisibleRect(
        _ range: NSRange,
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        guard let scrollView = enclosingScrollView,
              let bridge = layoutBridge,
              let textContainer,
              scrollView.contentView.bounds.height > 0 else {
            markdownEditorLogger.debug("Caret reveal skipped. reason=\(reason, privacy: .public)")
            return false
        }

        let documentLength = (string as NSString).length
        let selection = CaretRevealPlanner.clampedRange(range, documentLength: documentLength)
        let queryRange = CaretRevealPlanner.queryRange(for: selection, documentLength: documentLength)
        ensureLayoutForCaretCentering(queryRange)

        let lineHeight = layoutBridgeDefaultLineHeight(for: baseFont, using: bridge)
        var caretRect = bridge.boundingRect(forCharacterRange: queryRange, in: textContainer)
        if caretRect.isNull || caretRect.isInfinite || !caretRect.midY.isFinite {
            caretRect = CGRect(
                x: 0,
                y: textContainerInset.height,
                width: 1,
                height: lineHeight
            )
        }
        caretRect.origin.x += textContainerOrigin.x
        caretRect.origin.y += textContainerOrigin.y
        if caretRect.height <= 0 || !caretRect.height.isFinite {
            caretRect.size.height = lineHeight
        }

        let visibleHeight = scrollView.contentView.bounds.height
        let minY = -scrollView.contentInsets.top
        let maxY = max(minY, scrollableContentHeight - visibleHeight)
        let currentY = scrollView.contentView.bounds.origin.y
        guard let targetY = CaretRevealPlanner.targetY(
            for: policy,
            caretRect: caretRect,
            currentY: currentY,
            visibleHeight: visibleHeight,
            lineHeight: lineHeight,
            configuration: configuration.caretReveal
        ) else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentY,
                visibleHeight: visibleHeight
            )
            markdownEditorLogger.debug(
                "Caret reveal already satisfied. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
            )
            return false
        }

        let clampedY = min(max(targetY, minY), maxY)
        guard abs(clampedY - currentY) > 0.5 else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentY,
                visibleHeight: visibleHeight
            )
            markdownEditorLogger.debug(
                "Caret reveal target already reached. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
            )
            return false
        }

        scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.origin.x, y: clampedY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        (scrollView as? ClampedScrollView)?.clampToInsets()
        let finalY = scrollView.contentView.bounds.origin.y
        publishCaretCenteringDebug(
            reason: reason,
            policy: policy,
            selection: selection,
            caretMidY: caretRect.midY,
            scrollY: finalY,
            visibleHeight: visibleHeight
        )
        markdownEditorLogger.debug(
            "Caret revealed. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), caretMidY=\(caretRect.midY, privacy: .public), fromY=\(currentY, privacy: .public), targetY=\(clampedY, privacy: .public), finalY=\(finalY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
        )
        return true
    }

    private func publishCaretCenteringDebug(
        reason: String,
        policy: MarkdownCaretRevealPolicy,
        selection: NSRange,
        caretMidY: CGFloat,
        scrollY: CGFloat,
        visibleHeight: CGFloat
    ) {
        let visibleMidY = scrollY + (visibleHeight / 2)
        let delta = caretMidY - visibleMidY
        NotificationCenter.default.post(
            name: Self.caretCenteringDebugNotification,
            object: self,
            userInfo: [
                "reason": reason,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "caretMidY": Double(caretMidY),
                "scrollY": Double(scrollY),
                "visibleHeight": Double(visibleHeight),
                "delta": Double(delta),
                "policy": CaretRevealPlanner.debugName(for: policy)
            ]
        )
    }

    private func ensureLayoutForCaretCentering(_ range: NSRange) {
        guard let textLayoutManager,
              let textContentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
              let start = textContentStorage.location(
                textContentStorage.documentRange.location,
                offsetBy: range.location
              ),
              let end = textContentStorage.location(start, offsetBy: range.length) else {
            return
        }
        guard let textRange = NSTextRange(location: start, end: end) else { return }
        textLayoutManager.ensureLayout(for: textRange)
    }

    /// Force TextKit 2 to lay out all fragments within the current visible rect.
    func ensureVisibleLayout() {
        guard let tlm = textLayoutManager else { return }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        if let visibleRange = layoutBridge?.visibleCharacterRange(in: visibleRect),
           NSIntersectionRange(visibleRange, fullRange).length > 0 {
            layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
        } else {
            tlm.textViewportLayoutController.layoutViewport()
        }
    }
}
