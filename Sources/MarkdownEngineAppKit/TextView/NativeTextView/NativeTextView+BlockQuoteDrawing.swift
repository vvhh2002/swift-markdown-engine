//
//  NativeTextView+BlockQuoteDrawing.swift
//  MarkdownEngine
//
//  Draws continuous blockquote bars across TextKit 2 layout fragments.
//

import AppKit
import MarkdownEngineCore

extension NativeTextView {
    func drawMarkdownBlockQuoteBars(in dirtyRect: NSRect) {
        guard let textLayoutManager,
              let textStorage,
              let textContentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
              textStorage.length > 0 else {
            return
        }

        let queryRange = blockQuoteVisibleDocumentRange(
            in: dirtyRect.insetBy(dx: 0, dy: -64),
            textLayoutManager: textLayoutManager,
            textContentStorage: textContentStorage
        )
        guard let queryRange, queryRange.length > 0 else { return }

        let sourceRuns = blockQuoteSourceRuns(in: queryRange, textStorage: textStorage)
        let barRuns = MarkdownBlockQuoteRunMerging.visualBarRuns(from: sourceRuns, in: textStorage.string)
        guard !barRuns.isEmpty else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        for run in barRuns {
            guard let yRange = blockQuoteVerticalBounds(
                for: run.range,
                textLayoutManager: textLayoutManager,
                textContentStorage: textContentStorage
            ) else {
                continue
            }
            let color = (textStorage.attribute(.blockQuoteBarColor, at: run.range.location, effectiveRange: nil) as? NSColor)
                ?? configuration.theme.mutedText
            let backgroundColor = (textStorage.attribute(.blockQuoteBackgroundColor, at: run.range.location, effectiveRange: nil) as? NSColor)
                ?? configuration.theme.blockQuoteBackground
            drawMarkdownBlockQuoteBackground(yRange: yRange, color: backgroundColor, dirtyRect: dirtyRect)
            drawMarkdownBlockQuoteBar(depth: run.depth, yRange: yRange, color: color, dirtyRect: dirtyRect)
        }
    }

    private func blockQuoteVisibleDocumentRange(
        in rect: NSRect,
        textLayoutManager: NSTextLayoutManager,
        textContentStorage: NSTextContentStorage
    ) -> NSRange? {
        var lowerBound = Int.max
        var upperBound = 0
        let origin = textContainerOrigin

        textLayoutManager.enumerateTextLayoutFragments(
            from: textLayoutManager.documentRange.location,
            options: [.ensuresLayout]
        ) { fragment in
            let frame = fragment.layoutFragmentFrame.offsetBy(dx: origin.x, dy: origin.y)
            if frame.maxY < rect.minY {
                return true
            }
            if frame.minY > rect.maxY {
                return false
            }
            guard let fragmentRange = fragmentDocumentRange(for: fragment, textContentStorage: textContentStorage) else {
                return true
            }
            lowerBound = min(lowerBound, fragmentRange.location)
            upperBound = max(upperBound, NSMaxRange(fragmentRange))
            return true
        }

        guard lowerBound != Int.max, upperBound > lowerBound else { return nil }
        let nsText = string as NSString
        return nsText.paragraphRange(for: NSRange(location: lowerBound, length: upperBound - lowerBound))
    }

    private func blockQuoteSourceRuns(in range: NSRange, textStorage: NSTextStorage) -> [MarkdownBlockQuoteRun] {
        var runs: [MarkdownBlockQuoteRun] = []
        textStorage.enumerateAttribute(.blockQuoteLevel, in: range, options: []) { value, attrRange, _ in
            guard let level = blockQuoteLevel(from: value), level > 0 else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0 else { return }
            runs.append(MarkdownBlockQuoteRun(range: intersection, level: level))
        }
        return runs
    }

    private func blockQuoteVerticalBounds(
        for documentRange: NSRange,
        textLayoutManager: NSTextLayoutManager,
        textContentStorage: NSTextContentStorage
    ) -> ClosedRange<CGFloat>? {
        guard let startLocation = textContentStorage.location(
            textContentStorage.documentRange.location,
            offsetBy: documentRange.location
        ) else {
            return nil
        }

        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        let origin = textContainerOrigin

        textLayoutManager.enumerateTextLayoutFragments(from: startLocation, options: [.ensuresLayout]) { fragment in
            guard let fragmentRange = fragmentDocumentRange(for: fragment, textContentStorage: textContentStorage) else {
                return true
            }
            if fragmentRange.location >= NSMaxRange(documentRange) {
                return false
            }

            let intersection = NSIntersectionRange(fragmentRange, documentRange)
            guard intersection.length > 0 else { return true }
            let localRange = NSRange(
                location: intersection.location - fragmentRange.location,
                length: intersection.length
            )
            let fragmentOriginY = origin.y + fragment.layoutFragmentFrame.minY

            for lineFragment in fragment.textLineFragments {
                guard NSIntersectionRange(localRange, lineFragment.characterRange).length > 0 else { continue }
                let bounds = lineFragment.typographicBounds
                minY = min(minY, fragmentOriginY + bounds.minY)
                maxY = max(maxY, fragmentOriginY + bounds.maxY)
            }

            return true
        }

        guard minY.isFinite, maxY.isFinite, maxY > minY else { return nil }
        return minY...maxY
    }

    private func fragmentDocumentRange(
        for fragment: NSTextLayoutFragment,
        textContentStorage: NSTextContentStorage
    ) -> NSRange? {
        let start = textContentStorage.offset(
            from: textContentStorage.documentRange.location,
            to: fragment.rangeInElement.location
        )
        let end = textContentStorage.offset(
            from: textContentStorage.documentRange.location,
            to: fragment.rangeInElement.endLocation
        )
        guard start != NSNotFound, end != NSNotFound, end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private func blockQuoteLevel(from value: Any?) -> Int? {
        if let intValue = value as? Int {
            return intValue
        }
        if let numberValue = value as? NSNumber {
            return numberValue.intValue
        }
        return nil
    }

    private func drawMarkdownBlockQuoteBackground(
        yRange: ClosedRange<CGFloat>,
        color: NSColor,
        dirtyRect: NSRect
    ) {
        guard color.alphaComponent > 0 else { return }
        let containerWidth = textLayoutManager?.textContainer?.size.width ?? bounds.width
        let rect = NSRect(
            x: textContainerOrigin.x,
            y: yRange.lowerBound,
            width: containerWidth,
            height: yRange.upperBound - yRange.lowerBound
        )
        guard rect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { return }
        color.setFill()
        NSBezierPath(rect: rect).fill()
    }

    private func drawMarkdownBlockQuoteBar(
        depth: Int,
        yRange: ClosedRange<CGFloat>,
        color: NSColor,
        dirtyRect: NSRect
    ) {
        let indentPerLevel = configuration.blockQuote.indentPerLevel
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let barWidth = max(2, min(4, floor(indentPerLevel * 0.16)))
        let horizontalInset = max(4, floor((indentPerLevel - barWidth) * 0.25))

        func snap(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        let snappedY = floor(yRange.lowerBound * scale) / scale
        let snappedMaxY = ceil(yRange.upperBound * scale) / scale
        guard snappedMaxY > snappedY else { return }

        let x = snap(textContainerOrigin.x + horizontalInset + (CGFloat(max(depth, 1) - 1) * indentPerLevel))
        let rect = NSRect(
            x: x,
            y: snappedY,
            width: snap(barWidth),
            height: snappedMaxY - snappedY
        )
        guard rect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { return }

        color.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
    }
}
