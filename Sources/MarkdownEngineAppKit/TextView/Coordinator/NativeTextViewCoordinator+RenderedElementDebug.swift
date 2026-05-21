//
//  NativeTextViewCoordinator+RenderedElementDebug.swift
//  MarkdownEngineAppKit
//
//  Test/debug bridge for exposing rendered Markdown element geometry.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    func publishRenderedElementBoxesDebug(from textView: NSTextView, reason: String) {
        guard let notificationName = configuration.services.bus.renderedElementBoxesDidChange,
              configuration.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg,
              let bridge = layoutBridge,
              let textContainer = textView.textContainer else {
            return
        }

        let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? (textView.string as NSString).length)
        let layoutRange = bridge.visibleCharacterRange(in: textView.visibleRect)
            .map { NSIntersectionRange($0, fullRange) }
            .flatMap { $0.length > 0 ? $0 : nil }
            ?? fullRange
        bridge.ensureLayout(for: layoutRange)

        let parsed = parsedDocument(for: displayState.storage)
        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let visibleWidth = textView.enclosingScrollView?.contentView.bounds.width
            ?? textView.visibleRect.width
        let blockOriginX = max(0, textView.textContainerOrigin.x - scrollOffset.x - 4)
        let blockWidth = max(
            visibleWidth - blockOriginX - 4,
            textContainer.containerSize.width,
            1
        )
        let baseFont = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: displayState,
            document: parsed.document,
            layoutBridge: bridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: MarkdownViewportLayoutCoordinator.contentToViewOffset(
                    contentOffset: scrollOffset,
                    contentOrigin: textView.textContainerOrigin
                ),
                blockOriginX: blockOriginX,
                blockWidth: blockWidth,
                lineHeight: max(layoutBridgeDefaultLineHeight(for: baseFont, using: bridge), baseFont.pointSize + 4),
                expandsBlockHitArea: true,
                includeTextRect: true,
                clampOriginToZero: true,
                visibleDisplayRange: layoutRange
            )
        )

        NotificationCenter.default.post(
            name: notificationName,
            object: textView,
            userInfo: [
                "reason": reason,
                "count": boxes.count,
                "boxes": MarkdownElementOverlayCoordinator.debugString(for: boxes)
            ]
        )
    }
}
