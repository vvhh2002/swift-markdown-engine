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

    func deferSourcePasteFrameRecalc(duration: TimeInterval) {
        let deadline = Date().addingTimeInterval(duration)
        if let existingDeadline = sourcePasteFrameRecalcDeferredUntil,
           existingDeadline > deadline {
            sourcePasteFrameRecalcNeedsFlush = true
            return
        }
        sourcePasteFrameRecalcDeferredUntil = deadline
        sourcePasteFrameRecalcNeedsFlush = true
        if isSourcePasteDiagnosticsActive {
            markSourcePasteDiagnostics("overscroll.deferral.armed")
            markdownEditorLogger.debug(
                "Source paste frame recalc deferred. durationMS=\(duration * 1_000, privacy: .public), textLength=\(self.currentTextLength(), privacy: .public), frame=(\(self.frame.size.width, privacy: .public), \(self.frame.size.height, privacy: .public))"
            )
        }
    }

    func flushDeferredSourcePasteFrameRecalc(
        for scrollView: NSScrollView,
        targetWidth: CGFloat? = nil,
        debugTag: String
    ) {
        guard sourcePasteFrameRecalcDeferredUntil != nil || sourcePasteFrameRecalcNeedsFlush else {
            recalcOverscroll(for: scrollView, targetWidth: targetWidth, debugTag: debugTag)
            return
        }
        sourcePasteFrameRecalcDeferredUntil = nil
        sourcePasteFrameRecalcNeedsFlush = false
        if isSourcePasteDiagnosticsActive {
            markSourcePasteDiagnostics("overscroll.\(debugTag).flush.begin")
        }
        recalcOverscroll(for: scrollView, targetWidth: targetWidth, debugTag: debugTag)
        if isSourcePasteDiagnosticsActive {
            markSourcePasteDiagnostics("overscroll.\(debugTag).flush.end")
        }
    }

    private func shouldDeferSourcePasteFrameRecalc(debugTag: String) -> Bool {
        guard let deadline = sourcePasteFrameRecalcDeferredUntil else { return false }
        if debugTag.hasPrefix("sourcePasteDeferred") {
            return false
        }
        let now = Date()
        guard now < deadline else {
            sourcePasteFrameRecalcDeferredUntil = nil
            return false
        }
        sourcePasteFrameRecalcNeedsFlush = true
        if isSourcePasteDiagnosticsActive {
            let remainingMS = deadline.timeIntervalSince(now) * 1_000
            markSourcePasteDiagnostics("overscroll.\(debugTag).deferred")
            markdownEditorLogger.debug(
                "Source paste overscroll deferred. tag=\(debugTag, privacy: .public), remainingMS=\(remainingMS, privacy: .public), textLength=\(self.currentTextLength(), privacy: .public), frame=(\(self.frame.size.width, privacy: .public), \(self.frame.size.height, privacy: .public)), baseHeight=\(self.baseContentHeight, privacy: .public), overscroll=\(self.activeBottomOverscroll, privacy: .public)"
            )
        }
        return true
    }

    func recalcOverscroll(
        for scrollView: NSScrollView,
        targetWidth: CGFloat? = nil,
        debugTag: String = "?"
    ) {
        if shouldDeferSourcePasteFrameRecalc(debugTag: debugTag) {
            return
        }
        let diagnosticsActive = isSourcePasteDiagnosticsActive
        let totalStart = CFAbsoluteTimeGetCurrent()
        if diagnosticsActive {
            markSourcePasteDiagnostics("overscroll.\(debugTag).begin")
        }
        scrollView.contentInsets.bottom = 0

        let lineHeight = layoutBridgeDefaultLineHeight(for: self.baseFont, using: layoutBridge)
        let measureStart = CFAbsoluteTimeGetCurrent()
        let measured = measuredBaseContentHeight(minimumHeight: lineHeight)
        let measureMS = (CFAbsoluteTimeGetCurrent() - measureStart) * 1_000
        let visibleHeight = scrollView.contentView.bounds.height
        let policyStart = CFAbsoluteTimeGetCurrent()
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
        let policyMS = (CFAbsoluteTimeGetCurrent() - policyStart) * 1_000

        let baseHeightChanged = abs(measured - baseContentHeight) > 0.5
        let overscrollChanged = abs(resolvedOverscroll - activeBottomOverscroll) > 0.5
        guard baseHeightChanged || overscrollChanged else {
            let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
            if diagnosticsActive || totalMS > 20 {
                markdownEditorLogger.debug(
                    "Source paste overscroll no-op. tag=\(debugTag, privacy: .public), totalMS=\(totalMS, privacy: .public), measureMS=\(measureMS, privacy: .public), policyMS=\(policyMS, privacy: .public), measured=\(measured, privacy: .public), baseHeight=\(self.baseContentHeight, privacy: .public), overscroll=\(self.activeBottomOverscroll, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
                )
                if diagnosticsActive {
                    markSourcePasteDiagnostics("overscroll.\(debugTag).endNoop")
                }
            }
            return
        }
        baseContentHeight = measured
        activeBottomOverscroll = resolvedOverscroll
        let frameStart = CFAbsoluteTimeGetCurrent()
        applyManagedFrameSize(width: targetWidth ?? frame.size.width)
        let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
        if diagnosticsActive || totalMS > 20 {
            markdownEditorLogger.debug(
                "Source paste overscroll applied. tag=\(debugTag, privacy: .public), totalMS=\(totalMS, privacy: .public), measureMS=\(measureMS, privacy: .public), policyMS=\(policyMS, privacy: .public), frameMS=\((CFAbsoluteTimeGetCurrent() - frameStart) * 1_000, privacy: .public), measured=\(measured, privacy: .public), resolvedOverscroll=\(resolvedOverscroll, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public), targetWidth=\((targetWidth ?? self.frame.size.width), privacy: .public)"
            )
            if diagnosticsActive {
                markSourcePasteDiagnostics("overscroll.\(debugTag).endApplied")
            }
        }
    }

    func measuredBaseContentHeight(minimumHeight: CGFloat) -> CGFloat {
        let diagnosticsActive = isSourcePasteDiagnosticsActive
        let totalStart = CFAbsoluteTimeGetCurrent()
        let minimumContentHeight = ceil(max(minimumHeight, 0) + (textContainerInset.height * 2))
        guard let textLayoutManager else { return minimumContentHeight }

        let documentEnd = textLayoutManager.documentRange.endLocation

        // Anchor: ensure the last fragment is laid out (also gives a max-Y fallback
        // in case `enumerateTextSegments` misses the trailing extra-line fragment).
        var fragmentMaxY: CGFloat = 0
        let fragmentStart = CFAbsoluteTimeGetCurrent()
        textLayoutManager.enumerateTextLayoutFragments(
            from: documentEnd,
            options: [.reverse, .ensuresLayout, .ensuresExtraLineFragment]
        ) { fragment in
            fragmentMaxY = fragment.layoutFragmentFrame.maxY
            return false
        }
        let fragmentMS = (CFAbsoluteTimeGetCurrent() - fragmentStart) * 1_000

        // End-segment maxY = authoritative document height in TextKit 2.
        let segmentRange = NSTextRange(location: documentEnd)
        let ensureStart = CFAbsoluteTimeGetCurrent()
        textLayoutManager.ensureLayout(for: segmentRange)
        let ensureMS = (CFAbsoluteTimeGetCurrent() - ensureStart) * 1_000
        var segmentMaxY: CGFloat = 0
        let segmentStart = CFAbsoluteTimeGetCurrent()
        textLayoutManager.enumerateTextSegments(
            in: segmentRange,
            type: .standard,
            options: .middleFragmentsExcluded
        ) { _, rect, _, _ in
            segmentMaxY = max(segmentMaxY, rect.maxY)
            return true
        }
        let segmentMS = (CFAbsoluteTimeGetCurrent() - segmentStart) * 1_000

        let rawHeight = max(segmentMaxY, fragmentMaxY)
        let measuredHeight = ceil(rawHeight + (textContainerInset.height * 2))
        let resolved = max(measuredHeight, minimumContentHeight)
        let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
        if diagnosticsActive || totalMS > 20 {
            markdownEditorLogger.debug(
                "Source paste content height measured. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), fragmentMS=\(fragmentMS, privacy: .public), ensureMS=\(ensureMS, privacy: .public), segmentMS=\(segmentMS, privacy: .public), textLength=\(self.currentTextLength(), privacy: .public), fragmentMaxY=\(fragmentMaxY, privacy: .public), segmentMaxY=\(segmentMaxY, privacy: .public), resolved=\(resolved, privacy: .public)"
            )
        }
        return resolved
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
        let viewportWidth = contentBounds.width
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
        let lineNumberOffset = enclosingScrollView.map { activeVerticalRulerWidth(in: $0) } ?? 0
        let textContainerWidth = max(1, viewportWidth - lineNumberOffset - textContainerInset.width * 2)
        let currentContainerSize = textContainer?.size ?? .zero
        guard abs(currentContainerSize.width - textContainerWidth) > 0.5 else { return }
        textContainer?.size = NSSize(
            width: textContainerWidth,
            height: CGFloat.greatestFiniteMagnitude
        )
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        let before = enclosingScrollView?.contentView.bounds.origin
        let keyboardTraceBefore = (delegate as? NativeTextViewCoordinator)?
            .keyboardNavigationTraceDebugFields(textView: self, currentScroll: before) ?? "keyboardTraceID=0"
        if suppressAutoRevealOnce || isAutoRevealTemporarilySuppressed {
            markdownEditorLogger.debug(
                "Auto reveal suppressed. range=(\(range.location, privacy: .public), \(range.length, privacy: .public)), scroll=\(before.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), pointerLock=\(self.activePointerScrollLockOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), \(keyboardTraceBefore, privacy: .public)"
            )
            suppressAutoRevealOnce = false
            return
        }
        super.scrollRangeToVisible(range)
        let after = enclosingScrollView?.contentView.bounds.origin
        if let before,
           let after,
           (abs(before.x - after.x) > 0.5 || abs(before.y - after.y) > 0.5 || self.activePointerScrollLockOrigin != nil) {
            let keyboardTraceAfter = (delegate as? NativeTextViewCoordinator)?
                .keyboardNavigationTraceDebugFields(textView: self, currentScroll: after) ?? "keyboardTraceID=0"
            markdownEditorLogger.debug(
                "Auto reveal applied. range=(\(range.location, privacy: .public), \(range.length, privacy: .public)), before=\(self.formatDebugPoint(before), privacy: .public), after=\(self.formatDebugPoint(after), privacy: .public), pointerLock=\(self.activePointerScrollLockOrigin.map { self.formatDebugPoint($0) } ?? "nil", privacy: .public), \(keyboardTraceAfter, privacy: .public)"
            )
        }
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
        scheduleCoalescedCaretReveal(range: nil, policy: policy, reason: reason)
    }

    func scheduleRevealCharacterRangeInVisibleRect(
        _ range: NSRange,
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) {
        scheduleCoalescedCaretReveal(range: range, policy: policy, reason: reason)
    }

    func scheduleMinimalRevealSelectionInVisibleRect(reason: String) {
        if shouldSkipVisibleTypingMinimalReveal(reason: reason) {
            return
        }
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

    private func scheduleCoalescedCaretReveal(
        range: NSRange?,
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) {
        if let pendingPolicy = pendingCaretRevealPolicy {
            pendingCaretRevealPolicy = strongerCaretRevealPolicy(pendingPolicy, policy)
            pendingCaretRevealCoalescedCount += 1
        } else {
            pendingCaretRevealPolicy = policy
            pendingCaretRevealCoalescedCount = 0
        }
        pendingCaretRevealRange = range
        pendingCaretRevealReason = reason

        pendingCaretRevealWorkItem?.cancel()
        pendingCaretRevealGeneration += 1
        let generation = pendingCaretRevealGeneration
        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  generation == self.pendingCaretRevealGeneration else {
                return
            }
            let pendingPolicy = self.pendingCaretRevealPolicy ?? policy
            let pendingRange = self.pendingCaretRevealRange
            let pendingReason = self.pendingCaretRevealReason ?? reason
            let coalescedCount = self.pendingCaretRevealCoalescedCount
            self.pendingCaretRevealWorkItem = nil
            self.pendingCaretRevealPolicy = nil
            self.pendingCaretRevealRange = nil
            self.pendingCaretRevealReason = nil
            self.pendingCaretRevealCoalescedCount = 0

            if coalescedCount >= 2 {
                markdownEditorLogger.debug(
                    "Caret reveal coalesced. count=\(coalescedCount, privacy: .public), reason=\(pendingReason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: pendingPolicy), privacy: .public), range=\(pendingRange.map { "\($0.location),\($0.length)" } ?? "selection", privacy: .public)"
                )
            }

            if let pendingRange {
                self.revealCharacterRangeInVisibleRect(pendingRange, policy: pendingPolicy, reason: pendingReason)
            } else {
                self.revealSelectionInVisibleRect(policy: pendingPolicy, reason: pendingReason)
            }
        }
        pendingCaretRevealWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    private func shouldSkipVisibleTypingMinimalReveal(reason: String) -> Bool {
        guard isVisibleTypingRevealPreflightReason(reason),
              let bridge = layoutBridge,
              let visibleRange = bridge.visibleCharacterRange(in: visibleRect),
              visibleRange.location != NSNotFound,
              visibleRange.length > 0 else {
            return false
        }
        let documentLength = (string as NSString).length
        let selection = selectedRange()
        guard selection.location != NSNotFound else {
            return false
        }
        let clamped = CaretRevealPlanner.clampedRange(selection, documentLength: documentLength)
        let caretLocation = min(max(NSMaxRange(clamped), 0), documentLength)
        return caretLocation >= visibleRange.location
            && caretLocation <= NSMaxRange(visibleRange)
    }

    private func isVisibleTypingRevealPreflightReason(_ reason: String) -> Bool {
        reason == "textDidChange"
            || reason == "typing"
            || reason == "wysiwygStorageEdit"
    }

    private func strongerCaretRevealPolicy(
        _ lhs: MarkdownCaretRevealPolicy,
        _ rhs: MarkdownCaretRevealPolicy
    ) -> MarkdownCaretRevealPolicy {
        caretRevealPolicyRank(rhs) > caretRevealPolicyRank(lhs) ? rhs : lhs
    }

    private func caretRevealPolicyRank(_ policy: MarkdownCaretRevealPolicy) -> Int {
        switch policy {
        case .none:
            return 0
        case .minimal:
            return 1
        case .centerIfFarAway:
            return 2
        case .center:
            return 3
        }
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
            if !isTypingRevealReason(reason) {
                markdownEditorLogger.debug(
                    "Caret reveal already satisfied. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
                )
            }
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
            if !isTypingRevealReason(reason) {
                markdownEditorLogger.debug(
                    "Caret reveal target already reached. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
                )
            }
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
        let keyboardTrace = (delegate as? NativeTextViewCoordinator)?
            .keyboardNavigationTraceDebugFields(textView: self, currentScroll: scrollView.contentView.bounds.origin) ?? "keyboardTraceID=0"
        markdownEditorLogger.debug(
            "Caret revealed. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), caretMidY=\(caretRect.midY, privacy: .public), fromY=\(currentY, privacy: .public), targetY=\(clampedY, privacy: .public), finalY=\(finalY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public), \(keyboardTrace, privacy: .public)"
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
            || reason == "plainTypingFastPath"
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
        let diagnosticsActive = isSourcePasteDiagnosticsActive
        let totalStart = CFAbsoluteTimeGetCurrent()
        if diagnosticsActive {
            markSourcePasteDiagnostics("ensureVisibleLayout.begin")
        }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        if let visibleRange = layoutBridge?.visibleCharacterRange(in: visibleRect),
           NSIntersectionRange(visibleRange, fullRange).length > 0 {
            let ensureStart = CFAbsoluteTimeGetCurrent()
            layoutBridge?.ensureLayout(for: NSIntersectionRange(visibleRange, fullRange))
            let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
            if diagnosticsActive || totalMS > 20 || activePointerScrollLockOrigin != nil {
                markdownEditorLogger.debug(
                    "Source paste ensure visible layout. active=\(diagnosticsActive, privacy: .public), pointerLock=\((self.activePointerScrollLockOrigin != nil), privacy: .public), branch=visibleRange, totalMS=\(totalMS, privacy: .public), ensureMS=\((CFAbsoluteTimeGetCurrent() - ensureStart) * 1_000, privacy: .public), visibleRange=(\(visibleRange.location, privacy: .public), \(visibleRange.length, privacy: .public)), fullLength=\(fullRange.length, privacy: .public)"
                )
            }
        } else {
            let viewportStart = CFAbsoluteTimeGetCurrent()
            tlm.textViewportLayoutController.layoutViewport()
            let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
            if diagnosticsActive || totalMS > 20 || activePointerScrollLockOrigin != nil {
                markdownEditorLogger.debug(
                    "Source paste ensure visible layout. active=\(diagnosticsActive, privacy: .public), pointerLock=\((self.activePointerScrollLockOrigin != nil), privacy: .public), branch=layoutViewport, totalMS=\(totalMS, privacy: .public), viewportMS=\((CFAbsoluteTimeGetCurrent() - viewportStart) * 1_000, privacy: .public), fullLength=\(fullRange.length, privacy: .public)"
                )
            }
        }
        if diagnosticsActive {
            markSourcePasteDiagnostics("ensureVisibleLayout.end")
        }
    }
}
