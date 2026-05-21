//
//  NativeTextViewCoordinator+Find.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Find-in-document highlighting. The host app posts the bus notifications
//  registered in `MarkdownEditorBus.findScrollToRange` /
//  `findClearHighlights` to drive the highlight overlay; this extension
//  renders the highlights into the underlying NSTextStorage and scrolls the
//  current match into view.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    @objc func handleFindScrollToRange(_ notification: Notification) {
        guard let tv = textView,
              let info = notification.userInfo,
              let range = info["range"] as? NSRange,
              let currentIndex = info["currentIndex"] as? Int,
              let allRanges = info["allRanges"] as? [NSRange] else { return }

        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)

        // Highlight all matches; the focused match gets a stronger color.
        let theme = configuration.theme
        let matchAlpha = configuration.markers.findMatchHighlightAlpha
        let highlightColor = theme.findMatchHighlight.withAlphaComponent(matchAlpha)
        let currentHighlightColor = theme.findCurrentMatchHighlight
        AppKitRenderAdapter.applyFindHighlights(
            ranges: allRanges,
            currentIndex: currentIndex,
            matchColor: highlightColor,
            currentColor: currentHighlightColor,
            to: tv.textStorage
        )

        layoutBridge?.ensureLayout(for: NSIntersectionRange(range, fullRange))

        // Scroll to current match
        if range.location + range.length <= fullRange.length {
            if let nativeTextView = tv as? NativeTextView {
                nativeTextView.revealCharacterRangeInVisibleRect(
                    range,
                    policy: .center,
                    reason: "findScrollToRange"
                )
            } else {
                tv.scrollRangeToVisible(range)
            }
        }
    }

    @objc func handleFindClearHighlights(_ notification: Notification) {
        guard let tv = textView else { return }
        let scrollView = tv.enclosingScrollView
        let preY = scrollView?.contentView.bounds.origin.y ?? 0
        let insetsTop = scrollView?.contentInsets.top ?? 0
        let visualTopDocY = preY + insetsTop
        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        var anchorOffsetFromTop: CGFloat = 0
        var anchorRange: NSRange?
        if let bridge = layoutBridge,
           fullRange.length > 0,
           let visibleRange = bridge.visibleCharacterRange(in: tv.visibleRect) {
            let anchorLocation = min(max(visibleRange.location, 0), max(0, fullRange.length - 1))
            let anchorLength = min(max(visibleRange.length, 1), fullRange.length - anchorLocation)
            let candidate = NSRange(location: anchorLocation, length: anchorLength)
            bridge.ensureLayout(for: candidate)
            if let rect = bridge.contentRect(for: candidate) {
                anchorRange = candidate
                anchorOffsetFromTop = visualTopDocY - rect.minY
            }
        }

        AppKitRenderAdapter.clearAttribute(.backgroundColor, from: tv.textStorage, in: [fullRange])
        if let bridge = layoutBridge,
           let anchor = anchorRange {
            bridge.ensureLayout(for: anchor)
            if let rect = bridge.contentRect(for: anchor) {
                let newDocY = rect.minY + anchorOffsetFromTop
                let targetScrollY = newDocY - insetsTop
                if let cv = scrollView?.contentView, abs(cv.bounds.origin.y - targetScrollY) > 0.5 {
                    cv.scroll(to: NSPoint(x: cv.bounds.origin.x, y: targetScrollY))
                    scrollView?.reflectScrolledClipView(cv)
                }
            }
        }
    }

    @objc func handleHighlightRanges(_ notification: Notification) {
        guard let tv = textView,
              let ranges = notification.userInfo?["ranges"] as? [NSRange] else { return }
        let currentIndex = notification.userInfo?["currentIndex"] as? Int
        let theme = configuration.theme
        AppKitRenderAdapter.applyFindHighlights(
            ranges: ranges,
            currentIndex: currentIndex,
            matchColor: theme.findMatchHighlight.withAlphaComponent(configuration.markers.findMatchHighlightAlpha),
            currentColor: theme.findCurrentMatchHighlight,
            to: tv.textStorage
        )
        tv.setNeedsDisplay(tv.visibleRect)
    }

    @objc func handleClearRangeHighlights(_ notification: Notification) {
        guard let tv = textView else { return }
        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        AppKitRenderAdapter.clearAttribute(.backgroundColor, from: tv.textStorage, in: [fullRange])
        tv.setNeedsDisplay(tv.visibleRect)
    }
}
