//
//  NativeTextViewCoordinator+RenderedTableLayout.swift
//  MarkdownEngine
//
//  Shared rendered table layout access for AppKit WYSIWYG interaction paths.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    /// A table row is styled for the width its table has. The first styling of a
    /// document can run before the text view has a width, and a window resize
    /// changes it, so rows styled at another width are styled once more whenever
    /// the text layout is configured again.
    func restyleTablesStyledAtAnotherWidth(in textView: NativeTextView) {
        guard let width = layoutBridge?.tableLayoutWidth,
              width != tableStylingWidth else {
            return
        }
        tableStylingWidth = width
        guard configuration.editingMode == .wysiwyg,
              let displayState,
              displayState.mode == .wysiwyg else {
            return
        }
        let rows = renderedTableLayouts(intersecting: nil, in: textView)
            .flatMap { $0.rowFrames.map(\.row.displayRange) }
        guard !rows.isEmpty else { return }
        let nsDisplay = textView.string as NSString
        restyleTextView(
            textView,
            paragraphCandidates: rows.map { nsDisplay.paragraphRange(for: $0) }
        )
    }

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
