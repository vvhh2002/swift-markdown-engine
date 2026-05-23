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

        if let nativeTextView = textView as? NativeTextView {
            nativeTextView.ensureVisibleLayout()
        }

        let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? (textView.string as NSString).length)
        let layoutRange = bridge.visibleCharacterRange(in: textView.visibleRect)
            .map { NSIntersectionRange($0, fullRange) }
            .flatMap { $0.length > 0 ? $0 : nil }
            ?? fullRange
        bridge.ensureLayout(for: layoutRange)

        let parsed = parsedDocument(for: displayState.storage)
        let displaySelection = textView.selectedRange()
        let storageSelection = displayState.storageRange(forDisplayRange: displaySelection)
        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let visibleWidth = textView.enclosingScrollView?.contentView.bounds.width
            ?? textView.visibleRect.width
        let visibleHeight = textView.enclosingScrollView?.contentView.bounds.height
            ?? textView.visibleRect.height
        let visibleWindowRect = windowRect(
            for: CGRect(x: 0, y: 0, width: visibleWidth, height: visibleHeight),
            in: textView
        )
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
                "boxes": renderedElementBoxesDebugString(boxes, in: textView),
                "visibleWidth": Double(visibleWidth),
                "visibleHeight": Double(visibleHeight),
                "scrollX": Double(scrollOffset.x),
                "scrollY": Double(scrollOffset.y),
                "visibleWindowX": Double(visibleWindowRect?.origin.x ?? .nan),
                "visibleWindowY": Double(visibleWindowRect?.origin.y ?? .nan),
                "visibleWindowWidth": Double(visibleWindowRect?.width ?? .nan),
                "visibleWindowHeight": Double(visibleWindowRect?.height ?? .nan),
                "displaySelectionLocation": displaySelection.location,
                "displaySelectionLength": displaySelection.length,
                "storageSelectionLocation": storageSelection.location,
                "storageSelectionLength": storageSelection.length,
                "selectionEntryOrigin": selectionEntryOrigin.rawValue,
                "storageLength": (displayState.storage as NSString).length,
                "displayLength": (displayState.display as NSString).length
            ]
        )
    }

    private func renderedElementBoxesDebugString(
        _ boxes: [MarkdownRenderedElementBox],
        in textView: NSTextView
    ) -> String {
        boxes.map { box in
            var fields = [
                "kind=\(box.kind)",
                "token=\(box.tokenIndex.map(String.init) ?? "-")",
                "active=\(box.isActive ? "1" : "0")",
                "displayRange=\(box.displayRange.location),\(box.displayRange.length)",
                "storageRange=\(box.storageRange.location),\(box.storageRange.length)",
                "box=\(format(box.boxRect.origin.x)),\(format(box.boxRect.origin.y)),\(format(box.boxRect.width)),\(format(box.boxRect.height))"
            ]
            if let textRect = box.textRect {
                fields.append("textBox=\(format(textRect.origin.x)),\(format(textRect.origin.y)),\(format(textRect.width)),\(format(textRect.height))")
            }
            if let windowBox = windowRect(for: box.boxRect, in: textView) {
                fields.append("windowBox=\(format(windowBox.origin.x)),\(format(windowBox.origin.y)),\(format(windowBox.width)),\(format(windowBox.height))")
            }
            if let textRect = box.textRect,
               let windowTextBox = windowRect(for: textRect, in: textView) {
                fields.append("windowTextBox=\(format(windowTextBox.origin.x)),\(format(windowTextBox.origin.y)),\(format(windowTextBox.width)),\(format(windowTextBox.height))")
            }
            fields.append("display=\(debugSnippet(box.displaySnippet))")
            fields.append("source=\(debugSnippet(box.sourceSnippet))")
            return fields.joined(separator: ";")
        }.joined(separator: "\n")
    }

    private func windowRect(for localRect: CGRect, in textView: NSTextView) -> CGRect? {
        guard localRect.isUsableForDebug,
              let window = textView.window else {
            return nil
        }
        let first = windowPoint(forViewportPoint: NSPoint(x: localRect.minX, y: localRect.minY), in: textView)
        let second = windowPoint(forViewportPoint: NSPoint(x: localRect.maxX, y: localRect.maxY), in: textView)
        let firstTopLeftY = window.frame.height - first.y
        let secondTopLeftY = window.frame.height - second.y
        let minX = min(first.x, second.x)
        let minY = min(firstTopLeftY, secondTopLeftY)
        return CGRect(
            x: minX,
            y: minY,
            width: abs(second.x - first.x),
            height: abs(secondTopLeftY - firstTopLeftY)
        )
    }

    private func windowPoint(forViewportPoint point: NSPoint, in textView: NSTextView) -> NSPoint {
        guard let clipView = textView.enclosingScrollView?.contentView else {
            return textView.convert(point, to: nil)
        }
        let pointInClipBounds = NSPoint(
            x: clipView.bounds.origin.x + point.x,
            y: clipView.bounds.origin.y + point.y
        )
        return clipView.convert(pointInClipBounds, to: nil)
    }

    private func format(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private func debugSnippet(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
    }
}

private extension CGRect {
    var isUsableForDebug: Bool {
        !isNull
            && !isInfinite
            && origin.x.isFinite
            && origin.y.isFinite
            && width.isFinite
            && height.isFinite
            && width > 0
            && height > 0
    }
}
