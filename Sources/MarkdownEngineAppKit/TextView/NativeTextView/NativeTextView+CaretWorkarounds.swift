//
//  NativeTextView+CaretWorkarounds.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Caret-indicator workarounds: block-image hide/resize + trailing-`\n` Y-snap (FB22524198).
//

import AppKit
import MarkdownEngineCore

extension NativeTextView {
    override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restartFlag)
        applyBlockImageCaretPolicy()
        DispatchQueue.main.async { [weak self] in self?.fixPhantomTrailingCaret() }
    }

    func applyBlockImageCaretPolicy() {
        let indicators = subviews.filter { type(of: $0) == NSTextInsertionIndicator.self }
        guard !indicators.isEmpty else { return }

        var hide = false
        var resize = false
        if let ts = textStorage {
            let sel = selectedRange()
            if sel.length != 0 || sel.location > ts.length {
                hide = true
            } else if sel.location < ts.length {
                let paraRange = (ts.string as NSString).paragraphRange(
                    for: NSRange(location: sel.location, length: 0)
                )
                ts.enumerateAttribute(.latexIsBlock, in: paraRange, options: []) { value, range, stop in
                    guard value as? Bool == true else { return }
                    if ts.attribute(.latexBlockOffsetY, at: range.location, effectiveRange: nil) != nil {
                        resize = true
                    } else {
                        hide = true
                        stop.pointee = true
                    }
                }
            }
        }

        for sub in indicators {
            if !hide && resize { resizeIndicatorToLayoutCaret(sub) }
            if sub.isHidden != hide { sub.isHidden = hide }
        }
    }

    func refreshInsertionPointAfterPointerSelectionCorrection(
        from previousSelection: NSRange,
        to correctedSelection: NSRange
    ) {
        guard correctedSelection.length == 0 else { return }

        let documentLength = currentTextLength()
        for location in [previousSelection.location, correctedSelection.location] {
            guard let refreshRange = caretRefreshRange(near: location, documentLength: documentLength) else {
                continue
            }
            layoutBridge?.ensureLayout(for: refreshRange)
            layoutBridge?.invalidateDisplay(forCharacterRange: refreshRange)
        }

        updateInsertionPointStateAndRestartTimer(true)
        applyBlockImageCaretPolicy()
        fixPhantomTrailingCaret()

        let indicator = subviews.first { type(of: $0) == NSTextInsertionIndicator.self }
        let indicatorFrame = indicator.map { formatDebugRect($0.frame) } ?? "nil"
        let scrollOffset = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let windowKey = window?.isKeyWindow ?? false
        let firstResponderIsTextView = window?.firstResponder === self
        markdownEditorLogger.debug(
            "Pointer static click caret refreshed. from=(\(previousSelection.location, privacy: .public), \(previousSelection.length, privacy: .public)), to=(\(correctedSelection.location, privacy: .public), \(correctedSelection.length, privacy: .public)), indicator=\(indicatorFrame, privacy: .public), hidden=\(indicator?.isHidden ?? false, privacy: .public), scroll=\(self.formatDebugPoint(scrollOffset), privacy: .public), visible=\(self.formatDebugRect(self.visibleRect), privacy: .public), windowKey=\(windowKey, privacy: .public), firstResponderIsTextView=\(firstResponderIsTextView, privacy: .public)"
        )
        markdownEditorUITestLog(
            "Pointer static click caret refreshed. from=(\(previousSelection.location), \(previousSelection.length)), to=(\(correctedSelection.location), \(correctedSelection.length)), indicator=\(indicatorFrame), hidden=\(indicator?.isHidden ?? false), scroll=\(formatDebugPoint(scrollOffset)), visible=\(formatDebugRect(visibleRect)), windowKey=\(windowKey), firstResponderIsTextView=\(firstResponderIsTextView)"
        )
    }

    func insertionPointRect(forCollapsedSelection selection: NSRange) -> CGRect? {
        guard selection.length == 0,
              let textLayoutManager,
              let textContentStorage = textLayoutManager.textContentManager as? NSTextContentStorage else {
            return nil
        }

        if let renderedTableRect = renderedTableInsertionPointRect(forCollapsedSelection: selection) {
            return renderedTableRect
        }

        let documentLength = currentTextLength()
        let location = min(max(0, selection.location), documentLength)
        if let refreshRange = caretRefreshRange(near: location, documentLength: documentLength) {
            layoutBridge?.ensureLayout(for: refreshRange)
        } else {
            textLayoutManager.textViewportLayoutController.layoutViewport()
        }

        guard let documentLocation = textContentStorage.location(
            textContentStorage.documentRange.location,
            offsetBy: location
        ) else {
            return nil
        }

        var layoutRect: CGRect?
        textLayoutManager.enumerateTextSegments(
            in: NSTextRange(location: documentLocation),
            type: .standard,
            options: [.rangeNotRequired]
        ) { _, frame, _, _ in
            layoutRect = frame
            return false
        }
        return layoutRect
    }

    private func renderedTableInsertionPointRect(forCollapsedSelection selection: NSRange) -> CGRect? {
        guard configuration.editingMode == .wysiwyg,
              selection.length == 0,
              let coordinator = delegate as? NativeTextViewCoordinator,
              let sourceText = coordinator.displayState?.storage else {
            return nil
        }
        let sourceSelection: NSRange
        if let pointerSelection = coordinator.pendingRenderedTablePointerSourceSelection,
           pointerSelection.displaySelection == selection,
           Date().timeIntervalSince(pointerSelection.createdAt) <= 1.0 {
            sourceSelection = pointerSelection.sourceSelection
        } else {
            sourceSelection = coordinator.storageSelectionRange(forDisplaySelection: selection)
        }

        let probeLocation = min(max(0, selection.location), max(0, textStorage?.length ?? 0))
        let probeStart = max(0, probeLocation - 1)
        let probeLength = min(max(0, (textStorage?.length ?? 0) - probeStart), 2)
        let probeRange = probeLength > 0
            ? NSRange(location: probeStart, length: probeLength)
            : nil
        var layouts = coordinator.renderedTableLayouts(
            intersecting: probeRange,
            in: self
        )
        if layouts.isEmpty {
            layouts = coordinator.renderedTableLayouts(in: self)
        }
        guard !layouts.isEmpty else { return nil }

        let sourceLocation = sourceSelection.location
        for rowFrame in layouts.flatMap(\.rowFrames) {
            for cellFrame in rowFrame.cellFrames {
                guard let sourceRange = cellFrame.cell.sourceRange,
                      selection.location >= cellFrame.cell.displayRange.location,
                      selection.location <= NSMaxRange(cellFrame.cell.displayRange),
                      sourceLocation >= sourceRange.location,
                      sourceLocation <= NSMaxRange(sourceRange),
                      let contentOffset = RenderedTableLayout.contentOffset(
                          forSourceLocation: sourceLocation,
                          in: cellFrame.cell,
                          sourceText: sourceText
                      ) else {
                    continue
                }
                return RenderedTableLayout.caretRect(
                    forContentOffset: contentOffset,
                    in: cellFrame
                )
            }
        }
        return nil
    }

    private func caretRefreshRange(near location: Int, documentLength: Int) -> NSRange? {
        guard documentLength > 0 else { return nil }
        let clampedLocation = min(max(0, location), documentLength)
        if clampedLocation < documentLength {
            return NSRange(location: clampedLocation, length: 1)
        }
        return NSRange(location: documentLength - 1, length: 1)
    }

    /// After collapsed→visible, the indicator frame stays at image height; snap it to the layout manager's actual caret rect.
    func resizeIndicatorToLayoutCaret(_ indicator: NSView) {
        guard let tlm = textLayoutManager,
              let tcs = tlm.textContentManager as? NSTextContentStorage,
              let docLoc = tcs.location(tcs.documentRange.location, offsetBy: selectedRange().location) else { return }
        var layoutRect: CGRect?
        tlm.enumerateTextSegments(in: NSTextRange(location: docLoc), type: .standard, options: [.rangeNotRequired]) { _, f, _, _ in
            layoutRect = f; return false
        }
        guard let r = layoutRect, r.height > 0,
              indicator.frame.height > r.height + 1 else { return }
        isApplyingCaretShift = true
        indicator.frame = CGRect(x: indicator.frame.origin.x, y: r.origin.y,
                                 width: indicator.frame.width, height: r.height)
        isApplyingCaretShift = false
    }

    /// FB22524198: AppKit drops the trailing-`\n` caret onto the previous line's top — snap it to `lastLineMaxY + paragraphSpacing` instead. (Companion to FB15131180; this one fixes Y, the other fixes height.)
    func fixPhantomTrailingCaret() {
        if let indicator = subviews.first(where: { type(of: $0) == NSTextInsertionIndicator.self }),
           observedCaretIndicator !== indicator {
            caretIndicatorObservation?.invalidate()
            observedCaretIndicator = indicator
            caretIndicatorObservation = indicator.observe(\.frame, options: [.new]) { [weak self] _, _ in
                guard let self, !self.isApplyingCaretShift else { return }
                self.applyBlockImageCaretPolicy()
                self.fixPhantomTrailingCaret()
            }
        }
        guard let ts = textStorage, let indicator = observedCaretIndicator,
              let tlm = textLayoutManager,
              let tcs = tlm.textContentManager as? NSTextContentStorage else { return }
        let sel = selectedRange()
        let ns = ts.string as NSString
        guard sel.length == 0, sel.location == ns.length, ns.length > 0,
              ns.character(at: ns.length - 1) == 0x0A,
              let trailingLoc = tcs.location(tcs.documentRange.location, offsetBy: ns.length - 1) else {
            return
        }
        var desiredY: CGFloat?
        tlm.enumerateTextLayoutFragments(from: trailingLoc, options: [.ensuresLayout]) { fragment in
            // Use the LAST text line (length > 0) so multi-line wrapped paragraphs aren't pulled to the first line.
            let lastTextLine = fragment.textLineFragments.last { $0.characterRange.length > 0 }
                ?? fragment.textLineFragments.last
            guard let line = lastTextLine else { return false }
            let lineMaxY = fragment.layoutFragmentFrame.origin.y + line.typographicBounds.maxY
            let style = ts.attribute(.paragraphStyle, at: ns.length - 1, effectiveRange: nil) as? NSParagraphStyle
            // Layout-fragment Y is textContainer-relative; the indicator frame is textView-relative — add the textContainerInset offset so the snap stays correct when an embedder configures non-zero text insets.
            desiredY = lineMaxY + (style?.paragraphSpacing ?? 0) + self.textContainerInset.height
            return false
        }
        guard let desiredY, abs(indicator.frame.origin.y - desiredY) >= 0.5 else { return }
        isApplyingCaretShift = true
        indicator.frame.origin.y = desiredY
        isApplyingCaretShift = false
    }
}
