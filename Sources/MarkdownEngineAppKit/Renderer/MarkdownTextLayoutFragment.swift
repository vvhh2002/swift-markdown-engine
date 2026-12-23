//
//  MarkdownTextLayoutFragment.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 12.04.26.
//
//  TextKit 2 replacement for CodeBlockLayoutManager.
//  Draws code-block backgrounds, LaTeX images, and task checkboxes
//  via NSTextLayoutFragment instead of NSLayoutManager glyph overrides.

import AppKit
import MarkdownEngineCore
import MarkdownEngineTextKit2Support

// MARK: - Custom attribute keys for rendering overlays

extension NSAttributedString.Key {
    static let latexImage = NSAttributedString.Key("LatexRenderedImage")
    static let latexBounds = NSAttributedString.Key("LatexImageBounds")
    static let latexIsBlock = NSAttributedString.Key("LatexIsBlock")
    static let latexBlockOffsetY = NSAttributedString.Key("LatexBlockOffsetY")
}

final class MarkdownTextLayoutFragment: NSTextLayoutFragment {
    private static let sourcePreviewLabelFontSize: CGFloat = 13

    private enum SourcePreviewContainerDrawPass {
        case fill
        case stroke
    }

    private struct SourcePreviewLineRect {
        let range: NSRange
        let rect: CGRect
    }

    private struct CodeBlockBackgroundLine {
        let range: NSRange
        let rect: CGRect
    }

    private struct TableRowDrawInfo {
        let key: Int
        var range: NSRange
        var rect: CGRect
        var cellFrames: [RenderedTableLayout.CellFrame]?
        var separatorXPositions: [CGFloat]
    }

    private enum TableRowDrawPass {
        case background
        case foreground
        case border

        var debugName: String {
            switch self {
            case .background:
                return "background"
            case .foreground:
                return "foreground"
            case .border:
                return "border"
            }
        }
    }

    // MARK: - FB15131180

    /// Maps to TextKit-2's private `extraLineFragmentAttributes` selector so we can pin the trailing extra-line metrics to body font; otherwise a trailing heading paragraph inflates `usageBoundsForTextContainer` by ~30pt when the caret enters it. Pattern from STTextView.
    @objc(extraLineFragmentAttributes)
    dynamic var stExtraLineFragmentAttributes: NSDictionary?

    // MARK: - Rendering surface

    /// Extend rendering bounds for code-block backgrounds (full container width)
    /// and block images drawn below text via paragraphSpacing.
    override var renderingSurfaceBounds: CGRect {
        var bounds = super.renderingSurfaceBounds
        let containerWidth = textLayoutManager?.textContainer?.size.width ?? bounds.width
        if hasCodeBlockBackground || hasHorizontalRule || hasMarkdownTable || hasSourcePreviewContainer {
            // Extend left to container edge for block backgrounds and quote bars.
            bounds.origin.x = -layoutFragmentFrame.origin.x
            bounds.size.width = containerWidth
        }
        if hasCodeBlockBackground && usesContinuousCodeBlockBackground {
            bounds = bounds.insetBy(dx: 0, dy: -64)
        }
        if hasMarkdownTable {
            bounds = bounds.insetBy(dx: 0, dy: -renderedTableSurfaceExpansion)
        }
        if hasSourcePreviewContainer {
            let horizontalPadding: CGFloat = 32
            let previewSurface = CGRect(
                x: -layoutFragmentFrame.origin.x - horizontalPadding,
                y: bounds.minY - 12,
                width: containerWidth + horizontalPadding * 2,
                height: bounds.height + 24
            )
            bounds = bounds.union(previewSurface)
            if let range = fragmentNSRange {
                let containerRanges = sourcePreviewContainerRanges(intersecting: range)
                for containerRange in containerRanges {
                    guard let labelRange = sourcePreviewLabelRange(in: containerRange),
                          NSIntersectionRange(labelRange, range).length > 0 else {
                        continue
                    }
                    let visualRange = sourcePreviewVisualRange(
                        containerRange: containerRange,
                        labelRange: labelRange
                    )
                    for rect in sourcePreviewContentRects(forDocumentRange: visualRange, point: .zero) {
                        bounds = bounds.union(rect.insetBy(dx: -horizontalPadding, dy: -24))
                    }
                }
                for rect in sourcePreviewAttachmentRects(forDocumentRange: range, point: .zero) {
                    bounds = bounds.union(rect.insetBy(dx: -horizontalPadding, dy: -24))
                }
            }
        }
        // Extend bounds to cover block images that render below the text line
        // (visibleSource mode uses paragraphSpacing to create space for the image).
        for rect in blockImageRects(at: .zero) {
            bounds = bounds.union(rect)
        }
        return bounds
    }

    // MARK: - Drawing

    override func draw(at point: CGPoint, in context: CGContext) {
        // 1. Code-block backgrounds (behind text)
        drawCodeBlockBackground(at: point, in: context)
        drawSourcePreviewContainers(at: point, in: context, pass: .fill)
        drawTableBackgrounds(at: point, in: context)

        // 2. LaTeX images and horizontal rules (behind text)
        drawHorizontalRules(at: point, in: context)
        drawLatexImages(at: point, in: context)

        // 3. Normal text, minus the lines that only back a rendered table
        drawBackingText(at: point, in: context)

        // 4. Rendered table text is drawn inside cell rects so long cells wrap per column.
        drawTableForegrounds(at: point, in: context)

        // 5. Preview/table borders and task checkboxes (on top of text)
        drawSourcePreviewContainers(at: point, in: context, pass: .stroke)
        drawTableBorders(at: point, in: context)
        drawTaskCheckboxes(at: point, in: context)
    }

    // MARK: - Helpers

    /// NSRange in the document for this fragment's content.
    private var fragmentNSRange: NSRange? {
        guard let tcs = textLayoutManager?.textContentManager as? NSTextContentStorage else { return nil }
        let start = tcs.offset(from: tcs.documentRange.location, to: rangeInElement.location)
        let end = tcs.offset(from: tcs.documentRange.location, to: rangeInElement.endLocation)
        guard start != NSNotFound, end != NSNotFound, end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private var textStorage: NSTextStorage? {
        (textLayoutManager?.textContentManager as? NSTextContentStorage)?.textStorage
    }

    private var effectiveFragmentHeight: CGFloat {
        var height = layoutFragmentFrame.height
        if textLineFragments.count > 1,
           let lastLineFragment = textLineFragments.last,
           lastLineFragment.characterRange.length == 0 {
            height -= lastLineFragment.typographicBounds.height
        }
        return max(0, height)
    }

    /// Returns the drawing position for a character at `docIndex` (document-level NSRange location).
    /// `point` is the draw origin passed to `draw(at:in:)`.
    private func drawPosition(forDocumentCharAt docIndex: Int, point: CGPoint) -> (x: CGFloat, baselineY: CGFloat, lineHeight: CGFloat)? {
        guard let fragRange = fragmentNSRange else { return nil }
        let localIndex = docIndex - fragRange.location
        guard localIndex >= 0 else { return nil }

        // NSTextLineFragment.typographicBounds.origin.y is already relative to the
        // parent layout fragment, so we use it directly — accumulating per-line
        // heights would double-count the inter-line offset on wrapped lines.
        for lineFragment in textLineFragments {
            let lr = lineFragment.characterRange
            if localIndex >= lr.location && localIndex < lr.location + lr.length {
                let charPos = lineFragment.locationForCharacter(at: localIndex)
                let tb = lineFragment.typographicBounds
                return (
                    x: point.x + tb.origin.x + charPos.x,
                    baselineY: point.y + tb.origin.y + charPos.y,
                    lineHeight: tb.height
                )
            }
        }
        return nil
    }

    private func drawPositionAcrossLayout(
        forDocumentCharAt docIndex: Int,
        point: CGPoint
    ) -> (x: CGFloat, baselineY: CGFloat, lineHeight: CGFloat)? {
        guard let textLayoutManager,
              let textContentManager = textLayoutManager.textContentManager,
              let textRange = NSTextRange(
                markdownNSRange: NSRange(location: docIndex, length: 1),
                in: textContentManager
              ) else {
            return drawPosition(forDocumentCharAt: docIndex, point: point)
        }

        textLayoutManager.ensureLayout(for: textRange)
        var result: (x: CGFloat, baselineY: CGFloat, lineHeight: CGFloat)?
        textLayoutManager.markdownEnumerateTextLayoutFragments(
            in: textRange,
            options: [.ensuresLayout]
        ) { [weak self] layoutFragment in
            guard let self,
                  let fragmentRange = NSRange(
                    markdownTextRange: layoutFragment.rangeInElement,
                    in: textContentManager
                  ) else {
                return true
            }
            let localIndex = docIndex - fragmentRange.location
            guard localIndex >= 0 else { return true }

            for lineFragment in layoutFragment.textLineFragments {
                let lineRange = lineFragment.characterRange
                guard localIndex >= lineRange.location,
                      localIndex < lineRange.location + lineRange.length else {
                    continue
                }
                let charPos = lineFragment.locationForCharacter(at: localIndex)
                let bounds = lineFragment.typographicBounds
                let fragmentOffset = sourcePreviewFragmentOffset(
                    for: layoutFragment,
                    point: point
                )
                result = (
                    x: fragmentOffset.x + bounds.origin.x + charPos.x,
                    baselineY: fragmentOffset.y + bounds.origin.y + charPos.y,
                    lineHeight: bounds.height
                )
                return false
            }
            return true
        }
        return result ?? drawPosition(forDocumentCharAt: docIndex, point: point)
    }

    /// Typographic bounds of the line fragment containing `localIndex`
    /// (index relative to the fragment, not the document).
    private func lineBounds(forLocalIndex localIndex: Int, point: CGPoint) -> CGRect? {
        for lineFragment in textLineFragments {
            let lr = lineFragment.characterRange
            if localIndex >= lr.location && localIndex < lr.location + lr.length {
                let tb = lineFragment.typographicBounds
                return CGRect(x: point.x + lineFragment.glyphOrigin.x + tb.origin.x,
                              y: point.y + tb.origin.y,
                              width: tb.width,
                              height: tb.height)
            }
        }
        return nil
    }

    // MARK: - Source Preview Containers

    private var hasSourcePreviewContainer: Bool {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return false }
        var found = false
        ts.enumerateAttribute(.markdownSourcePreviewContainer, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func drawSourcePreviewContainers(
        at point: CGPoint,
        in context: CGContext,
        pass: SourcePreviewContainerDrawPass
    ) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }
        var drawnRanges = Set<String>()

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        ts.enumerateAttribute(.markdownSourcePreviewContainer, in: range, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0 else { return }
            var effectiveRange = NSRange(location: NSNotFound, length: 0)
            _ = ts.attribute(
                .markdownSourcePreviewContainer,
                at: intersection.location,
                longestEffectiveRange: &effectiveRange,
                in: NSRange(location: 0, length: ts.length)
            )
            let containerRange = effectiveRange.location != NSNotFound ? effectiveRange : attrRange
            let key = "\(containerRange.location):\(containerRange.length)"
            guard drawnRanges.insert(key).inserted else { return }
            drawSourcePreviewContainer(containerRange: containerRange, point: point, pass: pass)
        }
    }

