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
        invalidateLineNumberRuler()
    }

    func syncManagedWidth(to scrollView: NSScrollView) {
        guard configuration.textLayout.lineWrapping == .wrap else {
            recalcOverscroll(for: scrollView, targetWidth: frame.size.width, debugTag: "syncManagedWidth-noWrap")
            return
        }
        guard let viewportWidth = wrappingViewportWidth(in: scrollView) else { return }
        syncWrapTextContainerWidth(to: viewportWidth)
        if abs(viewportWidth - frame.size.width) > 0.5 {
            setFrameSize(NSSize(width: viewportWidth, height: frame.size.height))
        } else {
            recalcOverscroll(for: scrollView, targetWidth: viewportWidth, debugTag: "syncManagedWidth")
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        if isApplyingManagedFrameSize {
            super.setFrameSize(newSize)
            invalidateLineNumberRuler()
            return
        }

        guard let scrollView = enclosingScrollView else {
            baseContentHeight = max(newSize.height, 0)
            super.setFrameSize(newSize)
            invalidateLineNumberRuler()
            return
        }

        let targetWidth: CGFloat
        if configuration.textLayout.lineWrapping == .wrap,
           let viewportWidth = wrappingViewportWidth(in: scrollView) {
            targetWidth = viewportWidth
            syncWrapTextContainerWidth(to: viewportWidth)
        } else {
            targetWidth = newSize.width
        }

        let widthChanged = abs(targetWidth - frame.size.width) > 0.5
        if widthChanged {
            isApplyingManagedFrameSize = true
            super.setFrameSize(NSSize(width: targetWidth, height: frame.size.height))
            isApplyingManagedFrameSize = false
            invalidateLineNumberRuler()
        }

        recalcOverscroll(for: scrollView, targetWidth: targetWidth, debugTag: "setFrameSize")
    }

    private func wrappingViewportWidth(in scrollView: NSScrollView) -> CGFloat? {
        let contentBounds = scrollView.contentView.bounds
        var viewportWidth = contentBounds.width
        if contentBounds.minX < 0 {
            // With a vertical ruler, AppKit may keep the clip width unchanged and
            // shift bounds.origin.x negative. The visible document region then
            // ends at bounds.maxX, excluding the gutter.
            viewportWidth += contentBounds.minX
        } else {
            // During early tiling the ruler can be visible before the negative
            // origin is applied. In that state, subtract the active ruler width.
            viewportWidth -= activeVerticalRulerWidth(in: scrollView)
        }

        guard viewportWidth.isFinite, viewportWidth > 0 else { return nil }
        return viewportWidth
    }

    private func activeVerticalRulerWidth(in scrollView: NSScrollView) -> CGFloat {
        guard scrollView.hasVerticalRuler,
              scrollView.rulersVisible,
              let ruler = scrollView.verticalRulerView else { return 0 }
        let width = ruler.ruleThickness
        guard width.isFinite, width > 0 else { return 0 }
        return width
    }

    private func syncWrapTextContainerWidth(to viewportWidth: CGFloat) {
        let textContainerWidth = max(1, viewportWidth - textContainerInset.width * 2)
        let currentContainerSize = textContainer?.size ?? .zero
        guard abs(currentContainerSize.width - textContainerWidth) > 0.5 else { return }
        textContainer?.size = NSSize(
            width: textContainerWidth,
            height: CGFloat.greatestFiniteMagnitude
        )
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        if suppressAutoRevealOnce || isAutoRevealTemporarilySuppressed {
            markdownEditorLogger.debug(
                "Auto reveal suppressed. range=(\(range.location, privacy: .public), \(range.length, privacy: .public)), scrollY=\(self.enclosingScrollView?.contentView.bounds.origin.y ?? .nan, privacy: .public)"
            )
            suppressAutoRevealOnce = false
            return
        }
        super.scrollRangeToVisible(range)
    }

    private var isAutoRevealTemporarilySuppressed: Bool {
        guard let deadline = suppressAutoRevealUntil else { return false }
        if Date() < deadline {
            return true
        }
        suppressAutoRevealUntil = nil
        return false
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
        recalcOverscroll(for: scrollView, targetWidth: frame.size.width, debugTag: "reveal")

        let lineHeight = layoutBridgeDefaultLineHeight(for: baseFont, using: bridge)
        var caretRect = bridge.boundingRect(forCharacterRange: queryRange, in: textContainer)
        if displayRangeContainsObjectReplacement(queryRange),
           let estimatedRect = estimatedContentRect(
            for: queryRange,
            lineHeight: lineHeight,
            using: bridge,
            usesCurrentParagraph: false
           ) {
            caretRect = estimatedRect
        } else if caretRect.isNull || caretRect.isInfinite || !caretRect.midY.isFinite {
            caretRect = estimatedContentRect(
                for: queryRange,
                lineHeight: lineHeight,
                using: bridge,
                usesCurrentParagraph: true
            )
                ?? CGRect(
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

        if shouldSuppressTransientTypingReveal(
            reason: reason,
            currentY: currentY,
            targetY: targetY,
            lineHeight: lineHeight
        ) {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentY,
                visibleHeight: visibleHeight
            )
            markdownEditorLogger.debug(
                "Typing caret reveal suppressed. reason=\(reason, privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), caretMidY=\(caretRect.midY, privacy: .public), currentY=\(currentY, privacy: .public), targetY=\(targetY, privacy: .public)"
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

    private func shouldSuppressTransientTypingReveal(
        reason: String,
        currentY: CGFloat,
        targetY: CGFloat,
        lineHeight: CGFloat
    ) -> Bool {
        guard isTypingRevealReason(reason),
              let deadline = suppressTypingRevealUntil else {
            return false
        }
        if Date() >= deadline {
            suppressTypingRevealUntil = nil
            typingRevealScrollOrigin = nil
            return false
        }
        if let origin = typingRevealScrollOrigin,
           let scrollView = enclosingScrollView,
           abs(scrollView.contentView.bounds.origin.x - origin.x) > 0.5
                || abs(scrollView.contentView.bounds.origin.y - origin.y) > 0.5 {
            restoreTypingRevealScrollOrigin(origin, in: scrollView)
        }
        return abs(targetY - currentY) > max(lineHeight * 2, 24)
    }

    private func isTypingRevealReason(_ reason: String) -> Bool {
        reason == "typing"
            || reason == "textDidChange"
            || reason == "textDidChange-sourceBlockRefresh"
            || reason == "wysiwygStorageEdit"
            || reason == "wysiwygStorageEdit-reassertSelection"
    }

    private func restoreTypingRevealScrollOrigin(_ origin: NSPoint, in scrollView: NSScrollView) {
        markdownEditorLogger.debug(
            "Typing reveal scroll restore. current=\(scrollView.contentView.bounds.origin.y, privacy: .public), target=\(origin.y, privacy: .public)"
        )
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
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

    private func estimatedContentRect(
        for range: NSRange,
        lineHeight: CGFloat,
        using bridge: LayoutBridge,
        usesCurrentParagraph: Bool
    ) -> CGRect? {
        let nsText = string as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return nil }
        let location = min(max(range.location, 0), fullRange.length - 1)
        let length = min(max(range.length, 0), fullRange.length - location)
        let paragraphRange = nsText.paragraphRange(for: NSRange(location: location, length: length))
        let safeParagraphRange = NSIntersectionRange(paragraphRange, fullRange)

        if usesCurrentParagraph,
           let rect = usableContentRect(for: safeParagraphRange, using: bridge) {
            return rect
        }

        let previousRect = nearestUsableParagraphContentRect(
            before: safeParagraphRange.location,
            in: nsText,
            fullRange: fullRange,
            using: bridge
        )
        let nextRect = nearestUsableParagraphContentRect(
            after: NSMaxRange(safeParagraphRange),
            in: nsText,
            fullRange: fullRange,
            using: bridge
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
            let prefix = nsText.substring(with: NSRange(location: 0, length: safeParagraphRange.location))
            y = CGFloat(prefix.filter { $0 == "\n" }.count) * lineHeight
        }

        return CGRect(
            x: 0,
            y: max(0, y),
            width: max(1, textContainer?.size.width ?? bounds.width),
            height: lineHeight
        )
    }

    private func nearestUsableParagraphContentRect(
        before location: Int,
        in text: NSString,
        fullRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor > fullRange.location {
            let paragraphRange = text.paragraphRange(for: NSRange(location: cursor - 1, length: 0))
            cursor = paragraphRange.location
            guard paragraphHasVisibleContent(paragraphRange, in: text),
                  let rect = usableContentRect(for: paragraphRange, using: bridge) else {
                continue
            }
            return rect
        }
        return nil
    }

    private func nearestUsableParagraphContentRect(
        after location: Int,
        in text: NSString,
        fullRange: NSRange,
        using bridge: LayoutBridge
    ) -> CGRect? {
        var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
        while cursor < NSMaxRange(fullRange) {
            let paragraphRange = text.paragraphRange(for: NSRange(location: cursor, length: 0))
            cursor = max(NSMaxRange(paragraphRange), cursor + 1)
            guard paragraphHasVisibleContent(paragraphRange, in: text),
                  let rect = usableContentRect(for: paragraphRange, using: bridge) else {
                continue
            }
            return rect
        }
        return nil
    }

    private func paragraphHasVisibleContent(_ range: NSRange, in text: NSString) -> Bool {
        let fullRange = NSRange(location: 0, length: text.length)
        let safeRange = NSIntersectionRange(range, fullRange)
        guard safeRange.length > 0 else { return false }
        return !text.substring(with: safeRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func usableContentRect(for range: NSRange, using bridge: LayoutBridge) -> CGRect? {
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        let safeRange = NSIntersectionRange(range, fullRange)
        guard safeRange.length > 0,
              let rect = bridge.contentRect(for: safeRange),
              rect.origin.x.isFinite,
              rect.origin.y.isFinite,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 0,
              rect.height > 0 else {
            return nil
        }
        return rect
    }

    private func displayRangeContainsObjectReplacement(_ range: NSRange) -> Bool {
        let nsText = string as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let safeRange = NSIntersectionRange(range, fullRange)
        guard safeRange.length > 0 else { return false }
        return nsText.substring(with: safeRange).contains(MarkdownDisplayService.objectReplacementCharacter)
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
