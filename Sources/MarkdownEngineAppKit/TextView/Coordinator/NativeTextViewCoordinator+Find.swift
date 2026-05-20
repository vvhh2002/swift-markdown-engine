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

        if let tlm = tv.textLayoutManager {
            tlm.ensureLayout(for: tlm.documentRange)
        }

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
        var anchorOffsetFromTop: CGFloat = 0
        var anchorTextRange: NSTextRange? = nil
        if let tlm = tv.textLayoutManager {
            tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { fragment in
                let frame = fragment.layoutFragmentFrame
                if frame.maxY < visualTopDocY { return true }
                anchorTextRange = fragment.rangeInElement
                anchorOffsetFromTop = visualTopDocY - frame.minY
                return false
            }
        }

        let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
        AppKitRenderAdapter.clearAttribute(.backgroundColor, from: tv.textStorage, in: [fullRange])
        if let tlm = tv.textLayoutManager {
            tlm.ensureLayout(for: tlm.documentRange)
        }

        if let tlm = tv.textLayoutManager, let anchor = anchorTextRange {
            tlm.enumerateTextLayoutFragments(from: anchor.location, options: [.ensuresLayout]) { fragment in
                let newDocY = fragment.layoutFragmentFrame.minY + anchorOffsetFromTop
                let targetScrollY = newDocY - insetsTop
                if let cv = scrollView?.contentView, abs(cv.bounds.origin.y - targetScrollY) > 0.5 {
                    cv.scroll(to: NSPoint(x: cv.bounds.origin.x, y: targetScrollY))
                    scrollView?.reflectScrolledClipView(cv)
                }
                return false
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
