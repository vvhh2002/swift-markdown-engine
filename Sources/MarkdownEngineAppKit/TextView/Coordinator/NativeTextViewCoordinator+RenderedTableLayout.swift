//
//  NativeTextViewCoordinator+RenderedTableLayout.swift
//  MarkdownEngine
//
//  Shared rendered table layout access for AppKit WYSIWYG interaction paths.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    func renderedTableLayouts(
        intersecting displayRange: NSRange? = nil,
        in textView: NSTextView
    ) -> [RenderedTableLayout] {
        let currentDisplayState = displayState
        let parsed = currentDisplayState.map { parsedDocument(for: $0.storage).document }
        let request = RenderedTableLayoutRequest(
            displayRange: displayRange,
            textView: textView,
            layoutBridge: layoutBridge,
            parsedDocument: parsed,
            displayState: currentDisplayState,
            configuration: configuration
        )
        return renderedTableLayoutCache.layouts(
            for: request,
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    func renderedTableLayout(
        intersecting displayRange: NSRange? = nil,
        in textView: NSTextView
    ) -> RenderedTableLayout? {
        let layouts = renderedTableLayouts(intersecting: displayRange, in: textView)
        if layouts.count == 1 {
            return layouts[0]
        }
        let frames = layouts.flatMap(\.rowFrames)
        guard !frames.isEmpty else { return nil }
        let first = frames.first?.row.displayRange.location ?? 0
        let last = frames.last.map { NSMaxRange($0.row.displayRange) } ?? first
        return RenderedTableLayout(
            layoutID: "table-\(first)-\(max(0, last - first))",
            rowFrames: frames
        )
    }

    func renderedTableLayouts(
        forTableRange tableRange: NSRange,
        displayState: MarkdownDisplayState,
        in textView: NSTextView
    ) -> [RenderedTableLayout] {
        let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: tableRange)
            ?? displayState.displayRange(forStorageRange: tableRange)
        let candidateRange = displayRange.location != NSNotFound
            ? displayRange
            : nil
        return renderedTableLayouts(intersecting: candidateRange, in: textView)
    }
}
