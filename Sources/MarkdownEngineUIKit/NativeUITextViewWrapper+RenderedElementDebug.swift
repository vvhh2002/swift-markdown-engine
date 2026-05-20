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

        textView.markdownLayoutBridge.ensureLayout(for: NSRange(location: 0, length: textView.textStorage.length))

        let parsed = MarkdownDocumentQuery.document(text: displayState.storage)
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
                clampOriginToZero: false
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
