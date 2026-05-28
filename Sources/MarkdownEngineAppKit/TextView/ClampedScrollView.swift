//
//  ClampedScrollView.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Scroll view that keeps vertical scrolling within a clean top and bottom range.
import AppKit
import MarkdownEngineCore

final class ClampedScrollView: NSScrollView {
    /// Saved at the start of every live-resize (including spurious one-click resizes triggered by edge-cursor clicks) so the position is restored when the resize ends. Without this, NSScrollView's default top-anchor-during-resize would jolt a bottom-anchored user back up by hundreds of points on a single edge click.
    private var scrollYBeforeLiveResize: CGFloat?

    override func scrollWheel(with event: NSEvent) {
        if let nativeTextView = documentView as? NativeTextView,
           nativeTextView.consumePostClickMomentumScrollIfNeeded(event) {
            return
        }
        (documentView as? NativeTextView)?.recordUserScrollWheelEvent(event)
        super.scrollWheel(with: event)
        clampToInsets()
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        scrollYBeforeLiveResize = contentView.bounds.origin.y
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if let y = scrollYBeforeLiveResize {
            let before = contentView.bounds.origin
            contentView.scroll(to: NSPoint(x: contentView.bounds.origin.x, y: y))
            reflectScrolledClipView(contentView)
            let after = contentView.bounds.origin
            if abs(before.x - after.x) > 0.5 || abs(before.y - after.y) > 0.5 {
                markdownEditorLogger.debug(
                    "Scroll live resize restore. before=(\(before.x, privacy: .public), \(before.y, privacy: .public)), after=(\(after.x, privacy: .public), \(after.y, privacy: .public)), targetY=\(y, privacy: .public)"
                )
            }
            clampToInsets()
        }
        scrollYBeforeLiveResize = nil
    }

    func clampToInsets() {
        guard let doc = documentView else { return }
        if let nativeTextView = doc as? NativeTextView,
           let lockedOrigin = nativeTextView.pointerScrollLockOriginForClamp(
            currentEvent: NSApplication.shared.currentEvent
           ) {
            let current = contentView.bounds.origin
            if abs(current.x - lockedOrigin.x) > 0.5 || abs(current.y - lockedOrigin.y) > 0.5 {
                contentView.scroll(to: lockedOrigin)
                reflectScrolledClipView(contentView)
                markdownEditorLogger.debug(
                    "Scroll clamp applied. reason=pointerLock, before=(\(current.x, privacy: .public), \(current.y, privacy: .public)), after=(\(lockedOrigin.x, privacy: .public), \(lockedOrigin.y, privacy: .public)), textLength=\(nativeTextView.currentTextLength(), privacy: .public)"
                )
            }
            return
        }
        let minY = -contentInsets.top
        // Use the real content height (not the inflated frame) so small
        // documents can't scroll past their actual content.
        let realHeight = (doc as? NativeTextView)?.scrollableContentHeight ?? doc.bounds.height
        let maxY = max(minY, realHeight - contentView.bounds.height)
        let b = contentView.bounds
        let clampedY = min(max(b.origin.y, minY), maxY)
        if clampedY != b.origin.y {
            contentView.scroll(to: NSPoint(x: b.origin.x, y: clampedY))
            reflectScrolledClipView(contentView)
            let viewportHeight = contentView.bounds.height
            markdownEditorLogger.debug(
                "Scroll clamp applied. reason=insets, before=(\(b.origin.x, privacy: .public), \(b.origin.y, privacy: .public)), after=(\(b.origin.x, privacy: .public), \(clampedY, privacy: .public)), minY=\(minY, privacy: .public), maxY=\(maxY, privacy: .public), realHeight=\(realHeight, privacy: .public), viewportHeight=\(viewportHeight, privacy: .public)"
            )
        }
    }
}