    private func sourcePreviewContainerRanges(intersecting range: NSRange) -> [NSRange] {
        guard let ts = textStorage, range.length > 0 else { return [] }
        var ranges: [NSRange] = []
        var seen = Set<String>()
        ts.enumerateAttribute(.markdownSourcePreviewContainer, in: range, options: []) { value, attrRange, _ in
            guard value != nil else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0 else { return }
            var effectiveRange = NSRange(location: NSNotFound, length: 0)
            _ = ts.attribute(
                .markdownSourcePreviewContainer,
                at: intersection.location,
                longestEffectiveRange: &effectiveRange,
                in: NSRange(location: 0, length: ts.length)
            )
            let containerRange = effectiveRange.location != NSNotFound ? effectiveRange : attrRange
            let key = "\(containerRange.location):\(containerRange.length)"
            guard seen.insert(key).inserted else { return }
            ranges.append(containerRange)
        }
        return ranges
    }

    private func drawSourcePreviewContainer(
        containerRange: NSRange,
        point: CGPoint,
        pass: SourcePreviewContainerDrawPass
    ) {
        guard let ts = textStorage,
              let fragmentRange = fragmentNSRange,
              let labelRange = sourcePreviewLabelRange(in: containerRange) else {
            return
        }
        let fragmentContainsLabel = NSIntersectionRange(labelRange, fragmentRange).length > 0
        guard let pos = fragmentContainsLabel
            ? drawPosition(forDocumentCharAt: labelRange.location, point: point)
            : drawPositionAcrossLayout(forDocumentCharAt: labelRange.location, point: point) else {
            return
        }

        let nsText = ts.string as NSString
        guard NSMaxRange(labelRange) <= nsText.length else { return }
        let label = nsText.substring(with: labelRange)
        guard !label.isEmpty else { return }

        let textView = textLayoutManager?.textContainer?.textView as? NativeTextView
        let font = NSFont.systemFont(ofSize: Self.sourcePreviewLabelFontSize, weight: .semibold)
        let textColor = textView?.configuration.theme.mutedText ?? .secondaryLabelColor
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        let textSize = (label as NSString).size(withAttributes: textAttributes)
        let horizontalPadding: CGFloat = 18
        let verticalPadding: CGFloat = 7
        let tabWidth = ceil(max(128, textSize.width + horizontalPadding * 2))
        let tabHeight = ceil(max(30, textSize.height + verticalPadding * 2))

        let localIndex = labelRange.location - fragmentRange.location
        let centerY = lineBounds(forLocalIndex: localIndex, point: point)?.midY
            ?? (pos.baselineY - font.ascender / 2)
        let scale = textLayoutManager?.textContainer?.textView?.window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let strokeWidth = max(1.0 / scale, 0.5)
        func align(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        let containerWidth = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
        let containerLeft = point.x - layoutFragmentFrame.origin.x + strokeWidth
        let containerRight = point.x - layoutFragmentFrame.origin.x + containerWidth - strokeWidth
        let tabX = align(max(containerLeft, pos.x - horizontalPadding))
        let tabRect = CGRect(
            x: tabX,
            y: align(centerY - tabHeight / 2),
            width: tabWidth,
            height: tabHeight
        )
        guard !tabRect.isEmpty, !tabRect.isNull else { return }

        let visualRange = sourcePreviewVisualRange(containerRange: containerRange, labelRange: labelRange)
        let contentRects = sourcePreviewContentRects(forDocumentRange: visualRange, point: point)
        let maxContentY = contentRects.map(\.maxY).max() ?? tabRect.maxY
        let maxContentX = contentRects.map(\.maxX).max() ?? tabRect.maxX
        let bodyTop = align(tabRect.maxY - strokeWidth)
        let bodyRight = align(max(containerRight, maxContentX + horizontalPadding, tabRect.maxX + 96))
        let bodyBottom = align(max(maxContentY + 10, bodyTop + 48))
        let bodyRect = CGRect(
            x: tabRect.minX,
            y: bodyTop,
            width: max(1, bodyRight - tabRect.minX),
            height: max(1, bodyBottom - bodyTop)
        )
        guard !bodyRect.isEmpty, !bodyRect.isNull else { return }

        let fillColor = codeBlockBackgroundColor()
        fillColor.setFill()
        textColor.withAlphaComponent(0.42).setStroke()
        let path = sourcePreviewContainerPath(
            tabRect: tabRect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2),
            bodyRect: bodyRect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2),
            radius: 9
        )
        path.lineWidth = strokeWidth
        switch pass {
        case .fill:
            guard let fillClipRect = sourcePreviewFillClipRect(
                containerRange: containerRange,
                tabRect: tabRect,
                bodyRect: bodyRect,
                point: point
            ) else {
                return
            }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: fillClipRect).addClip()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        case .stroke:
            guard fragmentContainsLabel else { return }
            path.stroke()
            drawSourcePreviewLabel(
                label,
                in: tabRect,
                textSize: textSize,
                attributes: textAttributes
            )
        }
    }

    private func sourcePreviewFillClipRect(
        containerRange: NSRange,
        tabRect: CGRect,
        bodyRect: CGRect,
        point: CGPoint
    ) -> CGRect? {
        guard let fragmentRange = fragmentNSRange else { return nil }
        let fragmentContainerRange = NSIntersectionRange(fragmentRange, containerRange)
        guard fragmentContainerRange.length > 0 else { return nil }

        var rects = lineBounds(forDocumentRange: fragmentContainerRange, point: point)
        rects.append(contentsOf: sourcePreviewAttachmentRects(
            forDocumentRange: fragmentContainerRange,
            point: point
        ))
        guard var clipRect = rects.first else { return nil }
        for rect in rects.dropFirst() {
            clipRect = clipRect.union(rect)
        }

        let verticalPadding: CGFloat = 10
        clipRect = CGRect(
            x: min(tabRect.minX, bodyRect.minX) - 1,
            y: clipRect.minY - verticalPadding,
            width: max(tabRect.maxX, bodyRect.maxX) - min(tabRect.minX, bodyRect.minX) + 2,
            height: clipRect.height + verticalPadding * 2
        )
        if let labelRange = sourcePreviewLabelRange(in: containerRange),
           NSIntersectionRange(fragmentContainerRange, labelRange).length > 0 {
            let tabBand = CGRect(
                x: tabRect.minX - 1,
                y: tabRect.minY - 1,
                width: max(tabRect.width, bodyRect.width) + 2,
                height: max(tabRect.height + 12, 1)
            )
            clipRect = clipRect.union(tabBand)
        }

        let containerRect = tabRect.union(bodyRect).insetBy(dx: -1, dy: -1)
        let clipped = clipRect.intersection(containerRect)
        return clipped.isNull || clipped.isEmpty ? nil : clipped
    }

    private func drawSourcePreviewLabel(
        _ label: String,
        in tabRect: CGRect,
        textSize: CGSize,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let textRect = CGRect(
            x: tabRect.midX - textSize.width / 2,
            y: tabRect.midY - textSize.height / 2,
            width: textSize.width + 1,
            height: textSize.height + 1
        )
        (label as NSString).draw(in: textRect, withAttributes: attributes)
    }

    private func sourcePreviewLabelRange(in containerRange: NSRange) -> NSRange? {
        guard let ts = textStorage,
              containerRange.location >= 0,
              NSMaxRange(containerRange) <= ts.length else {
            return nil
        }

        var result: NSRange?
        ts.enumerateAttribute(.markdownSourcePreviewLabel, in: containerRange, options: []) { value, attrRange, stop in
            guard value != nil else { return }
            result = attrRange
            stop.pointee = true
        }
        return result
    }

    private func sourcePreviewVisualRange(containerRange: NSRange, labelRange: NSRange) -> NSRange {
        guard let ts = textStorage else { return labelRange }
        let nsText = ts.string as NSString
        var lowerBound = labelRange.location
        var upperBound = NSMaxRange(containerRange)
        let newline = unichar(10)

        while lowerBound < upperBound,
              nsText.character(at: lowerBound) == newline {
            lowerBound += 1
        }
        while upperBound > lowerBound,
              nsText.character(at: upperBound - 1) == newline {
            upperBound -= 1
        }

        if upperBound <= lowerBound {
            return labelRange
        }
        return NSRange(location: lowerBound, length: upperBound - lowerBound)
    }

    /// The text itself, with the lines cut out that are the backing layout of a
    /// rendered table: the table draws its cells, and TextKit would paint a link's
    /// own appearance over the transparent text colour of such a line.
    private func drawBackingText(at point: CGPoint, in context: CGContext) {
        let hiddenLines = renderedTableBackingLineRects(at: point)
        guard !hiddenLines.isEmpty else {
            super.draw(at: point, in: context)
            return
        }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let clip = NSBezierPath()
        clip.windingRule = .evenOdd
        clip.appendRect(CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000))
        for line in hiddenLines {
            clip.appendRect(line)
        }
        clip.addClip()
        super.draw(at: point, in: context)
    }

    private func renderedTableBackingLineRects(at point: CGPoint) -> [CGRect] {
        guard let textStorage, let fragmentRange = fragmentNSRange else { return [] }
        return textLineFragments.compactMap { lineFragment in
            guard lineFragment.characterRange.length > 0 else { return nil }
            let location = fragmentRange.location + lineFragment.characterRange.location
            guard location < textStorage.length,
                  textStorage.attribute(.markdownRenderedTableLayoutID, at: location, effectiveRange: nil) != nil else {
                return nil
            }
            let bounds = lineFragment.typographicBounds
            return CGRect(
                x: -100_000,
                y: point.y + bounds.minY,
                width: 200_000,
                height: max(bounds.height, 1)
            )
        }
    }

    private func lineBounds(forDocumentRange documentRange: NSRange, point: CGPoint) -> [CGRect] {
        guard let fragmentRange = fragmentNSRange else { return [] }
        let intersection = NSIntersectionRange(fragmentRange, documentRange)
        guard intersection.length > 0 else { return [] }
        let localRange = NSRange(
            location: intersection.location - fragmentRange.location,
            length: intersection.length
        )

        return textLineFragments.compactMap { lineFragment -> CGRect? in
            guard NSIntersectionRange(localRange, lineFragment.characterRange).length > 0 else { return nil }
            let bounds = lineFragment.typographicBounds
            return CGRect(
                x: point.x + lineFragment.glyphOrigin.x + bounds.origin.x,
                y: point.y + bounds.origin.y,
                width: max(bounds.width, 1),
                height: max(bounds.height, 1)
            )
        }
    }

    private func sourcePreviewContentRects(forDocumentRange documentRange: NSRange, point: CGPoint) -> [CGRect] {
        let lineRects = sourcePreviewLineRectsAcrossLayout(forDocumentRange: documentRange, point: point)
        var rects = lineRects.map(\.rect)
        rects.append(contentsOf: sourcePreviewAttachmentRects(
            forDocumentRange: documentRange,
            lineRects: lineRects
        ))
        if rects.isEmpty {
            rects = lineBounds(forDocumentRange: documentRange, point: point)
            rects.append(contentsOf: sourcePreviewAttachmentRects(forDocumentRange: documentRange, point: point))
        }
        return rects
    }

    private func sourcePreviewAttachmentRects(forDocumentRange documentRange: NSRange, point: CGPoint) -> [CGRect] {
        let lineRects = sourcePreviewLineRectsAcrossLayout(forDocumentRange: documentRange, point: point)
        let globalRects = sourcePreviewAttachmentRects(forDocumentRange: documentRange, lineRects: lineRects)
        if !globalRects.isEmpty {
            return globalRects
        }
        guard let ts = textStorage,
              let fragmentRange = fragmentNSRange else {
            return []
        }
        let intersection = NSIntersectionRange(fragmentRange, documentRange)
        guard intersection.length > 0 else { return [] }

        var rects: [CGRect] = []
        ts.enumerateAttribute(.attachment, in: intersection, options: []) { [weak self] value, attrRange, _ in
            guard let self,
                  let attachment = value as? NSTextAttachment,
                  let lineRect = lineBounds(forDocumentRange: attrRange, point: point).first else {
                return
            }
            let bounds = attachment.bounds
            guard bounds.width > 0, bounds.height > 0 else { return }
            rects.append(CGRect(
                x: lineRect.minX + bounds.minX,
                y: lineRect.minY,
                width: bounds.width,
                height: bounds.height
            ))
        }
        return rects
    }

    private func sourcePreviewLineRectsAcrossLayout(
        forDocumentRange documentRange: NSRange,
        point: CGPoint
    ) -> [SourcePreviewLineRect] {
        guard let textLayoutManager,
              let textContentManager = textLayoutManager.textContentManager,
              documentRange.location != NSNotFound,
              documentRange.length > 0,
              let textRange = NSTextRange(markdownNSRange: documentRange, in: textContentManager) else {
            return lineBounds(forDocumentRange: documentRange, point: point).map {
                SourcePreviewLineRect(range: documentRange, rect: $0)
            }
        }

        textLayoutManager.ensureLayout(for: textRange)
        var rects: [SourcePreviewLineRect] = []
        let documentEnd = NSMaxRange(documentRange)
        textLayoutManager.markdownEnumerateTextLayoutFragments(
            in: textRange,
            options: [.ensuresLayout]
        ) { [weak self] layoutFragment in
            guard let self,
                  let fragmentRange = NSRange(
                    markdownTextRange: layoutFragment.rangeInElement,
                    in: textContentManager
                  ) else {
                return true
            }
            if fragmentRange.location >= documentEnd {
                return false
            }

            let fragmentOffset = sourcePreviewFragmentOffset(for: layoutFragment, point: point)
            for lineFragment in layoutFragment.textLineFragments {
                let absoluteLineRange: NSRange
                if let lineTextRange = lineFragment.markdownTextRange(in: layoutFragment),
                   let lineRange = NSRange(markdownTextRange: lineTextRange, in: textContentManager) {
                    absoluteLineRange = lineRange
                } else {
                    absoluteLineRange = NSRange(
                        location: fragmentRange.location + lineFragment.characterRange.location,
                        length: lineFragment.characterRange.length
                    )
                }
                guard NSIntersectionRange(absoluteLineRange, documentRange).length > 0 else { continue }
                let bounds = lineFragment.typographicBounds
                rects.append(SourcePreviewLineRect(
                    range: absoluteLineRange,
                    rect: CGRect(
                        x: fragmentOffset.x + lineFragment.glyphOrigin.x + bounds.origin.x,
                        y: fragmentOffset.y + bounds.origin.y,
                        width: max(bounds.width, 1),
                        height: max(bounds.height, 1)
                    )
                ))
            }

            return NSMaxRange(fragmentRange) < documentEnd
        }

        return rects
    }

    private func sourcePreviewAttachmentRects(
        forDocumentRange documentRange: NSRange,
        lineRects: [SourcePreviewLineRect]
    ) -> [CGRect] {
        guard let ts = textStorage,
              documentRange.location != NSNotFound,
              documentRange.length > 0,
              NSMaxRange(documentRange) <= ts.length else {
            return []
        }

        var rects: [CGRect] = []
        ts.enumerateAttribute(.attachment, in: documentRange, options: []) { value, attrRange, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            let clippedRange = NSIntersectionRange(attrRange, documentRange)
            guard clippedRange.length > 0,
                  let lineRect = lineRects.first(where: {
                    NSIntersectionRange($0.range, clippedRange).length > 0
                  })?.rect else {
                return
            }
            let bounds = attachment.bounds
            guard bounds.width > 0, bounds.height > 0 else { return }
            rects.append(CGRect(
                x: lineRect.minX + bounds.minX,
                y: lineRect.minY,
                width: bounds.width,
                height: bounds.height
            ))
        }
        return rects
    }

    private func sourcePreviewFragmentOffset(
        for layoutFragment: NSTextLayoutFragment,
        point: CGPoint
    ) -> CGPoint {
        CGPoint(
            x: point.x + layoutFragment.layoutFragmentFrame.origin.x - layoutFragmentFrame.origin.x,
            y: point.y + layoutFragment.layoutFragmentFrame.origin.y - layoutFragmentFrame.origin.y
        )
    }

    private func sourcePreviewContainerPath(tabRect rawTabRect: CGRect, bodyRect rawBodyRect: CGRect, radius: CGFloat) -> NSBezierPath {
        let tabRect = rawTabRect.standardized
        let bodyRect = rawBodyRect.standardized
        let tabRadius = min(radius, tabRect.width / 2, tabRect.height / 2)
        let bodyRadius = min(radius, bodyRect.width / 2, bodyRect.height / 2)
        let path = NSBezierPath()

        path.move(to: CGPoint(x: tabRect.minX + tabRadius, y: tabRect.minY))
        path.line(to: CGPoint(x: tabRect.maxX - tabRadius, y: tabRect.minY))
        path.curve(
            to: CGPoint(x: tabRect.maxX, y: tabRect.minY + tabRadius),
            controlPoint1: CGPoint(x: tabRect.maxX - tabRadius * 0.45, y: tabRect.minY),
            controlPoint2: CGPoint(x: tabRect.maxX, y: tabRect.minY + tabRadius * 0.45)
        )
        path.line(to: CGPoint(x: tabRect.maxX, y: bodyRect.minY))
        path.line(to: CGPoint(x: bodyRect.maxX - bodyRadius, y: bodyRect.minY))
        path.curve(
            to: CGPoint(x: bodyRect.maxX, y: bodyRect.minY + bodyRadius),
            controlPoint1: CGPoint(x: bodyRect.maxX - bodyRadius * 0.45, y: bodyRect.minY),
            controlPoint2: CGPoint(x: bodyRect.maxX, y: bodyRect.minY + bodyRadius * 0.45)
        )
        path.line(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - bodyRadius))
        path.curve(
            to: CGPoint(x: bodyRect.maxX - bodyRadius, y: bodyRect.maxY),
            controlPoint1: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - bodyRadius * 0.45),
            controlPoint2: CGPoint(x: bodyRect.maxX - bodyRadius * 0.45, y: bodyRect.maxY)
        )
        path.line(to: CGPoint(x: bodyRect.minX + bodyRadius, y: bodyRect.maxY))
        path.curve(
            to: CGPoint(x: bodyRect.minX, y: bodyRect.maxY - bodyRadius),
            controlPoint1: CGPoint(x: bodyRect.minX + bodyRadius * 0.45, y: bodyRect.maxY),
            controlPoint2: CGPoint(x: bodyRect.minX, y: bodyRect.maxY - bodyRadius * 0.45)
        )
        path.line(to: CGPoint(x: bodyRect.minX, y: tabRect.minY + tabRadius))
        path.curve(
            to: CGPoint(x: tabRect.minX + tabRadius, y: tabRect.minY),
            controlPoint1: CGPoint(x: tabRect.minX, y: tabRect.minY + tabRadius * 0.45),
            controlPoint2: CGPoint(x: tabRect.minX + tabRadius * 0.45, y: tabRect.minY)
        )
        path.close()
        return path
    }

    // MARK: - Code Block Background

    private var hasCodeBlockBackground: Bool {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return false }
        var found = false
        ts.enumerateAttribute(.markdownCodeBlock, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func drawCodeBlockBackground(at point: CGPoint, in context: CGContext) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }

        let containerWidth = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
        let scale = textLayoutManager?.textContainer?.textView?.window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let continuousBackground = usesContinuousCodeBlockBackground

        // Draw full-width background, clipping out any active selection rects
        // so the system's blue selection highlight remains visible inside code blocks.
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        var drawnLineStarts = Set<Int>()
        ts.enumerateAttribute(.markdownCodeBlock, in: range, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0 else { return }
            let color = (ts.attribute(.backgroundColor, at: intersection.location, effectiveRange: nil) as? NSColor)
                ?? codeBlockBackgroundColor()
            let localRange = NSRange(location: intersection.location - range.location, length: intersection.length)
            let blockRange = effectiveCodeBlockRange(at: intersection.location, fallback: attrRange)
            let blockLines = continuousBackground
                ? codeBlockLineRects(
                    in: blockRange,
                    drawPoint: point,
                    containerWidth: containerWidth,
                    scale: scale
                )
                : []

            for lineFragment in textLineFragments {
                guard NSIntersectionRange(localRange, lineFragment.characterRange).length > 0,
                      drawnLineStarts.insert(lineFragment.characterRange.location).inserted else {
                    continue
                }

                let bounds = lineFragment.typographicBounds
                let rawY = point.y + bounds.minY
                let rawMaxY = point.y + bounds.maxY
                let snappedY = floor(rawY * scale) / scale
                let snappedMaxY = ceil(rawMaxY * scale) / scale
                let bgRect = CGRect(
                    x: point.x - layoutFragmentFrame.origin.x,
                    y: snappedY,
                    width: containerWidth,
                    height: snappedMaxY - snappedY
                )
                guard bgRect.width > 0, bgRect.height > 0 else { continue }
                let lineRange = NSRange(
                    location: range.location + lineFragment.characterRange.location,
                    length: lineFragment.characterRange.length
                )

                let lineRect = continuousBackground
                    ? continuousCodeBlockLineRect(
                        for: lineFragment,
                        baseRect: bgRect,
                        blockLines: blockLines,
                        containerWidth: containerWidth,
                        scale: scale
                    )
                    : bgRect
                drawCodeBlockBackgroundRect(
                    NSMaxRange(lineRange) >= NSMaxRange(blockRange)
                        ? codeBlockRectWithBottomPadding(lineRect, lineFragment: lineFragment, lineStart: lineRange.location, scale: scale)
                        : lineRect,
                    color: color,
                    drawPoint: point,
                    lineRange: lineRange
                )
            }
        }
    }

    /// TextKit adds extra line height above the glyphs, which leaves the block's
    /// first line with breathing room but puts its last line flush on the
    /// background's bottom edge. Mirror that room below the last line.
    private func codeBlockRectWithBottomPadding(
        _ rect: CGRect,
        lineFragment: NSTextLineFragment,
        lineStart: Int,
        scale: CGFloat
    ) -> CGRect {
        guard let font = textStorage?.attribute(.font, at: lineStart, effectiveRange: nil) as? NSFont else {
            return rect
        }
        let glyphLineHeight = font.ascender - font.descender + font.leading
        let slack = lineFragment.typographicBounds.height - glyphLineHeight
        guard slack.isFinite, slack > 0 else { return rect }
        let padding = min(ceil(slack * scale) / scale, Self.codeBlockBottomPaddingLimit)
        return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + padding)
    }

    private static let codeBlockBottomPaddingLimit: CGFloat = 14

    private func drawCodeBlockBackgroundRect(
        _ bgRect: CGRect,
        color: NSColor,
        drawPoint: CGPoint,
        lineRange: NSRange
    ) {
        if codeBlockLineIntersectsTextViewSelection(lineRange) {
            return
        }

        let selectionRects = selectionRectsInDrawCoordinates(
            drawPoint: drawPoint,
            snappedY: bgRect.minY,
            snappedMaxY: bgRect.maxY
        )

        color.setFill()
        if selectionRects.isEmpty {
            NSBezierPath(rect: bgRect).fill()
        } else {
            let path = NSBezierPath()
            path.windingRule = .evenOdd
            path.appendRect(bgRect)
            for rect in selectionRects {
                path.appendRect(rect.intersection(bgRect))
            }
            path.fill()
        }
    }

    private func codeBlockLineIntersectsTextViewSelection(_ lineRange: NSRange) -> Bool {
        guard let textView = textLayoutManager?.textContainer?.textView else { return false }
        return textView.selectedRanges.contains { selectedRangeValue in
            let selectedRange = selectedRangeValue.rangeValue
            return selectedRange.length > 0
                && NSIntersectionRange(selectedRange, lineRange).length > 0
        }
    }

    private func effectiveCodeBlockRange(at location: Int, fallback: NSRange) -> NSRange {
        guard let ts = textStorage else { return fallback }
        var effectiveRange = NSRange(location: NSNotFound, length: 0)
        _ = ts.attribute(
            .markdownCodeBlock,
            at: location,
            longestEffectiveRange: &effectiveRange,
            in: NSRange(location: 0, length: ts.length)
        )
        return effectiveRange.location == NSNotFound ? fallback : effectiveRange
    }

    private func continuousCodeBlockLineRect(
        for lineFragment: NSTextLineFragment,
        baseRect: CGRect,
        blockLines: [CodeBlockBackgroundLine],
        containerWidth: CGFloat,
        scale: CGFloat
    ) -> CGRect {
        guard let fragmentRange = fragmentNSRange else { return baseRect }
        let lineDocumentRange = NSRange(
            location: fragmentRange.location + lineFragment.characterRange.location,
            length: lineFragment.characterRange.length
        )
        guard let lineIndex = blockLines.firstIndex(where: {
            $0.range.location == lineDocumentRange.location
                && $0.range.length == lineDocumentRange.length
        }) else {
            return baseRect
        }

        var minY = baseRect.minY
        var maxY = baseRect.maxY
        if lineIndex > 0 {
            let previous = blockLines[lineIndex - 1].rect
            minY = floor(((previous.maxY + baseRect.minY) / 2) * scale) / scale
        }
        if lineIndex + 1 < blockLines.count {
            let next = blockLines[lineIndex + 1].rect
            maxY = ceil(((baseRect.maxY + next.minY) / 2) * scale) / scale
        }
        return CGRect(
            x: baseRect.minX,
            y: minY,
            width: containerWidth,
            height: max(0, maxY - minY)
        )
    }

    private func codeBlockLineRects(
        in blockRange: NSRange,
        drawPoint: CGPoint,
        containerWidth: CGFloat,
        scale: CGFloat
    ) -> [CodeBlockBackgroundLine] {
        guard let tlm = textLayoutManager,
              let tcs = tlm.textContentManager as? NSTextContentStorage,
              let textRange = NSTextRange(markdownNSRange: blockRange, in: tcs) else {
            return []
        }

        var lines: [CodeBlockBackgroundLine] = []
        tlm.markdownEnumerateTextLayoutFragments(in: textRange, options: [.ensuresLayout]) { layoutFragment in
            guard let layoutFragmentRange = NSRange(markdownTextRange: layoutFragment.rangeInElement, in: tcs) else {
                return true
            }
            let fragmentIntersection = NSIntersectionRange(layoutFragmentRange, blockRange)
            guard fragmentIntersection.length > 0 else { return true }
            let fragmentDeltaY = layoutFragment.layoutFragmentFrame.origin.y - self.layoutFragmentFrame.origin.y
            for lineFragment in layoutFragment.textLineFragments {
                let lineDocumentRange = NSRange(
                    location: layoutFragmentRange.location + lineFragment.characterRange.location,
                    length: lineFragment.characterRange.length
                )
                guard NSIntersectionRange(lineDocumentRange, blockRange).length > 0 else { continue }
                let bounds = lineFragment.typographicBounds
                let rawY = drawPoint.y + fragmentDeltaY + bounds.minY
                let rawMaxY = drawPoint.y + fragmentDeltaY + bounds.maxY
                let snappedY = floor(rawY * scale) / scale
                let snappedMaxY = ceil(rawMaxY * scale) / scale
                let rect = CGRect(
                    x: drawPoint.x - self.layoutFragmentFrame.origin.x,
                    y: snappedY,
                    width: containerWidth,
                    height: max(0, snappedMaxY - snappedY)
                )
                lines.append(CodeBlockBackgroundLine(range: lineDocumentRange, rect: rect))
            }
            return true
        }
        return lines.sorted { lhs, rhs in
            if lhs.rect.minY == rhs.rect.minY {
                return lhs.range.location < rhs.range.location
            }
            return lhs.rect.minY < rhs.rect.minY
        }
    }

    /// Returns active text-selection rectangles intersecting this fragment, in
    /// the same draw-relative coordinate system used by `drawCodeBlockBackground`.
    private func selectionRectsInDrawCoordinates(drawPoint: CGPoint, snappedY: CGFloat, snappedMaxY: CGFloat) -> [CGRect] {
        guard let tlm = textLayoutManager else { return [] }
        var rects: [CGRect] = []

        let dx = drawPoint.x - layoutFragmentFrame.origin.x
        let myRange = self.rangeInElement

        func appendSelectionRects(for textRange: NSTextRange) {
            let interStart = textRange.location.compare(myRange.location) == .orderedAscending
                ? myRange.location : textRange.location
            let interEnd = textRange.endLocation.compare(myRange.endLocation) == .orderedDescending
                ? myRange.endLocation : textRange.endLocation
            guard interStart.compare(interEnd) == .orderedAscending,
                  let intersection = NSTextRange(location: interStart, end: interEnd) else { return }

            tlm.enumerateTextSegments(in: intersection, type: .selection, options: []) { _, segFrame, _, _ in
                // Expand vertically to match the bgRect's snapped span so the
                // even-odd cut-out is geometrically congruent with the fill.
                let drawRect = CGRect(
                    x: segFrame.origin.x + dx,
                    y: snappedY,
                    width: segFrame.width,
                    height: snappedMaxY - snappedY
                )
                rects.append(drawRect)
                return true
            }
        }

        for selection in tlm.textSelections {
            for textRange in selection.textRanges {
                appendSelectionRects(for: textRange)
            }
        }

        if rects.isEmpty,
           let textView = tlm.textContainer?.textView,
           let textContentManager = tlm.textContentManager {
            for selectedRangeValue in textView.selectedRanges {
                let selectedRange = selectedRangeValue.rangeValue
                guard selectedRange.length > 0,
                      let textRange = NSTextRange(markdownNSRange: selectedRange, in: textContentManager) else {
                    continue
                }
                appendSelectionRects(for: textRange)
            }
        }
        return rects
    }

    private func codeBlockBackgroundColor() -> NSColor {
        let highlighter = (textLayoutManager?.textContainer?.textView as? NativeTextView)?
            .configuration.services.syntaxHighlighter
            ?? PlainTextSyntaxHighlighter()
        return highlighter.backgroundColor()
    }

    private var usesContinuousCodeBlockBackground: Bool {
        (textLayoutManager?.textContainer?.textView as? NativeTextView)?
            .configuration.codeBlock.continuousBackground
            ?? CodeBlockStyle.default.continuousBackground
    }

    // MARK: - Tables

    private var hasMarkdownTable: Bool {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return false }
        var found = false
        ts.enumerateAttribute(.markdownTable, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private var renderedTableSurfaceExpansion: CGFloat {
        guard let ts = textStorage,
              let range = fragmentNSRange,
              range.length > 0 else {
            return 256
        }

        var expansion: CGFloat = 640
        ts.enumerateAttribute(.markdownTable, in: range, options: []) { value, attrRange, _ in
            guard value != nil else { return }
            let location = min(max(0, attrRange.location), max(0, ts.length - 1))
            let paragraphStyle = ts.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
            let paragraphHeight = max(
                paragraphStyle?.minimumLineHeight ?? 0,
                paragraphStyle?.maximumLineHeight ?? 0
            )
            if paragraphHeight.isFinite, paragraphHeight > 0 {
                expansion = max(expansion, paragraphHeight + 96)
            }
        }
        return min(max(640, expansion), 4096)
    }

    private func drawTableBackgrounds(at point: CGPoint, in context: CGContext) {
        drawTableRows(at: point, in: context, pass: .background)
    }

    private func drawTableForegrounds(at point: CGPoint, in context: CGContext) {
        drawTableRows(at: point, in: context, pass: .foreground)
    }

    private func drawTableBorders(at point: CGPoint, in context: CGContext) {
        drawTableRows(at: point, in: context, pass: .border)
    }

    private func drawTableRows(
        at point: CGPoint,
        in context: CGContext,
        pass: TableRowDrawPass
    ) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }
        let nsString = ts.string as NSString
        var drawnRowKeys = Set<Int>()

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        ts.enumerateAttribute(.markdownTable, in: range, options: []) { value, attrRange, _ in
            guard value != nil else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0 else { return }
            let localIntersection = NSRange(
                location: intersection.location - range.location,
                length: intersection.length
            )

            var rows = renderedTableRowsFromLayout(
                intersecting: intersection,
                textStorage: ts
            )
            let layoutRowCount = rows.count
            var usedFallbackRows = false
            let backingTextIsHidden = renderedTableBackingTextIsHidden(in: intersection, textStorage: ts)
            if rows.isEmpty,
               backingTextIsHidden || tableDiagnosticsActive {
                var rowIndicesByKey: [Int: Int] = [:]
                for lineFragment in textLineFragments {
                    let lineRange = lineFragment.characterRange
                    guard NSIntersectionRange(localIntersection, lineRange).length > 0 else { continue }
                    let documentLineRange = NSRange(location: range.location + lineRange.location, length: lineRange.length)
                    let paragraphLocation = min(max(documentLineRange.location, 0), max(0, nsString.length - 1))
                    let paragraphRange = nsString.paragraphRange(for: NSRange(location: paragraphLocation, length: 0))
                    let rowIdentity = tableRowIdentity(in: documentLineRange, textStorage: ts)
                    let rowKey = rowIdentity?.key ?? paragraphRange.location
                    let rowRange = rowIdentity?.range ?? paragraphRange
                    let rect = tableRowRect(
                        forDocumentRange: rowRange,
                        fallbackLineFragment: lineFragment,
                        at: point
                    )
                    guard rect.width > 1, rect.height > 1 else { continue }
                    if let rowIndex = rowIndicesByKey[rowKey] {
                        rows[rowIndex].range = NSUnionRange(rows[rowIndex].range, rowRange)
                        rows[rowIndex].rect = rows[rowIndex].rect.union(rect).integral
                    } else {
                        rowIndicesByKey[rowKey] = rows.count
                        rows.append(TableRowDrawInfo(
                            key: rowKey,
                            range: rowRange,
                            rect: rect,
                            cellFrames: nil,
                            separatorXPositions: []
                        ))
                    }
                }
                usedFallbackRows = !rows.isEmpty
            }

            if usedFallbackRows,
               tableDiagnosticsActive || backingTextIsHidden {
                markdownEditorLogger.debug(
                    "Rendered table layout missing drawable run; fallback source draw. pass=\(pass.debugName, privacy: .public), fragmentRange=(\(range.location, privacy: .public),\(range.length, privacy: .public)), intersection=(\(intersection.location, privacy: .public),\(intersection.length, privacy: .public)), layoutRowCount=\(layoutRowCount, privacy: .public), fallbackRowCount=\(rows.count, privacy: .public)"
                )
            }

            for row in rows.sorted(by: { $0.key < $1.key }) {
                guard !drawnRowKeys.contains(row.key) else { continue }
                drawnRowKeys.insert(row.key)
                let borderColor = tableBorderColor(at: row.range.location, textStorage: ts)

                drawClippedToRenderedTableRow(row.rect) {
                    switch pass {
                    case .background:
                        if tableRangeContainsHeader(row.range, textStorage: ts) {
                            tableHeaderBackgroundColor(at: row.range.location, textStorage: ts).setFill()
                            NSBezierPath(rect: row.rect).fill()
                        } else {
                            tableBodyRowBackgroundColor(at: row.range.location, textStorage: ts).setFill()
                            NSBezierPath(rect: row.rect).fill()
                            if let rowIndex = tableRowIndex(in: row.range, textStorage: ts),
                               rowIndex.isMultiple(of: 2) == false {
                                let alternateColor = tableAlternateRowBackgroundColor(at: row.range.location, textStorage: ts)
                                if alternateColor.alphaComponent > 0.01 {
                                    alternateColor.setFill()
                                    NSBezierPath(rect: row.rect).fill()
                                }
                            }
                        }
                    case .foreground:
                        drawRenderedTableRowText(row, textStorage: ts)
                    case .border:
                        borderColor.setStroke()
                        let path = NSBezierPath(rect: row.rect)
                        path.lineWidth = tableStrokeWidth()
                        path.stroke()

                        for x in row.separatorXPositions.isEmpty
                            ? tableSeparatorXPositions(in: row.range, rowRect: row.rect)
                            : row.separatorXPositions {
                            let separator = NSBezierPath()
                            separator.move(to: CGPoint(x: x, y: row.rect.minY))
                            separator.line(to: CGPoint(x: x, y: row.rect.maxY))
                            separator.lineWidth = tableStrokeWidth()
                            separator.stroke()
                        }
                    }
                }
            }
        }
    }

    private func drawClippedToRenderedTableRow(
        _ rect: CGRect,
        draw: () -> Void
    ) {
        guard rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 1,
              rect.height > 1 else {
            draw()
            return
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1)).addClip()
        draw()
    }

    /// How far to move a rendered table's rects from what `viewRect(forCharacterRange:)`
    /// measures to the text container's coordinates: that method adds the container
    /// origin and takes the scroll offset off, so both go back on the other way round.
    static func tableDrawOffset(in textView: NSTextView) -> CGPoint {
        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let containerOrigin = textView.textContainerOrigin
        return CGPoint(
            x: scrollOffset.x - containerOrigin.x,
            y: scrollOffset.y - containerOrigin.y
        )
    }

    /// A fragment draws in its own coordinates, with the fragment's origin at zero,
    /// so the fragment's place in the container comes off too.
    private func renderedTableRowsFromLayout(
        intersecting displayRange: NSRange,
        textStorage: NSTextStorage
    ) -> [TableRowDrawInfo] {
        guard let textView = textLayoutManager?.textContainer?.textView else {
            return []
        }
        let containerOffset = Self.tableDrawOffset(in: textView)
        let drawOffset = CGPoint(
            x: containerOffset.x - layoutFragmentFrame.origin.x,
            y: containerOffset.y - layoutFragmentFrame.origin.y
        )
        if let coordinator = textView.delegate as? NativeTextViewCoordinator {
            return coordinator.renderedTableLayouts(
                intersecting: displayRange,
                in: textView
            )
            .flatMap(\.rowFrames)
            .filter { rowFrame in
                NSIntersectionRange(rowFrame.row.displayRange, displayRange).length > 0
            }
            .map { rowFrame in
                let rowRect = rowFrame.rowRect.offsetBy(dx: drawOffset.x, dy: drawOffset.y)
                return TableRowDrawInfo(
                    key: rowFrame.row.key,
                    range: rowFrame.row.displayRange,
                    rect: rowRect,
                    cellFrames: rowFrame.cellFrames.map { offsetRenderedTableCellFrame($0, by: drawOffset) },
                    separatorXPositions: rowFrame.columnRects.dropLast().map { $0.maxX + drawOffset.x }
                )
            }
        }
        return []
    }

    private func offsetRenderedTableCellFrame(
        _ frame: RenderedTableLayout.CellFrame,
        by offset: CGPoint
    ) -> RenderedTableLayout.CellFrame {
        RenderedTableLayout.CellFrame(
            cell: frame.cell,
            frameRect: frame.frameRect.offsetBy(dx: offset.x, dy: offset.y),
            contentRect: frame.contentRect.offsetBy(dx: offset.x, dy: offset.y),
            drawRect: frame.drawRect.offsetBy(dx: offset.x, dy: offset.y),
            usedContentRect: frame.usedContentRect.offsetBy(dx: offset.x, dy: offset.y),
            hasOverflow: frame.hasOverflow
        )
    }

    private func renderedTableBackingTextIsHidden(
        in range: NSRange,
        textStorage: NSTextStorage
    ) -> Bool {
        var isHidden = false
        textStorage.enumerateAttribute(.foregroundColor, in: range, options: []) { value, _, stop in
            guard let color = value as? NSColor,
                  color.alphaComponent <= 0.01 else {
                return
            }
            isHidden = true
            stop.pointee = true
        }
        return isHidden
    }

    private var tableDiagnosticsActive: Bool {
        (textLayoutManager?.textContainer?.textView as? NativeTextView)?.isSourcePasteDiagnosticsActive ?? false
    }

    private func tableRowIdentity(
        in range: NSRange,
        textStorage: NSTextStorage
    ) -> (key: Int, range: NSRange)? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        var result: (key: Int, range: NSRange)?
        textStorage.enumerateAttribute(.markdownTableRowKey, in: range, options: []) { value, attrRange, stop in
            if let value = value as? Int {
                result = (value, tableRowRange(forKey: value, textStorage: textStorage) ?? attrRange)
                stop.pointee = true
            } else if let value = value as? NSNumber {
                let key = value.intValue
                result = (key, tableRowRange(forKey: key, textStorage: textStorage) ?? attrRange)
                stop.pointee = true
            }
        }
        return result
    }

    private func tableRowRange(
        forKey rowKey: Int,
        textStorage: NSTextStorage
    ) -> NSRange? {
        RenderedTableLayout.rowRange(forKey: rowKey, in: textStorage)
    }

    private func drawRenderedTableRowText(
        _ row: TableRowDrawInfo,
        textStorage: NSTextStorage
    ) {
        let layoutCellFrames = row.cellFrames ?? RenderedTableLayout.cellFrames(
            in: row.range,
            rowRect: row.rect,
            textStorage: textStorage
        )
        if !layoutCellFrames.isEmpty {
            tableRowFillColor(for: row.range, textStorage: textStorage).setFill()
            NSBezierPath(rect: row.rect).fill()

            for cellFrame in layoutCellFrames {
                let drawRect = cellFrame.drawRect
                guard drawRect.width > 4, drawRect.height > 4 else { continue }
                drawRenderedTableCellContent(cellFrame)
                if cellFrame.hasOverflow {
                    drawRenderedTableOverflowMarker(in: cellFrame.frameRect, textStorage: textStorage)
                }
            }
            return
        }

        drawRenderedTableSourceFallback(row, textStorage: textStorage)
    }

    private func drawRenderedTableCellContent(_ cellFrame: RenderedTableLayout.CellFrame) {
        let drawRect = cellFrame.drawRect
        guard drawRect.width > 4,
              drawRect.height > 4,
              cellFrame.cell.content.length > 0 else {
            return
        }

        let clipRect = cellFrame.contentRect.intersection(cellFrame.frameRect)
        guard clipRect.width > 1, clipRect.height > 1 else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: clipRect).addClip()

        if drawRenderedTableCellLineFragments(cellFrame, drawRect: drawRect) {
            return
        }

        let textStorage = NSTextStorage(attributedString: cellFrame.cell.content)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(
            width: drawRect.width,
            height: CGFloat.greatestFiniteMagnitude
        ))
        textContainer.lineFragmentPadding = 0
        textContainer.lineBreakMode = .byWordWrapping
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: textContainer)

        let glyphRange = layoutManager.glyphRange(for: textContainer)
        guard glyphRange.length > 0 else { return }
        layoutManager.drawBackground(forGlyphRange: glyphRange, at: drawRect.origin)
        layoutManager.drawGlyphs(forGlyphRange: glyphRange, at: drawRect.origin)
    }

    private func drawRenderedTableCellLineFragments(
        _ cellFrame: RenderedTableLayout.CellFrame,
        drawRect: CGRect
    ) -> Bool {
        let content = cellFrame.cell.content
        guard content.length > 0,
              !cellFrame.cell.lineFragments.isEmpty else {
            return false
        }

        var drewLine = false
        let fullRange = NSRange(location: 0, length: content.length)
        for fragment in cellFrame.cell.lineFragments {
            let characterRange = NSIntersectionRange(fragment.characterRange, fullRange)
            guard characterRange.length > 0 else { continue }

            let lineContent = content.attributedSubstring(from: characterRange).mutableCopy() as? NSMutableAttributedString
                ?? NSMutableAttributedString(attributedString: content.attributedSubstring(from: characterRange))
            trimTrailingCellSoftBreaks(in: lineContent)
            guard lineContent.length > 0 else { continue }

            let localLineRect = fragment.lineRect
            let localUsedRect = fragment.usedRect
            let lineHeight = max(1, ceil(max(localLineRect.height, localUsedRect.height)) + 2)
            let lineRect = CGRect(
                x: drawRect.minX,
                y: drawRect.minY + localLineRect.minY,
                width: drawRect.width,
                height: lineHeight
            )
            guard lineRect.intersects(cellFrame.contentRect) else { continue }
            lineContent.draw(
                with: lineRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            drewLine = true
        }
        return drewLine
    }

    private func trimTrailingCellSoftBreaks(in attributed: NSMutableAttributedString) {
        while attributed.length > 0 {
            let lastRange = NSRange(location: attributed.length - 1, length: 1)
            let lastCharacter = (attributed.string as NSString).substring(with: lastRange)
            guard lastCharacter.rangeOfCharacter(from: .newlines) != nil else { return }
            attributed.deleteCharacters(in: lastRange)
        }
    }

    private func drawRenderedTableOverflowMarker(
        in rect: CGRect,
        textStorage: NSTextStorage
    ) {
        guard rect.width > 4, rect.height > 4 else { return }
        let markerRect = rect.insetBy(dx: 3, dy: 3)
        let path = NSBezierPath(rect: markerRect)
        path.lineWidth = tableStrokeWidth()
        path.setLineDash([4, 3], count: 2, phase: 0)
        tableBorderColor(
            at: min(max(0, textStorage.length - 1), max(0, textStorage.length - 1)),
            textStorage: textStorage
        ).withAlphaComponent(0.9).setStroke()
        path.stroke()
    }

    private func drawRenderedTableSourceFallback(
        _ row: TableRowDrawInfo,
        textStorage: NSTextStorage
    ) {
        guard row.range.location != NSNotFound,
              row.range.length > 0,
              NSMaxRange(row.range) <= textStorage.length else {
            return
        }
        tableRowFillColor(for: row.range, textStorage: textStorage).setFill()
        NSBezierPath(rect: row.rect).fill()

        let fallback = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: row.range))
        let fullRange = NSRange(location: 0, length: fallback.length)
        guard fullRange.length > 0 else { return }
        fallback.removeAttribute(.foregroundColor, range: fullRange)
        fallback.removeAttribute(.backgroundColor, range: fullRange)
        fallback.addAttribute(
            .foregroundColor,
            value: renderedTableCellTextColor(at: row.range.location, textStorage: textStorage),
            range: fullRange
        )
        fallback.draw(
            with: row.rect.insetBy(dx: RenderedTableLayout.cellHorizontalPadding, dy: 2),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    private func renderedTableCellTextColor(
        at location: Int,
        textStorage: NSTextStorage
    ) -> NSColor {
        if location >= 0, location < textStorage.length,
           let color = textStorage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor,
           color.alphaComponent > 0.01 {
            return color
        }
        return (textLayoutManager?.textContainer?.textView as? NativeTextView)?.configuration.theme.bodyText
            ?? NSColor.textColor
    }

    private func tableRowFillColor(for range: NSRange, textStorage: NSTextStorage) -> NSColor {
        if tableRangeContainsHeader(range, textStorage: textStorage) {
            return tableHeaderBackgroundColor(at: range.location, textStorage: textStorage)
        }
        if let rowIndex = tableRowIndex(in: range, textStorage: textStorage),
           rowIndex.isMultiple(of: 2) == false {
            let alternateColor = tableAlternateRowBackgroundColor(at: range.location, textStorage: textStorage)
            if alternateColor.alphaComponent > 0.01 {
                return alternateColor
            }
        }
        return tableBodyRowBackgroundColor(at: range.location, textStorage: textStorage)
    }

    private func tableRowRect(
        forDocumentRange rowRange: NSRange,
        fallbackLineFragment: NSTextLineFragment,
        at point: CGPoint
    ) -> CGRect {
        guard rowRange.location != NSNotFound,
              rowRange.length > 0,
              let textLayoutManager,
              let textContentManager = textLayoutManager.textContentManager,
              let textRange = NSTextRange(markdownNSRange: rowRange, in: textContentManager) else {
            return tableRowRect(for: fallbackLineFragment, at: point)
        }

        textLayoutManager.ensureLayout(for: textRange)
        var unionRect: CGRect?
        let drawOffset = CGPoint(
            x: point.x - layoutFragmentFrame.origin.x,
            y: point.y - layoutFragmentFrame.origin.y
        )

        textLayoutManager.markdownEnumerateTextLayoutFragments(
            in: textRange,
            options: [.ensuresLayout]
        ) { layoutFragment in
            for lineFragment in layoutFragment.textLineFragments {
                guard let lineTextRange = lineFragment.markdownTextRange(in: layoutFragment),
                      let lineRange = NSRange(markdownTextRange: lineTextRange, in: textContentManager),
                      NSIntersectionRange(lineRange, rowRange).length > 0 else {
                    continue
                }
                let rect = tableRowRect(
                    for: lineFragment,
                    in: layoutFragment,
                    drawOffset: drawOffset
                )
                guard rect.width > 1, rect.height > 1 else { continue }
                unionRect = unionRect.map { $0.union(rect) } ?? rect
            }
            return true
        }

        return unionRect?.integral ?? tableRowRect(for: fallbackLineFragment, at: point)
    }

    private func tableRowRect(for lineFragment: NSTextLineFragment, at point: CGPoint) -> CGRect {
        tableRowRect(
            for: lineFragment,
            in: self,
            drawOffset: CGPoint(
                x: point.x - layoutFragmentFrame.origin.x,
                y: point.y - layoutFragmentFrame.origin.y
            )
        )
    }

    private func tableRowRect(
        for lineFragment: NSTextLineFragment,
        in layoutFragment: NSTextLayoutFragment,
        drawOffset: CGPoint
    ) -> CGRect {
        let bounds = lineFragment.typographicBounds
        let origin = CGPoint(
            x: layoutFragment.layoutFragmentFrame.origin.x + drawOffset.x + lineFragment.glyphOrigin.x + bounds.origin.x,
            y: layoutFragment.layoutFragmentFrame.origin.y + drawOffset.y + bounds.origin.y
        )
        let containerWidth = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
        let containerRight = drawOffset.x + containerWidth
        let x = origin.x - 6
        let padded = CGRect(
            x: x,
            y: origin.y + 1,
            width: max(containerRight - x, bounds.width + 12, 72),
            height: max(bounds.height - 2, 12)
        )
        return padded.integral
    }

    private func tableSeparatorXPositions(in documentLineRange: NSRange, rowRect: CGRect) -> [CGFloat] {
        guard let ts = textStorage else { return [] }
        guard !RenderedTableLayout.cells(in: documentLineRange, textStorage: ts).isEmpty else {
            return []
        }
        return RenderedTableLayout.separatorXPositions(
            in: documentLineRange,
            rowRect: rowRect,
            textStorage: ts
        )
    }

    private func tableRangeContainsHeader(_ range: NSRange, textStorage: NSTextStorage) -> Bool {
        var found = false
        textStorage.enumerateAttribute(.markdownTableHeader, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func tableBorderColor(at location: Int, textStorage: NSTextStorage) -> NSColor {
        (textStorage.attribute(.markdownTableBorderColor, at: location, effectiveRange: nil) as? NSColor)
            ?? (textLayoutManager?.textContainer?.textView as? NativeTextView)?.configuration.theme.tableBorder
            ?? NSColor.separatorColor.withAlphaComponent(0.55)
    }

    private func tableHeaderBackgroundColor(at location: Int, textStorage: NSTextStorage) -> NSColor {
        (textStorage.attribute(.markdownTableHeaderBackgroundColor, at: location, effectiveRange: nil) as? NSColor)
            ?? (textLayoutManager?.textContainer?.textView as? NativeTextView)?.configuration.theme.tableHeaderBackground
            ?? NSColor.separatorColor.withAlphaComponent(0.10)
    }

    private func tableAlternateRowBackgroundColor(at location: Int, textStorage: NSTextStorage) -> NSColor {
        (textStorage.attribute(.markdownTableAlternateRowBackgroundColor, at: location, effectiveRange: nil) as? NSColor)
            ?? (textLayoutManager?.textContainer?.textView as? NativeTextView)?.configuration.theme.tableAlternateRowBackground
            ?? .clear
    }

    private func tableBodyRowBackgroundColor(at location: Int, textStorage: NSTextStorage) -> NSColor {
        let borderColor = tableBorderColor(at: location, textStorage: textStorage)
        return borderColor.withAlphaComponent(max(borderColor.alphaComponent * 0.22, 0.045))
    }

    private func tableRowIndex(in range: NSRange, textStorage: NSTextStorage) -> Int? {
        var rowIndex: Int?
        textStorage.enumerateAttribute(.markdownTableRowIndex, in: range, options: []) { value, _, stop in
            if let value = value as? Int {
                rowIndex = value
                stop.pointee = true
            } else if let value = value as? NSNumber {
                rowIndex = value.intValue
                stop.pointee = true
            }
        }
        return rowIndex
    }

    private func tableStrokeWidth() -> CGFloat {
        let scale = textLayoutManager?.textContainer?.textView?.window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor ?? 2.0
        return max(1.0 / scale, 0.5)
    }

    private func verticalBounds(forDocumentRange documentRange: NSRange, point: CGPoint) -> ClosedRange<CGFloat>? {
        guard let fragmentRange = fragmentNSRange else { return nil }
        let intersection = NSIntersectionRange(fragmentRange, documentRange)
        guard intersection.length > 0 else { return nil }

        let localRange = NSRange(
            location: intersection.location - fragmentRange.location,
            length: intersection.length
        )
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for lineFragment in textLineFragments {
            let lineRange = lineFragment.characterRange
            guard NSIntersectionRange(localRange, lineRange).length > 0 else { continue }
            let bounds = lineFragment.typographicBounds
            minY = min(minY, point.y + bounds.minY)
            maxY = max(maxY, point.y + bounds.maxY)
        }

        if minY.isFinite, maxY.isFinite, maxY > minY {
            return minY...maxY
        }

        return point.y...(point.y + effectiveFragmentHeight)
    }

    // MARK: - Horizontal Rules

    private var hasHorizontalRule: Bool {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return false }
        var found = false
        ts.enumerateAttribute(.horizontalRule, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func drawHorizontalRules(at point: CGPoint, in context: CGContext) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        ts.enumerateAttribute(.horizontalRule, in: range, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let intersection = NSIntersectionRange(range, attrRange)
            guard intersection.length > 0,
                  let verticalBounds = verticalBounds(forDocumentRange: intersection, point: point) else { return }

            let color = (ts.attribute(.horizontalRuleColor, at: intersection.location, effectiveRange: nil) as? NSColor)
                ?? .separatorColor
            let containerWidth = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
            let scale = textLayoutManager?.textContainer?.textView?.window?.backingScaleFactor
                ?? NSScreen.main?.backingScaleFactor ?? 2.0
            let lineHeight = max(1.0 / scale, 1.0)
            let y = ((verticalBounds.lowerBound + verticalBounds.upperBound - lineHeight) / 2 * scale)
                .rounded(.toNearestOrAwayFromZero) / scale
            let rect = CGRect(
                x: point.x - layoutFragmentFrame.origin.x,
                y: y,
                width: containerWidth,
                height: lineHeight
            )
            guard !rect.isEmpty, !rect.isNull else { return }
            color.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: rect, xRadius: lineHeight / 2, yRadius: lineHeight / 2).fill()
        }
    }

    // MARK: - LaTeX / Block Image Helpers

    /// Compute the draw rect for a block image at `attrRange` using `point` as
    /// the draw origin.  Shared by `drawLatexImages` and `blockImageRects` so
    /// bounds and rendering stay in sync.
    private func blockImageDrawRect(
        attrRange: NSRange,
        imageBounds: CGRect,
        blockOffsetY: CGFloat?,
        point: CGPoint
    ) -> CGRect? {
        guard let pos = drawPosition(forDocumentCharAt: attrRange.location, point: point) else { return nil }
        let localIndex = attrRange.location - (fragmentNSRange?.location ?? 0)
        let lb = lineBounds(forLocalIndex: localIndex, point: point)
        let lineHeight = lb?.height ?? pos.lineHeight
        let lineMinY = lb?.origin.y ?? (pos.baselineY - lineHeight)

        let yPosition: CGFloat
        if let blockOffsetY {
            yPosition = lineMinY + blockOffsetY
        } else {
            yPosition = lineMinY + (lineHeight - imageBounds.height) / 2
        }
        return CGRect(x: pos.x, y: yPosition,
                       width: imageBounds.width, height: imageBounds.height)
    }

    /// Returns the rects of all block images in this fragment, relative to
    /// `point`.  Used by `renderingSurfaceBounds` (with `.zero`) to extend
    /// the surface so images drawn in paragraphSpacing aren't clipped.
    private func blockImageRects(at point: CGPoint) -> [CGRect] {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return [] }
        var rects: [CGRect] = []
        ts.enumerateAttribute(.latexImage, in: range, options: []) { value, attrRange, _ in
            guard value is NSImage else { return }
            let isBlock = ts.attribute(.latexIsBlock, at: attrRange.location, effectiveRange: nil) as? Bool ?? false
            guard isBlock else { return }
            let boundsVal = ts.attribute(.latexBounds, at: attrRange.location, effectiveRange: nil) as? NSValue
            let imageBounds = boundsVal?.rectValue ?? .zero
            let blockOffsetY = ts.attribute(.latexBlockOffsetY, at: attrRange.location, effectiveRange: nil) as? CGFloat
            if let rect = blockImageDrawRect(attrRange: attrRange, imageBounds: imageBounds, blockOffsetY: blockOffsetY, point: point) {
                rects.append(rect)
            }
        }
        return rects
    }

    // MARK: - LaTeX Images

    private func drawLatexImages(at point: CGPoint, in context: CGContext) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        ts.enumerateAttribute(.latexImage, in: range, options: []) { [weak self] value, attrRange, _ in
            guard let self, let image = value as? NSImage else { return }

            let boundsVal = ts.attribute(.latexBounds, at: attrRange.location, effectiveRange: nil) as? NSValue
            let imageBounds = boundsVal?.rectValue ?? CGRect(origin: .zero, size: image.size)
            let isBlock = ts.attribute(.latexIsBlock, at: attrRange.location, effectiveRange: nil) as? Bool ?? false
            let blockOffsetY = ts.attribute(.latexBlockOffsetY, at: attrRange.location, effectiveRange: nil) as? CGFloat

            guard let pos = drawPosition(forDocumentCharAt: attrRange.location, point: point) else { return }

            let drawRect: CGRect
            if isBlock {
                guard let rect = blockImageDrawRect(attrRange: attrRange, imageBounds: imageBounds, blockOffsetY: blockOffsetY, point: point) else { return }
                drawRect = rect
            } else {
                let descent = imageBounds.origin.y
                drawRect = CGRect(x: pos.x,
                                  y: pos.baselineY + descent - imageBounds.height,
                                  width: imageBounds.width, height: imageBounds.height)
            }
            image.draw(in: drawRect)
        }
    }

    // MARK: - Task List Checkboxes

    private func drawTaskCheckboxes(at point: CGPoint, in context: CGContext) {
        guard let ts = textStorage, let range = fragmentNSRange, range.length > 0 else { return }
        let selectionRanges: [NSRange] = {
            guard let tv = textLayoutManager?.textContainer?.textView else { return [] }
            return tv.selectedRanges.map { $0.rangeValue }.filter { $0.length > 0 }
        }()

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = nsContext

        ts.enumerateAttribute(.taskCheckbox, in: range, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            if selectionRanges.contains(where: { NSIntersectionRange($0, attrRange).length > 0 }) { return }

            let isChecked = (value as? Bool) ?? false
            guard let pos = drawPosition(forDocumentCharAt: attrRange.location, point: point) else { return }

            let font = (ts.attribute(.font, at: attrRange.location, effectiveRange: nil) as? NSFont)
                ?? (textLayoutManager?.textContainer?.textView?.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize))
            let ascent = max(0, font.ascender)
            let descent = max(0, -font.descender)
            let fontHeight = max(1, ceil(ascent + descent))
            let markerWidth = ("[ ]" as NSString).size(withAttributes: [.font: font]).width
            let size = max(1.0, min(floor(fontHeight * 1.2), floor(markerWidth * 1.2)))
            let boxX = pos.x + max(0, (markerWidth - size) / 2)
            let centerY = pos.baselineY + (descent - ascent) / 2
            let boxY = centerY - size / 2

            let scale = textLayoutManager?.textContainer?.textView?.window?.backingScaleFactor
                ?? NSScreen.main?.backingScaleFactor ?? 2.0
            func alignToPixel(_ value: CGFloat) -> CGFloat {
                (value * scale).rounded(.toNearestOrAwayFromZero) / scale
            }
            let boxRect = CGRect(x: alignToPixel(boxX), y: alignToPixel(boxY), width: size, height: size)
            guard !boxRect.isEmpty, !boxRect.isNull else { return }

            let iconInset = max(0.0, size * 0.01)
            let iconRect = boxRect.insetBy(dx: iconInset, dy: iconInset)
            let symbolName = isChecked ? "checkmark.square.fill" : "square"
            if let baseSymbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let sizeConfig = NSImage.SymbolConfiguration(pointSize: iconRect.height, weight: .regular)
                let theme = (textLayoutManager?.textContainer?.textView as? NativeTextView)?.configuration.theme ?? .default
                let tint = isChecked ? theme.bodyText : theme.mutedText
                let colorConfig = NSImage.SymbolConfiguration(hierarchicalColor: tint)
                let symbolConfig = sizeConfig.applying(colorConfig)
                let symbol = baseSymbol.withSymbolConfiguration(symbolConfig) ?? baseSymbol
                symbol.draw(in: iconRect)
            }
        }
    }
}

// MARK: - Layout Manager Delegate

final class MarkdownLayoutManagerDelegate: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        let fragment = MarkdownTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        // Seed body font + paragraphStyle so the trailing fragment doesn't inherit heading metrics (FB15131180).
        if let textView = textLayoutManager.textContainer?.textView as? NativeTextView {
            let baseFont = textView.baseFont
            let para = NSMutableParagraphStyle()
            let lineHeight = layoutBridgeDefaultLineHeight(for: baseFont, using: textView.layoutBridge)
            para.minimumLineHeight = textView.configuration.paragraph.resolvedLineHeight(baseLineHeight: lineHeight)
            para.maximumLineHeight = para.minimumLineHeight
            para.paragraphSpacing = ceil(lineHeight * textView.configuration.paragraph.spacingFactor)
            para.paragraphSpacingBefore = 0
            fragment.stExtraLineFragmentAttributes = NSDictionary(dictionary: [
                NSAttributedString.Key.font: baseFont,
                NSAttributedString.Key.foregroundColor: textView.configuration.theme.bodyText,
                NSAttributedString.Key.paragraphStyle: para
            ])
        }
        return fragment
    }
}
