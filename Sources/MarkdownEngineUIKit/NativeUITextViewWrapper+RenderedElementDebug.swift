//
//  NativeUITextViewWrapper+RenderedElementDebug.swift
//  MarkdownEngineUIKit
//
//  Test/debug bridge for exposing rendered Markdown element geometry.
//

#if canImport(UIKit) && canImport(SwiftUI)
import UIKit
import SwiftUI
import MarkdownEngineCore

extension NativeUITextViewWrapper.Coordinator {
    func publishRenderedElementBoxesDebug(from textView: NativeUITextView, reason: String) {
        guard let notificationName = textView.markdownConfiguration.services.bus.renderedElementBoxesDidChange,
              textView.markdownConfiguration.core.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg else {
            return
        }

        guard textView.window != nil,
              textView.bounds.width > 1,
              textView.bounds.height > 1 else {
            return
        }

        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self,
                  let textView,
                  textView.window != nil,
                  textView.bounds.width > 1,
                  textView.bounds.height > 1,
                  let displayState = self.displayState,
                  displayState.mode == .wysiwyg,
                  let notificationName = textView.markdownConfiguration.services.bus.renderedElementBoxesDidChange else {
                return
            }
            self.publishRenderedElementBoxesDebugNow(
                from: textView,
                displayState: displayState,
                notificationName: notificationName,
                reason: reason
            )
        }
    }

    private func publishRenderedElementBoxesDebugNow(
        from textView: NativeUITextView,
        displayState: MarkdownDisplayState,
        notificationName: Notification.Name,
        reason: String
    ) {
        let fullRange = NSRange(location: 0, length: textView.textStorage.length)
        let layoutRange = textView.markdownLayoutBridge.visibleCharacterRange(in: textView.bounds)
            .map { NSIntersectionRange($0, fullRange) }
            .flatMap { $0.length > 0 ? $0 : nil }
            ?? fullRange
        textView.markdownLayoutBridge.ensureLayout(for: layoutRange)

        let parsed = parsedDocument(for: displayState.storage)
        let blockOriginX = max(0, textView.textContainerInset.left - 4)
        let visibleWidth = textView.bounds.width
        let blockWidth = max(
            visibleWidth - blockOriginX - 4,
            textView.textContainer.size.width,
            1
        )
        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: displayState,
            document: parsed,
            layoutBridge: textView.markdownLayoutBridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: MarkdownViewportLayoutCoordinator.contentToViewOffset(
                    contentOffset: textView.contentOffset
                ),
                blockOriginX: blockOriginX,
                blockWidth: blockWidth,
                lineHeight: max(textView.font?.lineHeight ?? 0, (textView.font?.pointSize ?? 17) + 4),
                expandsBlockHitArea: true,
                includeTextRect: false,
                clampOriginToZero: false,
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
#endif
