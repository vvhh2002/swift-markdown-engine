//
//  RenderedTableLayout.swift
//  MarkdownEngine
//
//  Shared AppKit metadata for rendered WYSIWYG tables.
//

import AppKit
import MarkdownEngineCore

extension NSAttributedString.Key {
    static let markdownRenderedTableCellContent = NSAttributedString.Key("MarkdownRenderedTableCellContent")
    static let markdownRenderedTableCellSourceRange = NSAttributedString.Key("MarkdownRenderedTableCellSourceRange")
    static let markdownRenderedTableCellDisplayMode = NSAttributedString.Key("MarkdownRenderedTableCellDisplayMode")
    static let markdownRenderedTableColumnCount = NSAttributedString.Key("MarkdownRenderedTableColumnCount")
    static let markdownRenderedTableCellHasSoftBreak = NSAttributedString.Key("MarkdownRenderedTableCellHasSoftBreak")
    static let markdownRenderedTableCellHasWrappedContent = NSAttributedString.Key("MarkdownRenderedTableCellHasWrappedContent")
    static let markdownRenderedTableLayoutID = NSAttributedString.Key("MarkdownRenderedTableLayoutID")
    static let markdownRenderedTableCellOverflow = NSAttributedString.Key("MarkdownRenderedTableCellOverflow")
    static let markdownRenderedTableCellImageScale = NSAttributedString.Key("MarkdownRenderedTableCellImageScale")
    static let markdownRenderedTableCellVerticalAlignment = NSAttributedString.Key("MarkdownRenderedTableCellVerticalAlignment")
    static let markdownRenderedTableRowHeightMode = NSAttributedString.Key("MarkdownRenderedTableRowHeightMode")
}

struct RenderedTableCellPadding: Equatable {
    var top: CGFloat
    var left: CGFloat
    var bottom: CGFloat
    var right: CGFloat

    static let `default` = RenderedTableCellPadding(
        top: RenderedTableLayout.cellVerticalPadding,
        left: RenderedTableLayout.cellHorizontalPadding,
        bottom: RenderedTableLayout.cellVerticalPadding,
        right: RenderedTableLayout.cellHorizontalPadding
    )
}

enum RenderedTableOverflowPolicy: String, Equatable {
    case overflowMarker
    case shrinkToFit
}

enum RenderedTableRowHeightMode: Equatable {
    case automatic
    case locked(CGFloat)

    var debugDescription: String {
        switch self {
        case .automatic:
            return "automatic"
        case .locked(let height):
            return "locked(\(Int(height.rounded())))"
        }
    }
}

enum RenderedTableVerticalAlignment: String, Equatable {
    case top
    case middle
    case bottom
}

struct RenderedTableCellAlignment: Equatable {
    var horizontal: NSTextAlignment
    var vertical: RenderedTableVerticalAlignment

    static let `default` = RenderedTableCellAlignment(horizontal: .left, vertical: .top)
}

struct RenderedTableRuntimeSettings: Equatable {
    var padding: RenderedTableCellPadding
    var defaultVerticalAlignment: RenderedTableVerticalAlignment
    var rowHeightMode: RenderedTableRowHeightMode
    var overflowPolicy: RenderedTableOverflowPolicy

    static let `default` = RenderedTableRuntimeSettings(
        padding: .default,
        defaultVerticalAlignment: .top,
        rowHeightMode: .automatic,
        overflowPolicy: .overflowMarker
    )

    static var appKitCurrent: RenderedTableRuntimeSettings {
        var settings = RenderedTableRuntimeSettings.default
        let lockedHeightPrefix = "--markdown-engine-rendered-table-locked-row-height="
        if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(lockedHeightPrefix) }),
           let height = Double(argument.replacingOccurrences(of: lockedHeightPrefix, with: "")),
           height.isFinite,
           height > 0 {
            settings.rowHeightMode = .locked(CGFloat(height))
        }
        return settings
    }
}

struct RenderedTableLayoutRequest: Equatable {
    let displayRange: NSRange?
    let textStorageID: ObjectIdentifier?
    let textLength: Int
    let textHash: Int
    let sourceText: String?
    let sourceHash: Int
    let parsedDocument: MarkdownParsedDocument?
    let displayState: MarkdownDisplayState?
    let displayHash: Int
    let sourceRevealRangesFingerprint: Int
    let containerWidth: CGFloat
    let visibleRect: CGRect
    let baseFont: NSFont
    let fontName: String
    let fontSize: CGFloat
    let configuration: MarkdownEditorConfiguration
    let runtimeSettings: RenderedTableRuntimeSettings

    init(
        displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?,
        parsedDocument: MarkdownParsedDocument? = nil,
        displayState: MarkdownDisplayState? = nil,
        configuration: MarkdownEditorConfiguration? = nil,
        runtimeSettings: RenderedTableRuntimeSettings = .appKitCurrent
    ) {
        let coordinator = textView.delegate as? NativeTextViewCoordinator
        let resolvedDisplayState = displayState ?? coordinator?.displayState
        let resolvedParsedDocument = parsedDocument ?? coordinator?.editorSession.state.parsedDocument
        let resolvedConfiguration = configuration
            ?? coordinator?.configuration
            ?? (textView as? NativeTextView)?.configuration
            ?? .default
        // `textView.font` is the font at the caret (a heading font when the caret
        // sits in a heading), so the editor's base font has to win.
        let resolvedFont = (textView as? NativeTextView)?.baseFont
            ?? textView.font
            ?? NSFont.systemFont(ofSize: 14)

        self.displayRange = displayRange
        self.textStorageID = textView.textStorage.map(ObjectIdentifier.init)
        self.textLength = textView.textStorage?.length ?? 0
        self.textHash = (textView.textStorage?.string as NSString?)?.hash ?? 0
        self.sourceText = resolvedDisplayState?.storage ?? resolvedParsedDocument?.text
        self.sourceHash = (self.sourceText as NSString?)?.hash ?? 0
        self.parsedDocument = resolvedParsedDocument
        self.displayState = resolvedDisplayState
        self.displayHash = (resolvedDisplayState?.display as NSString?)?.hash ?? 0
        self.sourceRevealRangesFingerprint = Self.fingerprint(ranges: resolvedDisplayState?.sourceRevealRanges ?? [])
        self.containerWidth = layoutBridge?.tableLayoutWidth
            ?? textView.textContainer?.containerSize.width
            ?? textView.bounds.width
        self.visibleRect = textView.visibleRect
        self.baseFont = resolvedFont
        self.fontName = resolvedFont.fontName
        self.fontSize = resolvedFont.pointSize
        self.configuration = resolvedConfiguration
        self.runtimeSettings = runtimeSettings
    }

    static func == (lhs: RenderedTableLayoutRequest, rhs: RenderedTableLayoutRequest) -> Bool {
        lhs.visibleRect == rhs.visibleRect && lhs.canReuseCellMeasurements(from: rhs)
    }

    fileprivate func canReuseCellMeasurements(from other: RenderedTableLayoutRequest) -> Bool {
        displayRange == other.displayRange
            && textStorageID == other.textStorageID
            && textLength == other.textLength
            && textHash == other.textHash
            && sourceHash == other.sourceHash
            && displayHash == other.displayHash
            && sourceRevealRangesFingerprint == other.sourceRevealRangesFingerprint
            && containerWidth == other.containerWidth
            && baseFont == other.baseFont
            && runtimeSettings == other.runtimeSettings
            && sourceText == other.sourceText
            && displayState?.mode == other.displayState?.mode
            && displayState?.display == other.displayState?.display
            && displayState?.segments == other.displayState?.segments
    }

    private static func fingerprint(ranges: [NSRange]) -> Int {
        var hasher = Hasher()
        for range in ranges.sorted(by: {
            if $0.location == $1.location { return $0.length < $1.length }
            return $0.location < $1.location
        }) {
            hasher.combine(range.location)
            hasher.combine(range.length)
        }
        return hasher.finalize()
    }
}

final class RenderedTableLayoutCache {
    private var cachedRequest: RenderedTableLayoutRequest?
    private var cachedLayouts: [RenderedTableLayout] = []

    private(set) var hitCount = 0
    private(set) var missCount = 0

    func layouts(
        for request: RenderedTableLayoutRequest,
        textView: NSTextView,
        layoutBridge: LayoutBridge?,
        manager: RenderedTableLayoutManager = .default
    ) -> [RenderedTableLayout] {
        if request == cachedRequest {
            hitCount += 1
            return cachedLayouts
        }
        missCount += 1
        var resolvedManager = manager
        resolvedManager.runtimeSettings = request.runtimeSettings
        // Row positions are viewport-relative. Re-query TextKit after scrolling,
        // but keep the previous local cell layouts when only the viewport changed.
        var measuredRows: [NSRange: RenderedTableLayout.RowFrame] = [:]
        if let cachedRequest, request.canReuseCellMeasurements(from: cachedRequest) {
            for layout in cachedLayouts {
                for row in layout.rowFrames {
                    measuredRows[row.row.displayRange] = row
                }
            }
        }
        let layouts = resolvedManager.layouts(
            for: request,
            textView: textView,
            layoutBridge: layoutBridge,
            measuredRows: measuredRows
        )
        cachedRequest = request
        cachedLayouts = layouts
        return layouts
    }

    func invalidate() {
        cachedRequest = nil
        cachedLayouts = []
    }
}

enum RenderedTableCellRun: Equatable {
    case text(String)
    case softBreak
    case styledInline(NSAttributedString)
    case atom(size: CGSize)
    case sourceText(String)
}

struct RenderedTableCellLineFragment: Equatable {
    let characterRange: NSRange
    let lineRect: CGRect
    let usedRect: CGRect
    let caretStops: [CGFloat]

    var maxCharacterLocation: Int {
        NSMaxRange(characterRange)
    }

    func nearestCharacterOffset(forLocalX localX: CGFloat) -> Int {
        guard !caretStops.isEmpty else { return characterRange.location }
        if localX <= caretStops[0] {
            return characterRange.location
        }
        if let last = caretStops.last,
           localX >= last {
            return maxCharacterLocation
        }

        var nearestIndex = 0
        var nearestDistance = CGFloat.greatestFiniteMagnitude
        for (index, stop) in caretStops.enumerated() {
            let distance = abs(localX - stop)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestIndex = index
            }
        }
        return min(maxCharacterLocation, characterRange.location + nearestIndex)
    }

    func localX(forCharacterOffset offset: Int) -> CGFloat {
        guard !caretStops.isEmpty else { return lineRect.minX }
        let index = min(max(0, offset - characterRange.location), caretStops.count - 1)
        return caretStops[index]
    }
}

struct RenderedTableCellLayoutEngine {
    struct Result: Equatable {
        let content: NSAttributedString
        let runs: [RenderedTableCellRun]
        let lineFragments: [RenderedTableCellLineFragment]
        let usedRect: CGRect
        let measuredHeight: CGFloat
        let hasSoftBreak: Bool
        let hasWrappedContent: Bool
        let hasOverflow: Bool
        let imageScale: CGFloat
    }

    static func layout(
        content: NSAttributedString,
        constrainedTo width: CGFloat,
        heightLimit: CGFloat? = nil
    ) -> Result {
        let effectiveWidth = max(1, width)
        let normalizedContent = normalizedImageAttachments(in: content, maxWidth: effectiveWidth)
        let textStorage = NSTextStorage(attributedString: normalizedContent)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(
            width: effectiveWidth,
            height: CGFloat.greatestFiniteMagnitude
        ))
        textContainer.lineFragmentPadding = 0
        textContainer.lineBreakMode = .byWordWrapping
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: textContainer)

        let usedRect = layoutManager.usedRect(for: textContainer)
        let measuredHeight = max(1, ceil(usedRect.height))
        let singleLineHeight = singleLineHeight(for: normalizedContent)
        let hasSoftBreak = normalizedContent.string.rangeOfCharacter(from: .newlines) != nil
        let hasWrappedContent = measuredHeight > singleLineHeight * 1.35
        let hasOverflow = heightLimit.map { measuredHeight > max(1, $0) + 0.5 } ?? false
        return Result(
            content: normalizedContent,
            runs: runs(in: normalizedContent),
            lineFragments: lineFragments(
                layoutManager: layoutManager,
                textContainer: textContainer,
                contentLength: normalizedContent.length
            ),
            usedRect: usedRect,
            measuredHeight: measuredHeight,
            hasSoftBreak: hasSoftBreak,
            hasWrappedContent: hasWrappedContent,
            hasOverflow: hasOverflow,
            imageScale: imageScale(in: normalizedContent)
        )
    }

    private static func normalizedImageAttachments(
        in content: NSAttributedString,
        maxWidth: CGFloat
    ) -> NSAttributedString {
        guard content.length > 0 else { return content }
        let result = NSMutableAttributedString(attributedString: content)
        let fullRange = NSRange(location: 0, length: result.length)
        result.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            let currentBounds = attachment.bounds
            let naturalSize = attachment.image?.size ?? currentBounds.size
            let width = currentBounds.width > 0 ? currentBounds.width : naturalSize.width
            let height = currentBounds.height > 0 ? currentBounds.height : naturalSize.height
            guard width.isFinite, height.isFinite, width > maxWidth, maxWidth > 0 else { return }

            let scale = maxWidth / width
            let copied = NSTextAttachment()
            copied.image = attachment.image
            copied.bounds = CGRect(
                x: currentBounds.origin.x,
                y: currentBounds.origin.y,
                width: maxWidth,
                height: max(1, height * scale)
            )
            result.removeAttribute(.attachment, range: range)
            result.addAttribute(.attachment, value: copied, range: range)
        }
        return result
    }

    private static func runs(in content: NSAttributedString) -> [RenderedTableCellRun] {
        guard content.length > 0 else { return [] }
        var result: [RenderedTableCellRun] = []
        let nsString = content.string as NSString
        content.enumerateAttributes(in: NSRange(location: 0, length: content.length), options: []) { attrs, range, _ in
            if let attachment = attrs[.attachment] as? NSTextAttachment {
                let boundsSize = attachment.bounds.size
                let size = boundsSize.width > 0 && boundsSize.height > 0
                    ? boundsSize
                    : (attachment.image?.size ?? boundsSize)
                result.append(.atom(size: size))
                return
            }
            let text = nsString.substring(with: range)
            var cursor = 0
            let nsText = text as NSString
            while cursor < nsText.length {
                let characterRange = nsText.rangeOfComposedCharacterSequence(at: cursor)
                let character = nsText.substring(with: characterRange)
                if character.rangeOfCharacter(from: .newlines) != nil {
                    result.append(.softBreak)
                } else {
                    result.append(.styledInline(NSAttributedString(string: character, attributes: attrs)))
                }
                cursor = NSMaxRange(characterRange)
            }
        }
        return result
    }

    private static func singleLineHeight(for content: NSAttributedString) -> CGFloat {
        var font: NSFont?
        if content.length > 0 {
            font = content.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        }
        let resolvedFont = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        return ceil(resolvedFont.ascender - resolvedFont.descender + resolvedFont.leading) + 4
    }

    private static func imageScale(in content: NSAttributedString) -> CGFloat {
        guard content.length > 0 else { return 1 }
        var scale: CGFloat = 1
        content.enumerateAttribute(.attachment, in: NSRange(location: 0, length: content.length), options: []) { value, _, _ in
            guard let attachment = value as? NSTextAttachment,
                  let image = attachment.image,
                  image.size.width > 0,
                  attachment.bounds.width > 0 else {
                return
            }
            scale = min(scale, attachment.bounds.width / image.size.width)
        }
        return scale
    }

    private static func lineFragments(
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        contentLength: Int
    ) -> [RenderedTableCellLineFragment] {
        guard contentLength > 0,
              layoutManager.numberOfGlyphs > 0 else {
            return []
        }

        var fragments: [RenderedTableCellLineFragment] = []
        let glyphRange = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, lineGlyphRange, _ in
            var actualGlyphRange = NSRange(location: 0, length: 0)
            let characterRange = layoutManager.characterRange(
                forGlyphRange: lineGlyphRange,
                actualGlyphRange: &actualGlyphRange
            )
            let clampedCharacterRange = NSIntersectionRange(
                characterRange,
                NSRange(location: 0, length: contentLength)
            )
            guard clampedCharacterRange.length > 0 else { return }
            let lineRect = layoutManager.lineFragmentRect(
                forGlyphAt: lineGlyphRange.location,
                effectiveRange: nil
            )
            let stops = caretStops(
                for: clampedCharacterRange,
                lineGlyphRange: lineGlyphRange,
                usedRect: usedRect,
                layoutManager: layoutManager
            )
            fragments.append(RenderedTableCellLineFragment(
                characterRange: clampedCharacterRange,
                lineRect: lineRect,
                usedRect: usedRect,
                caretStops: stops
            ))
        }
        return fragments
    }

    private static func caretStops(
        for characterRange: NSRange,
        lineGlyphRange: NSRange,
        usedRect: CGRect,
        layoutManager: NSLayoutManager
    ) -> [CGFloat] {
        let lineGlyphEnd = NSMaxRange(lineGlyphRange)
        let storageLength = layoutManager.textStorage?.length ?? 0
        return (characterRange.location...NSMaxRange(characterRange)).map { offset in
            guard offset < storageLength else {
                return usedRect.maxX
            }
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: offset)
            if glyphIndex >= lineGlyphRange.location, glyphIndex < lineGlyphEnd {
                return layoutManager.location(forGlyphAt: glyphIndex).x
            }
            if offset >= NSMaxRange(characterRange) {
                return usedRect.maxX
            }
            return usedRect.minX
        }
    }
}

struct RenderedTableLayoutManager {
    static let `default` = RenderedTableLayoutManager()

    var runtimeSettings: RenderedTableRuntimeSettings = .default

    private var automaticCellDrawingSlack: CGFloat {
        6
    }

    func layout(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> RenderedTableLayout? {
        layout(
            for: RenderedTableLayoutRequest(
                displayRange: displayRange,
                textView: textView,
                layoutBridge: layoutBridge,
                runtimeSettings: runtimeSettings
            ),
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    func layout(
        for request: RenderedTableLayoutRequest,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> RenderedTableLayout? {
        let layouts = layouts(
            for: request,
            textView: textView,
            layoutBridge: layoutBridge
        )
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

    func layouts(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> [RenderedTableLayout] {
        layouts(
            for: RenderedTableLayoutRequest(
                displayRange: displayRange,
                textView: textView,
                layoutBridge: layoutBridge,
                runtimeSettings: runtimeSettings
            ),
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    func layouts(
        for request: RenderedTableLayoutRequest,
        textView: NSTextView,
        layoutBridge: LayoutBridge?,
        measuredRows: [NSRange: RenderedTableLayout.RowFrame] = [:]
    ) -> [RenderedTableLayout] {
        let parserBackedRows = rowFrames(
            for: request,
            textView: textView,
            layoutBridge: layoutBridge,
            measuredRows: measuredRows
        )
        if !parserBackedRows.isEmpty {
            return groupedLayouts(from: parserBackedRows)
        }

        if request.parsedDocument != nil || request.displayState != nil {
            return []
        }

        return groupedLayouts(from: rowFrames(
            intersecting: request.displayRange,
            textView: textView,
            layoutBridge: layoutBridge
        ))
    }

    func columnRects(
        rowRect: CGRect,
        columnCount: Int
    ) -> [CGRect] {
        let count = max(1, columnCount)
        let columnWidth = max(8, rowRect.width / CGFloat(count))
        return (0..<count).map { column in
            let left = rowRect.minX + CGFloat(column) * columnWidth
            let right = column == count - 1 ? rowRect.maxX : min(rowRect.maxX, left + columnWidth)
            return CGRect(
                x: left,
                y: rowRect.minY,
                width: max(8, right - left),
                height: max(8, rowRect.height)
            )
        }
    }

    func cellFrameRect(
        rowRect: CGRect,
        column: Int,
        columnCount: Int
    ) -> CGRect {
        let rects = columnRects(rowRect: rowRect, columnCount: columnCount)
        let index = min(max(0, column), max(0, rects.count - 1))
        return rects[index]
    }

    func contentRect(in frameRect: CGRect) -> CGRect {
        let padding = runtimeSettings.padding
        let left = frameRect.minX + padding.left
        let right = frameRect.maxX - padding.right
        let top = frameRect.minY + padding.top
        let bottom = frameRect.maxY - padding.bottom
        return CGRect(
            x: left,
            y: top,
            width: max(8, right - left),
            height: max(8, bottom - top)
        )
    }

    func tableWidth(
        columnCount: Int,
        baseFont: NSFont,
        layoutBridge: LayoutBridge?
    ) -> CGFloat {
        let count = CGFloat(max(1, columnCount))
        let fontScaledColumnWidth = max(156, ceil(baseFont.pointSize * 8))
        let fontScaledWidth = fontScaledColumnWidth * count
        guard let availableWidth = layoutBridge?.tableLayoutWidth,
              availableWidth.isFinite,
              availableWidth > 0 else {
            return fontScaledWidth
        }

        let safetyInset = min(max(48, availableWidth * 0.08), 120)
        let readableMaxWidth = max(160, availableWidth - safetyInset)
        let readablePreferredWidth = max(fontScaledWidth, availableWidth * 0.78)
        return min(readableMaxWidth, readablePreferredWidth)
    }

    func contentWidth(
        columnCount: Int,
        tableWidth: CGFloat
    ) -> CGFloat {
        let columnWidth = tableWidth / CGFloat(max(1, columnCount))
        return max(8, columnWidth - runtimeSettings.padding.left - runtimeSettings.padding.right)
    }

    func measureCellContent(
        _ content: NSAttributedString,
        columnCount: Int,
        baseFont: NSFont,
        layoutBridge: LayoutBridge?,
        heightLimit: CGFloat? = nil
    ) -> RenderedTableCellLayoutEngine.Result {
        RenderedTableCellLayoutEngine.layout(
            content: content,
            constrainedTo: contentWidth(
                columnCount: columnCount,
                tableWidth: tableWidth(
                    columnCount: columnCount,
                    baseFont: baseFont,
                    layoutBridge: layoutBridge
                )
            ),
            heightLimit: heightLimit
        )
    }

    static func attributedCellContent(
        source: String,
        displayMode: RenderedTableLayout.CellDisplayMode,
        isHeader: Bool,
        baseFont: NSFont,
        fontName: String,
        fontSize: CGFloat,
        alignment: MarkdownTableAlignment,
        configuration: MarkdownEditorConfiguration
    ) -> NSAttributedString {
        let resolvedFont = isHeader
            ? headerFont(baseFont: baseFont, configuration: configuration)
            : baseFont
        let cellState = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: displayMode == .cellSourceReveal ? .source : .wysiwyg,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        let display = cellState.display.isEmpty ? MarkdownDisplayService.emptyTableCellPlaceholder : cellState.display
        let attributed = NSMutableAttributedString(string: display, attributes: [
            .font: resolvedFont,
            .foregroundColor: configuration.theme.bodyText
        ])
        let fullRange = NSRange(location: 0, length: attributed.length)
        guard fullRange.length > 0 else { return attributed }

        for styledRange in MarkdownStyler.styleAttributes(
            text: display,
            fontName: fontName,
            fontSize: fontSize,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: cellState,
            configuration: configuration
        ) {
            let range = NSIntersectionRange(styledRange.range, fullRange)
            guard range.length > 0 else { continue }
            attributed.addAttributes(styledRange.attributes, range: range)
        }

        restoreVisibleForegroundIfNeeded(
            in: attributed,
            fallbackColor: configuration.theme.bodyText
        )

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = textAlignment(for: alignment)
        paragraph.paragraphSpacing = 0
        paragraph.paragraphSpacingBefore = 0
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: fullRange)
        return attributed
    }

    private static func restoreVisibleForegroundIfNeeded(
        in attributed: NSMutableAttributedString,
        fallbackColor: NSColor
    ) {
        let fullRange = NSRange(location: 0, length: attributed.length)
        guard fullRange.length > 0 else { return }

        var hasDrawableContent = false
        var hasVisibleForeground = false
        attributed.enumerateAttributes(in: fullRange, options: []) { attrs, range, stop in
            if attrs[.attachment] is NSTextAttachment {
                hasDrawableContent = true
                hasVisibleForeground = true
                stop.pointee = true
                return
            }

            let substring = (attributed.string as NSString).substring(with: range)
            guard substring.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else {
                return
            }
            hasDrawableContent = true
            if let color = attrs[.foregroundColor] as? NSColor {
                if color.alphaComponent > 0.01 {
                    hasVisibleForeground = true
                    stop.pointee = true
                }
            } else {
                hasVisibleForeground = true
                stop.pointee = true
            }
        }

        guard hasDrawableContent, !hasVisibleForeground else { return }
        attributed.removeAttribute(.foregroundColor, range: fullRange)
        attributed.addAttribute(.foregroundColor, value: fallbackColor, range: fullRange)
    }

    func styleAttributes(
        document: MarkdownParsedDocument,
        displayState: MarkdownDisplayState?,
        scopedRanges: [NSRange]? = nil,
        baseFont: NSFont,
        fontName: String,
        fontSize: CGFloat,
        layoutBridge: LayoutBridge?,
        configuration: MarkdownEditorConfiguration
    ) -> [StyledRange] {
        guard let displayState,
              displayState.mode == .wysiwyg else {
            return []
        }

        let nsSource = displayState.storage as NSString
        let nsDisplay = displayState.display as NSString
        var result: [StyledRange] = []

        for tableNode in document.markup.descendants(includingSelf: true) {
            guard case .table(let columns) = tableNode.kind else { continue }
            guard !displayState.sourceRevealRanges.contains(where: { sourceRange($0, covers: tableNode.range) }) else {
                continue
            }

            let rows = tableNode.descendants()
                .filter {
                    if case .tableRow = $0.kind { return true }
                    return false
                }
                .sorted { $0.range.location < $1.range.location }
            let columnCount = max(1, columns.map(\.index).max().map { $0 + 1 } ?? 0)

            for (rowIndex, rowNode) in rows.enumerated() {
                let rowDisplayRange = displayParagraphRange(
                    containing: displayState.displayRange(forStorageRange: rowNode.range),
                    in: nsDisplay
                )
                guard rowDisplayRange.location != NSNotFound,
                      rowDisplayRange.length > 0,
                      NSMaxRange(rowDisplayRange) <= nsDisplay.length else {
                    continue
                }

                // Restyling a single paragraph must not parse and measure every other cell.
                if let scopedRanges, !scopedRanges.contains(where: {
                    NSIntersectionRange($0, rowDisplayRange).length > 0
                }) {
                    continue
                }
                var cellAttributes: [(range: NSRange, attributes: [NSAttributedString.Key: Any])] = []
                var rowHasSoftBreak = false
                var rowHasWrappedCell = false
                var maxCellHeight: CGFloat = 0
                let cells = rowNode.children
                    .filter {
                        if case .tableCell = $0.kind { return true }
                        return false
                    }
                    .sorted { $0.range.location < $1.range.location }

                for cellNode in cells {
                    guard let contentRange = cellNode.contentRange,
                          contentRange.location != NSNotFound,
                          NSMaxRange(contentRange) <= nsSource.length,
                          case .tableCell(let row, let column, let alignment) = cellNode.kind else {
                        continue
                    }
                    let displayRange = displayState.displayRange(forStorageRange: contentRange)
                    guard displayRange.location != NSNotFound,
                          displayRange.length > 0,
                          NSMaxRange(displayRange) <= nsDisplay.length else {
                        continue
                    }

                    let source = nsSource.substring(with: contentRange)
                    let displayMode: RenderedTableLayout.CellDisplayMode = displayState.sourceRevealRanges.contains {
                        sourceRange($0, touches: contentRange)
                    } ? .cellSourceReveal : .renderedCell
                    let rawContent = Self.attributedCellContent(
                        source: source,
                        displayMode: displayMode,
                        isHeader: row == 0,
                        baseFont: baseFont,
                        fontName: fontName,
                        fontSize: fontSize,
                        alignment: alignment,
                        configuration: configuration
                    )
                    let measuredCell = measureCellContent(
                        rawContent,
                        columnCount: max(columnCount, cells.count),
                        baseFont: baseFont,
                        layoutBridge: layoutBridge
                    )
                    let hasSoftBreak = measuredCell.hasSoftBreak
                    let measuredHeight = measuredCell.measuredHeight
                    let singleLineHeight = ceil(baseFont.ascender - baseFont.descender + baseFont.leading) + 4
                    let hasWrappedContent = measuredCell.hasWrappedContent || measuredHeight > singleLineHeight * 1.35
                    rowHasSoftBreak = rowHasSoftBreak || hasSoftBreak
                    rowHasWrappedCell = rowHasWrappedCell || hasWrappedContent
                    maxCellHeight = max(maxCellHeight, measuredHeight)

                    var attrs: [NSAttributedString.Key: Any] = [
                        .markdownTable: true,
                        .markdownTableRowKey: rowDisplayRange.location,
                        .markdownRenderedTableLayoutID: layoutID(for: rowDisplayRange),
                        .markdownTableCellColumn: column,
                        .markdownTableCellAlignment: alignment.rawValue,
                        .markdownTableBorderColor: configuration.theme.tableBorder,
                        .markdownTableHeaderBackgroundColor: configuration.theme.tableHeaderBackground,
                        .markdownTableAlternateRowBackgroundColor: configuration.theme.tableAlternateRowBackground,
                        .markdownRenderedTableCellContent: measuredCell.content,
                        .markdownRenderedTableCellSourceRange: NSValue(range: contentRange),
                        .markdownRenderedTableCellDisplayMode: displayMode.rawValue,
                        .markdownRenderedTableColumnCount: max(columnCount, cells.count),
                        .markdownRenderedTableCellHasSoftBreak: hasSoftBreak,
                        .markdownRenderedTableCellHasWrappedContent: hasWrappedContent,
                        .markdownRenderedTableCellOverflow: measuredCell.hasOverflow,
                        .markdownRenderedTableCellImageScale: measuredCell.imageScale,
                        .markdownRenderedTableCellVerticalAlignment: runtimeSettings.defaultVerticalAlignment.rawValue,
                        .markdownRenderedTableRowHeightMode: runtimeSettings.rowHeightMode.debugDescription,
                        .foregroundColor: NSColor.clear,
                        .spellingState: 0
                    ]
                    if row == 0 {
                        attrs[.markdownTableHeader] = true
                    } else {
                        attrs[.markdownTableRowIndex] = row
                    }
                    cellAttributes.append((displayRange, attrs))
                }

                guard !cellAttributes.isEmpty else { continue }
                let paragraph = MarkdownStyleApplierAppKit.tableParagraphStyle(
                    baseFont: baseFont,
                    layoutBridge: layoutBridge,
                    configuration: configuration,
                    columns: columns
                ).mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                let rowHeight = rowHeight(
                    forMeasuredCellHeights: [maxCellHeight],
                    minimumLineHeight: paragraph.minimumLineHeight
                )
                paragraph.minimumLineHeight = rowHeight
                paragraph.maximumLineHeight = rowHeight
                // The rows of a table are drawn edge to edge. Their backing lines lie
                // under them only with nothing between them, and TextKit finds its
                // selection highlight and caret on the backing lines. Room after the
                // table stays with the last row.
                paragraph.paragraphSpacing = rowIndex == rows.count - 1 ? automaticCellDrawingSlack + 4 : 0
                paragraph.tabStops = tabStops(
                    columnCount: max(columnCount, cells.count),
                    columns: columns,
                    baseFont: baseFont,
                    layoutBridge: layoutBridge
                )

                result.append((rowDisplayRange, [
                    .paragraphStyle: paragraph,
                    .markdownTable: true,
                    .markdownTableRowKey: rowDisplayRange.location,
                    .markdownRenderedTableLayoutID: layoutID(for: rowDisplayRange),
                    .markdownRenderedTableColumnCount: max(columnCount, cells.count),
                    .markdownRenderedTableCellHasSoftBreak: rowHasSoftBreak,
                    .markdownRenderedTableCellHasWrappedContent: rowHasWrappedCell,
                    .markdownRenderedTableCellOverflow: cellAttributes.contains {
                        ($0.attributes[.markdownRenderedTableCellOverflow] as? Bool) == true
                    },
                    .markdownRenderedTableRowHeightMode: runtimeSettings.rowHeightMode.debugDescription,
                    .foregroundColor: NSColor.clear,
                    .spellingState: 0
                ]))
                result += cellAttributes
            }
        }

        return result
    }

    /// The tab stops that put a row's text on its cells: one per column, at the
    /// content edge the column is aligned to. The leading tab of a row and the ones
    /// between its cells take each cell's text to its stop, so the row's backing text
    /// lies under the text the cells are drawn with.
    func tabStops(
        columnCount: Int,
        columns: [MarkdownTableColumn],
        baseFont: NSFont,
        layoutBridge: LayoutBridge?
    ) -> [NSTextTab] {
        let count = max(1, columnCount)
        let columnWidth = tableWidth(
            columnCount: columnCount,
            baseFont: baseFont,
            layoutBridge: layoutBridge
        ) / CGFloat(count)
        let alignmentByColumn = Dictionary(uniqueKeysWithValues: columns.map { ($0.index, $0.alignment) })
        let padding = runtimeSettings.padding
        return (0..<count).map { column in
            let leading = CGFloat(column) * columnWidth + padding.left
            let trailing = CGFloat(column + 1) * columnWidth - padding.right
            switch alignmentByColumn[column] ?? .none {
            case .right:
                return NSTextTab(textAlignment: .right, location: trailing)
            case .center:
                return NSTextTab(textAlignment: .center, location: (leading + trailing) / 2)
            case .none, .left:
                return NSTextTab(textAlignment: .left, location: leading)
            }
        }
    }

    func rowHeight(
        forMeasuredCellHeights measuredCellHeights: [CGFloat],
        minimumLineHeight: CGFloat
    ) -> CGFloat {
        switch runtimeSettings.rowHeightMode {
        case .automatic:
            let measuredHeight = measuredCellHeights.max() ?? 0
            let drawingSlack = measuredHeight > 0 ? automaticCellDrawingSlack : 0
            return max(
                minimumLineHeight,
                ceil(measuredHeight + runtimeSettings.padding.top + runtimeSettings.padding.bottom + drawingSlack)
            )
        case .locked(let height):
            return max(8, height)
        }
    }

    private func displayParagraphRange(
        containing displayRange: NSRange,
        in nsDisplay: NSString
    ) -> NSRange {
        guard displayRange.location != NSNotFound,
              displayRange.length > 0,
              nsDisplay.length > 0 else {
            return displayRange
        }

        let location = min(max(0, displayRange.location), nsDisplay.length - 1)
        let paragraphRange = nsDisplay.paragraphRange(for: NSRange(location: location, length: 0))
        guard paragraphRange.location != NSNotFound,
              paragraphRange.length > 0,
              NSMaxRange(paragraphRange) <= nsDisplay.length else {
            return displayRange
        }
        return paragraphRange
    }

    func cellFrames(
        in rowRange: NSRange,
        rowRect: CGRect,
        textStorage: NSTextStorage
    ) -> [RenderedTableLayout.CellFrame] {
        let layoutCells = RenderedTableLayout.cells(in: rowRange, textStorage: textStorage)
        guard !layoutCells.isEmpty else { return [] }
        let fallbackCount = max(layoutCells.map(\.column).max().map { $0 + 1 } ?? 0, layoutCells.count)
        let columnCount = RenderedTableLayout.columnCount(in: rowRange, textStorage: textStorage, fallback: fallbackCount)
        return layoutCells.map { cell in
            let frameRect = cellFrameRect(
                rowRect: rowRect,
                column: cell.column,
                columnCount: columnCount
            )
            let contentRect = contentRect(in: frameRect)
            let heightLimit: CGFloat?
            switch runtimeSettings.rowHeightMode {
            case .automatic:
                heightLimit = nil
            case .locked:
                heightLimit = contentRect.height
            }
            let measured = RenderedTableCellLayoutEngine.layout(
                content: cell.content,
                constrainedTo: contentRect.width,
                heightLimit: heightLimit
            )
            let drawRect = alignedDrawRect(
                usedHeight: measured.measuredHeight,
                contentRect: contentRect,
                verticalAlignment: runtimeSettings.defaultVerticalAlignment,
                allowsDrawingSlack: runtimeSettings.rowHeightMode == .automatic
            )
            return RenderedTableLayout.CellFrame(
                cell: cell.withLayoutContent(
                    measured.content,
                    runs: measured.runs,
                    lineFragments: measured.lineFragments,
                    hasSoftBreak: measured.hasSoftBreak,
                    hasWrappedContent: measured.hasWrappedContent,
                    hasOverflow: measured.hasOverflow,
                    imageScale: measured.imageScale,
                    verticalAlignment: runtimeSettings.defaultVerticalAlignment
                ),
                frameRect: frameRect,
                contentRect: contentRect,
                drawRect: drawRect,
                usedContentRect: measured.usedRect.offsetBy(dx: contentRect.minX, dy: contentRect.minY),
                hasOverflow: measured.hasOverflow
            )
        }
    }

    func rowFrames(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> [RenderedTableLayout.RowFrame] {
        guard let textStorage = textView.textStorage,
              textStorage.length > 0 else {
            return []
        }
        return RenderedTableLayout.rows(intersecting: displayRange, in: textStorage).compactMap { row in
            guard let rowRect = textView.viewRect(forCharacterRange: row.displayRange, using: layoutBridge),
                  rowRect.width.isFinite,
                  rowRect.height.isFinite,
                  rowRect.width > 0,
                  rowRect.height > 0 else {
                return nil
            }
            // Keep in sync with RenderedTableLayoutRequest.init: never derive the
            // table font from the caret's current font.
            let resolvedFont = (textView as? NativeTextView)?.baseFont
                ?? textView.font
                ?? NSFont.systemFont(ofSize: 14)
            let effectiveRowRect = resolvedRowRect(CGRect(
                x: rowRect.minX,
                y: rowRect.minY,
                width: max(8, tableWidth(
                    columnCount: row.cellCount,
                    baseFont: resolvedFont,
                    layoutBridge: layoutBridge
                )),
                height: rowRect.height
            ))
            return RenderedTableLayout.RowFrame(
                layoutID: layoutID(for: row.displayRange),
                row: row,
                rowRect: effectiveRowRect,
                columnRects: columnRects(rowRect: effectiveRowRect, columnCount: row.cellCount),
                cellFrames: cellFrames(
                    in: row.displayRange,
                    rowRect: effectiveRowRect,
                    textStorage: textStorage
                )
            )
        }
    }

    func rowFrames(
        for request: RenderedTableLayoutRequest,
        textView: NSTextView,
        layoutBridge: LayoutBridge?,
        measuredRows: [NSRange: RenderedTableLayout.RowFrame] = [:]
    ) -> [RenderedTableLayout.RowFrame] {
        guard let parsedDocument = request.parsedDocument,
              let displayState = request.displayState,
              displayState.mode == .wysiwyg,
              displayState.storage == parsedDocument.text else {
            return []
        }

        let nsDisplay = displayState.display as NSString
        let tables = tableStructures(in: parsedDocument)
        guard !tables.isEmpty else { return [] }

        var frames: [RenderedTableLayout.RowFrame] = []
        for table in tables {
            guard !displayState.sourceRevealRanges.contains(where: { sourceRange($0, covers: table.range) }) else {
                continue
            }
            let tableDisplayRange = displayState.mergedDisplayRange(intersectingStorageRange: table.range)
                ?? displayState.displayRange(forStorageRange: table.range)
            if let requestRange = request.displayRange,
               NSIntersectionRange(tableDisplayRange, requestRange).length == 0 {
                continue
            }

            let declaredColumnCount = table.columns.map(\.index).max().map { $0 + 1 } ?? 0
            let rowColumnCount = table.rows
                .map { row in row.cells.map(\.columnIndex).max().map { $0 + 1 } ?? 0 }
                .max() ?? 0
            let columnCount = max(1, max(declaredColumnCount, rowColumnCount))
            let alignments = Dictionary(uniqueKeysWithValues: table.columns.map { ($0.index, $0.alignment) })
            var rowInputs: [(row: MarkdownTableRow, displayRange: NSRange, rect: CGRect)] = []

            for row in table.rows.sorted(by: { $0.index < $1.index }) {
                let rowDisplayRange = displayParagraphRange(
                    containing: displayState.displayRange(forStorageRange: row.range),
                    in: nsDisplay
                )
                guard rowDisplayRange.location != NSNotFound,
                      rowDisplayRange.length > 0,
                      NSMaxRange(rowDisplayRange) <= nsDisplay.length else {
                    continue
                }
                guard let rowRect = textView.viewRect(forCharacterRange: rowDisplayRange, using: layoutBridge),
                      rowRect.width.isFinite,
                      rowRect.height.isFinite,
                      rowRect.width > 0,
                      rowRect.height > 0 else {
                    continue
                }
                rowInputs.append((row, rowDisplayRange, rowRect))
            }

            guard !rowInputs.isEmpty else { continue }
            let tableX = rowInputs.map(\.rect.minX).min() ?? 0
            let resolvedTableWidth = max(8, tableWidth(
                columnCount: columnCount,
                baseFont: request.baseFont,
                layoutBridge: layoutBridge
            ))
            var rowY = rowInputs.first?.rect.minY ?? 0

            for input in rowInputs {
                let provisionalRowRect = resolvedRowRect(CGRect(
                    x: tableX,
                    y: rowY,
                    width: resolvedTableWidth,
                    height: max(8, input.rect.height)
                ))
                let measuredCellFrames: [RenderedTableLayout.CellFrame]
                if let cached = measuredRows[input.displayRange],
                   cached.row.cellCount == columnCount, cached.rowRect.width == resolvedTableWidth {
                    measuredCellFrames = cached.cellFrames
                } else {
                    measuredCellFrames = cellFrames(
                        for: input.row,
                        columnCount: columnCount,
                        alignments: alignments,
                        rowRect: provisionalRowRect,
                        request: request,
                        displayState: displayState
                    )
                }
                guard !measuredCellFrames.isEmpty else { continue }

                let finalRowHeight = rowHeight(
                    forMeasuredCellHeights: measuredCellFrames.map(\.usedContentRect.height),
                    minimumLineHeight: input.rect.height
                )
                let effectiveRowRect = resolvedRowRect(CGRect(
                    x: tableX,
                    y: rowY,
                    width: resolvedTableWidth,
                    height: finalRowHeight
                ))
                let columns = columnRects(rowRect: effectiveRowRect, columnCount: columnCount)
                let cellFrames = measuredCellFrames.map { measured in
                    positionedCell(measured, in: columns[measured.cell.column])
                }
                let layoutRow = RenderedTableLayout.Row(
                    key: input.displayRange.location,
                    displayRange: input.displayRange,
                    cellCount: columnCount,
                    hasSoftBreak: cellFrames.contains { $0.cell.hasSoftBreak },
                    hasWrappedCell: cellFrames.contains { $0.cell.hasWrappedContent }
                )
                frames.append(RenderedTableLayout.RowFrame(
                    layoutID: layoutID(for: input.displayRange),
                    row: layoutRow,
                    rowRect: effectiveRowRect,
                    columnRects: columns,
                    cellFrames: cellFrames
                ))
                rowY = effectiveRowRect.maxY
            }
        }
        return frames
    }

    func layout(
        containing rowFrame: RenderedTableLayout.RowFrame,
        among rowFrames: [RenderedTableLayout.RowFrame]
    ) -> RenderedTableLayout {
        groupedLayouts(from: rowFrames).first { layout in
            layout.rowFrames.contains { candidate in
                candidate.row.displayRange == rowFrame.row.displayRange
            }
        } ?? RenderedTableLayout(
            layoutID: "table-\(rowFrame.row.displayRange.location)-\(rowFrame.row.displayRange.length)",
            rowFrames: [rowFrame]
        )
    }

    func tableRect(
        intersecting displayRange: NSRange,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> CGRect? {
        layout(intersecting: displayRange, textView: textView, layoutBridge: layoutBridge)?.tableRect
    }

    func separatorXPositions(
        in rowRange: NSRange,
        rowRect: CGRect,
        textStorage: NSTextStorage
    ) -> [CGFloat] {
        let layoutCells = RenderedTableLayout.cells(in: rowRange, textStorage: textStorage)
        let fallbackCount = max(layoutCells.map(\.column).max().map { $0 + 1 } ?? 0, layoutCells.count)
        let columnCount = RenderedTableLayout.columnCount(in: rowRange, textStorage: textStorage, fallback: fallbackCount)
        guard columnCount > 1 else { return [] }
        return columnRects(rowRect: rowRect, columnCount: columnCount)
            .dropLast()
            .map(\.maxX)
    }

    func layoutID(for rowRange: NSRange) -> String {
        "table-row-\(rowRange.location)-\(rowRange.length)"
    }

    private func positionedCell(
        _ measured: RenderedTableLayout.CellFrame,
        in frameRect: CGRect
    ) -> RenderedTableLayout.CellFrame {
        guard frameRect != measured.frameRect else { return measured }
        let content = contentRect(in: frameRect)
        let used = measured.usedContentRect.offsetBy(
            dx: content.minX - measured.contentRect.minX,
            dy: content.minY - measured.contentRect.minY
        )
        return RenderedTableLayout.CellFrame(
            cell: measured.cell,
            frameRect: frameRect,
            contentRect: content,
            drawRect: alignedDrawRect(
                usedHeight: max(1, ceil(used.height)),
                contentRect: content,
                verticalAlignment: measured.cell.verticalAlignment,
                allowsDrawingSlack: runtimeSettings.rowHeightMode == .automatic
            ),
            usedContentRect: used,
            hasOverflow: measured.hasOverflow
        )
    }

    private func cellFrames(
        for row: MarkdownTableRow,
        columnCount: Int,
        alignments: [Int: MarkdownTableAlignment],
        rowRect: CGRect,
        request: RenderedTableLayoutRequest,
        displayState: MarkdownDisplayState
    ) -> [RenderedTableLayout.CellFrame] {
        let nsSource = displayState.storage as NSString
        let nsDisplay = displayState.display as NSString
        return row.cells.sorted(by: { $0.columnIndex < $1.columnIndex }).compactMap { cell in
            guard (0..<columnCount).contains(cell.columnIndex),
                  cell.contentRange.location != NSNotFound,
                  NSMaxRange(cell.contentRange) <= nsSource.length else {
                return nil
            }
            let displayRange = displayState.displayRange(forStorageRange: cell.contentRange)
            guard displayRange.location != NSNotFound,
                  displayRange.length > 0,
                  NSMaxRange(displayRange) <= nsDisplay.length else {
                return nil
            }

            let displayMode: RenderedTableLayout.CellDisplayMode = displayState.sourceRevealRanges.contains {
                sourceRange($0, touches: cell.contentRange)
            } ? .cellSourceReveal : .renderedCell
            let alignment = alignments[cell.columnIndex] ?? .none
            let source = nsSource.substring(with: cell.contentRange)
            let content = attributedCellContent(
                source: source,
                displayMode: displayMode,
                isHeader: row.index == 0,
                alignment: alignment,
                request: request
            )
            let frameRect = cellFrameRect(
                rowRect: rowRect,
                column: cell.columnIndex,
                columnCount: columnCount
            )
            let contentRect = contentRect(in: frameRect)
            let heightLimit: CGFloat?
            switch runtimeSettings.rowHeightMode {
            case .automatic:
                heightLimit = nil
            case .locked:
                heightLimit = contentRect.height
            }
            let measured = RenderedTableCellLayoutEngine.layout(
                content: content,
                constrainedTo: contentRect.width,
                heightLimit: heightLimit
            )
            let drawRect = alignedDrawRect(
                usedHeight: measured.measuredHeight,
                contentRect: contentRect,
                verticalAlignment: runtimeSettings.defaultVerticalAlignment,
                allowsDrawingSlack: runtimeSettings.rowHeightMode == .automatic
            )
            let layoutCell = RenderedTableLayout.Cell(
                column: cell.columnIndex,
                displayRange: displayRange,
                sourceRange: cell.contentRange,
                content: measured.content,
                displayMode: displayMode,
                hasSoftBreak: measured.hasSoftBreak,
                hasWrappedContent: measured.hasWrappedContent,
                hasOverflow: measured.hasOverflow,
                imageScale: measured.imageScale,
                horizontalAlignment: textAlignment(for: alignment),
                verticalAlignment: runtimeSettings.defaultVerticalAlignment,
                runs: measured.runs,
                lineFragments: measured.lineFragments
            )
            return RenderedTableLayout.CellFrame(
                cell: layoutCell,
                frameRect: frameRect,
                contentRect: contentRect,
                drawRect: drawRect,
                usedContentRect: measured.usedRect.offsetBy(dx: contentRect.minX, dy: contentRect.minY),
                hasOverflow: measured.hasOverflow
            )
        }
    }

    private func attributedCellContent(
        source: String,
        displayMode: RenderedTableLayout.CellDisplayMode,
        isHeader: Bool,
        alignment: MarkdownTableAlignment,
        request: RenderedTableLayoutRequest
    ) -> NSAttributedString {
        Self.attributedCellContent(
            source: source,
            displayMode: displayMode,
            isHeader: isHeader,
            baseFont: request.baseFont,
            fontName: request.fontName,
            fontSize: request.fontSize,
            alignment: alignment,
            configuration: request.configuration
        )
    }

    private func tableStructures(in parsedDocument: MarkdownParsedDocument) -> [MarkdownTableStructure] {
        parsedDocument.markup.descendants(includingSelf: true).compactMap { node in
            guard case .table(let columns) = node.kind,
                  let delimiterRange = node.markerRanges.first else {
                return nil
            }
            let rows = node.descendants()
                .compactMap(tableRow(from:))
                .sorted { $0.index < $1.index }
            guard let header = rows.first(where: { $0.index == 0 }) else {
                return nil
            }
            return MarkdownTableStructure(
                range: node.range,
                headerRange: header.range,
                delimiterRange: delimiterRange,
                bodyRanges: rows.filter { $0.index > 0 }.map(\.range),
                rows: rows,
                columns: columns
            )
        }
    }

    private func tableRow(from node: MarkdownMarkupNode) -> MarkdownTableRow? {
        guard case .tableRow(let index) = node.kind else { return nil }
        let cells = node.children
            .compactMap(tableCell(from:))
            .sorted { $0.columnIndex < $1.columnIndex }
        return MarkdownTableRow(index: index, range: node.range, cells: cells)
    }

    private func tableCell(from node: MarkdownMarkupNode) -> MarkdownTableCell? {
        guard case .tableCell(let row, let column, _) = node.kind,
              let contentRange = node.contentRange else {
            return nil
        }
        return MarkdownTableCell(
            rowIndex: row,
            columnIndex: column,
            range: node.range,
            contentRange: contentRange
        )
    }

    private func sourceRange(_ lhs: NSRange, touches rhs: NSRange) -> Bool {
        guard lhs.location != NSNotFound,
              rhs.location != NSNotFound else {
            return false
        }
        if NSIntersectionRange(lhs, rhs).length > 0 {
            return true
        }
        return lhs.location == rhs.location
            || NSMaxRange(lhs) == rhs.location
            || NSMaxRange(rhs) == lhs.location
    }

    private func sourceRange(_ lhs: NSRange, covers rhs: NSRange) -> Bool {
        guard lhs.location != NSNotFound,
              rhs.location != NSNotFound else {
            return false
        }
        return lhs.location <= rhs.location && NSMaxRange(lhs) >= NSMaxRange(rhs)
    }

    private static func headerFont(
        baseFont: NSFont,
        configuration: MarkdownEditorConfiguration
    ) -> NSFont {
        let weight = min(max(configuration.theme.tableHeaderFontWeight, -1), 1)
        guard let descriptor = baseFont.fontDescriptor.addingAttributes([
            .traits: [NSFontDescriptor.TraitKey.weight: weight]
        ]) as NSFontDescriptor? else {
            return baseFont
        }
        return NSFont(descriptor: descriptor, size: baseFont.pointSize) ?? baseFont
    }

    private static func textAlignment(for tableAlignment: MarkdownTableAlignment) -> NSTextAlignment {
        switch tableAlignment {
        case .right:
            return .right
        case .center:
            return .center
        case .none, .left:
            return .left
        }
    }

    private func textAlignment(for tableAlignment: MarkdownTableAlignment) -> NSTextAlignment {
        Self.textAlignment(for: tableAlignment)
    }

    private func alignedDrawRect(
        usedHeight: CGFloat,
        contentRect: CGRect,
        verticalAlignment: RenderedTableVerticalAlignment,
        allowsDrawingSlack: Bool
    ) -> CGRect {
        let drawingSlack = allowsDrawingSlack ? automaticCellDrawingSlack : 0
        let height = min(max(1, usedHeight + drawingSlack), contentRect.height)
        let y: CGFloat
        switch verticalAlignment {
        case .top:
            y = contentRect.minY
        case .middle:
            y = contentRect.minY + max(0, (contentRect.height - height) / 2)
        case .bottom:
            y = contentRect.maxY - height
        }
        return CGRect(x: contentRect.minX, y: y, width: contentRect.width, height: height)
    }

    private func resolvedRowRect(_ rowRect: CGRect) -> CGRect {
        switch runtimeSettings.rowHeightMode {
        case .automatic:
            return rowRect
        case .locked(let height):
            return CGRect(
                x: rowRect.minX,
                y: rowRect.minY,
                width: rowRect.width,
                height: max(8, height)
            )
        }
    }

    private func groupedLayouts(
        from rowFrames: [RenderedTableLayout.RowFrame]
    ) -> [RenderedTableLayout] {
        let sortedFrames = rowFrames.sorted {
            if $0.row.displayRange.location == $1.row.displayRange.location {
                return $0.row.displayRange.length < $1.row.displayRange.length
            }
            return $0.row.displayRange.location < $1.row.displayRange.location
        }
        guard !sortedFrames.isEmpty else { return [] }

        var groups: [[RenderedTableLayout.RowFrame]] = []
        var current: [RenderedTableLayout.RowFrame] = []
        for frame in sortedFrames {
            if let previous = current.last,
               isSameRenderedTable(previous: previous, next: frame) {
                current.append(frame)
            } else {
                if !current.isEmpty {
                    groups.append(current)
                }
                current = [frame]
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }

        return groups.map { frames in
            let first = frames.first?.row.displayRange.location ?? 0
            let last = frames.last.map { NSMaxRange($0.row.displayRange) } ?? first
            return RenderedTableLayout(
                layoutID: "table-\(first)-\(max(0, last - first))",
                rowFrames: frames
            )
        }
    }

    private func isSameRenderedTable(
        previous: RenderedTableLayout.RowFrame,
        next: RenderedTableLayout.RowFrame
    ) -> Bool {
        let previousEnd = NSMaxRange(previous.row.displayRange)
        let displayRowsAreAdjacent = next.row.displayRange.location <= previousEnd + 1
        let previousRect = previous.rowRect
        let nextRect = next.rowRect
        let verticalRowsAreAdjacent = nextRect.minY <= previousRect.maxY + 6
        let horizontallyAligned = abs(nextRect.minX - previousRect.minX) <= 2
            && abs(nextRect.width - previousRect.width) <= 2
        return displayRowsAreAdjacent && verticalRowsAreAdjacent && horizontallyAligned
    }
}

struct RenderedTableLayout: Equatable {
    static let cellHorizontalPadding: CGFloat = 12
    static let cellVerticalPadding: CGFloat = 7

    let layoutID: String
    let rowFrames: [RowFrame]

    var rows: [Row] { rowFrames.map(\.row) }
    var cells: [Cell] { rowFrames.flatMap { $0.cellFrames.map(\.cell) } }
    var tableRect: CGRect? {
        rowFrames.reduce(nil) { partial, rowFrame in
            partial.map { $0.union(rowFrame.rowRect) } ?? rowFrame.rowRect
        }
    }
    var summary: Summary {
        Summary(layout: self)
    }

    enum CellDisplayMode: String {
        case renderedCell
        case cellSourceReveal
    }

    struct Row: Equatable {
        let key: Int
        let displayRange: NSRange
        let cellCount: Int
        let hasSoftBreak: Bool
        let hasWrappedCell: Bool
    }

    struct Cell: Equatable {
        let column: Int
        let displayRange: NSRange
        let sourceRange: NSRange?
        let content: NSAttributedString
        let displayMode: CellDisplayMode
        let hasSoftBreak: Bool
        let hasWrappedContent: Bool
        let hasOverflow: Bool
        let imageScale: CGFloat
        let horizontalAlignment: NSTextAlignment
        let verticalAlignment: RenderedTableVerticalAlignment
        let runs: [RenderedTableCellRun]
        let lineFragments: [RenderedTableCellLineFragment]

        func withLayoutContent(
            _ nextContent: NSAttributedString,
            runs nextRuns: [RenderedTableCellRun],
            lineFragments nextLineFragments: [RenderedTableCellLineFragment],
            hasSoftBreak nextHasSoftBreak: Bool,
            hasWrappedContent nextHasWrappedContent: Bool,
            hasOverflow nextHasOverflow: Bool,
            imageScale nextImageScale: CGFloat,
            verticalAlignment nextVerticalAlignment: RenderedTableVerticalAlignment? = nil
        ) -> Cell {
            Cell(
                column: column,
                displayRange: displayRange,
                sourceRange: sourceRange,
                content: nextContent,
                displayMode: displayMode,
                hasSoftBreak: nextHasSoftBreak,
                hasWrappedContent: nextHasWrappedContent,
                hasOverflow: nextHasOverflow,
                imageScale: nextImageScale,
                horizontalAlignment: horizontalAlignment,
                verticalAlignment: nextVerticalAlignment ?? verticalAlignment,
                runs: nextRuns,
                lineFragments: nextLineFragments
            )
        }
    }

    struct CellFrame: Equatable {
        let cell: Cell
        let frameRect: CGRect
        let contentRect: CGRect
        let drawRect: CGRect
        let usedContentRect: CGRect
        let hasOverflow: Bool
    }

    struct RowFrame: Equatable {
        let layoutID: String
        let row: Row
        let rowRect: CGRect
        let columnRects: [CGRect]
        let cellFrames: [CellFrame]
    }

    struct Summary: Equatable {
        let layoutID: String
        let rowCount: Int
        let columnCount: Int
        let cellCount: Int
        let softBreakCount: Int
        let wrappedCellCount: Int
        let overflowCellCount: Int
        let imageScaleCount: Int
        let cellSourceRevealCount: Int
        let cellLineFragmentCount: Int

        init(layout: RenderedTableLayout) {
            let cells = layout.cells
            layoutID = layout.layoutID
            rowCount = layout.rowFrames.count
            columnCount = layout.rowFrames.map(\.row.cellCount).max() ?? 0
            cellCount = cells.count
            softBreakCount = cells.filter(\.hasSoftBreak).count
            wrappedCellCount = cells.filter(\.hasWrappedContent).count
            overflowCellCount = cells.filter(\.hasOverflow).count
            imageScaleCount = cells.filter { $0.imageScale < 0.999 }.count
            cellSourceRevealCount = cells.filter { $0.displayMode == .cellSourceReveal }.count
            cellLineFragmentCount = cells.reduce(0) { $0 + max(1, $1.lineFragments.count) }
        }

        var debugFields: String {
            "tableLayoutID=\(layoutID), layoutRowCount=\(rowCount), layoutCellCount=\(cellCount), layoutColumnCount=\(columnCount), softBreakCount=\(softBreakCount), wrappedCellCount=\(wrappedCellCount), overflowCellCount=\(overflowCellCount), imageScaleCount=\(imageScaleCount), cellSourceRevealCount=\(cellSourceRevealCount), cellLineFragmentCount=\(cellLineFragmentCount)"
        }
    }

    static func integerValue(from value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        if let value = value as? NSNumber {
            return value.intValue
        }
        return nil
    }

    static func boolValue(from value: Any?) -> Bool {
        if let value = value as? Bool {
            return value
        }
        if let value = value as? NSNumber {
            return value.boolValue
        }
        return false
    }

    static func rangeValue(from value: Any?) -> NSRange? {
        if let value = value as? NSValue {
            return value.rangeValue
        }
        return nil
    }

    static func rowRanges(
        intersecting displayRange: NSRange,
        in textStorage: NSTextStorage
    ) -> [NSRange] {
        guard displayRange.location != NSNotFound,
              displayRange.length > 0,
              textStorage.length > 0 else {
            return []
        }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clampedRange = NSIntersectionRange(displayRange, fullRange)
        guard clampedRange.length > 0 else { return [] }

        var rowKeys = Set<Int>()
        textStorage.enumerateAttribute(.markdownTableRowKey, in: clampedRange, options: []) { value, _, _ in
            guard let key = integerValue(from: value) else { return }
            rowKeys.insert(key)
        }

        return rowKeys
            .compactMap { rowRange(forKey: $0, in: textStorage) }
            .sorted { $0.location < $1.location }
    }

    static func rows(
        intersecting displayRange: NSRange? = nil,
        in textStorage: NSTextStorage
    ) -> [Row] {
        guard textStorage.length > 0 else { return [] }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let searchRange: NSRange
        if let displayRange {
            searchRange = NSIntersectionRange(displayRange, fullRange)
        } else {
            searchRange = fullRange
        }
        guard searchRange.length > 0 else { return [] }

        var rowKeys = Set<Int>()
        textStorage.enumerateAttribute(.markdownTableRowKey, in: searchRange, options: []) { value, _, _ in
            guard let key = integerValue(from: value) else { return }
            rowKeys.insert(key)
        }

        let rows = rowKeys.compactMap { row(forKey: $0, in: textStorage) }
        var uniqueRows: [String: Row] = [:]
        for row in rows {
            let key = "\(row.displayRange.location):\(row.displayRange.length)"
            if let existing = uniqueRows[key] {
                uniqueRows[key] = Row(
                    key: min(existing.key, row.key),
                    displayRange: row.displayRange,
                    cellCount: max(existing.cellCount, row.cellCount),
                    hasSoftBreak: existing.hasSoftBreak || row.hasSoftBreak,
                    hasWrappedCell: existing.hasWrappedCell || row.hasWrappedCell
                )
            } else {
                uniqueRows[key] = row
            }
        }
        return uniqueRows.values.sorted {
            if $0.displayRange.location == $1.displayRange.location {
                return $0.displayRange.length < $1.displayRange.length
            }
            return $0.displayRange.location < $1.displayRange.location
        }
    }

    static func row(
        forKey rowKey: Int,
        in textStorage: NSTextStorage
    ) -> Row? {
        guard let displayRange = rowRange(forKey: rowKey, in: textStorage) else {
            return nil
        }
        let cells = cells(in: displayRange, textStorage: textStorage)
        let fallbackCount = max(cells.map(\.column).max().map { $0 + 1 } ?? 0, cells.count)
        let cellCount = columnCount(in: displayRange, textStorage: textStorage, fallback: fallbackCount)
        return Row(
            key: rowKey,
            displayRange: displayRange,
            cellCount: cellCount,
            hasSoftBreak: cells.contains(where: \.hasSoftBreak),
            hasWrappedCell: cells.contains(where: \.hasWrappedContent)
        )
    }

    static func rowRange(
        forKey rowKey: Int,
        in textStorage: NSTextStorage
    ) -> NSRange? {
        var rowRange: NSRange?
        let fullRange = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(.markdownTableRowKey, in: fullRange, options: []) { value, attrRange, _ in
            guard integerValue(from: value) == rowKey else { return }
            rowRange = rowRange.map { NSUnionRange($0, attrRange) } ?? attrRange
        }
        guard var expanded = rowRange else { return nil }
        let nsString = textStorage.string as NSString
        if expanded.location < nsString.length {
            expanded = NSUnionRange(
                expanded,
                nsString.paragraphRange(for: NSRange(location: expanded.location, length: 0))
            )
        }
        let endLocation = min(max(expanded.location, NSMaxRange(expanded) - 1), max(0, nsString.length - 1))
        if endLocation < nsString.length {
            expanded = NSUnionRange(
                expanded,
                nsString.paragraphRange(for: NSRange(location: endLocation, length: 0))
            )
        }
        return NSIntersectionRange(expanded, fullRange)
    }

    static func columnCount(
        in rowRange: NSRange,
        textStorage: NSTextStorage,
        fallback: Int
    ) -> Int {
        guard rowRange.location != NSNotFound,
              rowRange.length > 0,
              rowRange.location < textStorage.length else {
            return fallback
        }
        var result = fallback
        textStorage.enumerateAttribute(.markdownRenderedTableColumnCount, in: rowRange, options: []) { value, _, stop in
            guard let count = integerValue(from: value), count > 0 else { return }
            result = count
            stop.pointee = true
        }
        return max(result, fallback)
    }

    static func columnInterval(
        at location: Int,
        textStorage: NSTextStorage
    ) -> CGFloat {
        if location >= 0,
           location < textStorage.length,
           let paragraphStyle = textStorage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle,
           paragraphStyle.defaultTabInterval > 0 {
            return paragraphStyle.defaultTabInterval
        }
        if location >= 0,
           location < textStorage.length,
           let font = textStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont {
            return max(128, ceil(font.pointSize * 10))
        }
        return 128
    }

    static func cellFrameRect(
        rowRect: CGRect,
        rowLocation: Int,
        column: Int,
        columnCount: Int,
        textStorage: NSTextStorage
    ) -> CGRect {
        _ = rowLocation
        _ = textStorage
        return RenderedTableLayoutManager().cellFrameRect(
            rowRect: rowRect,
            column: column,
            columnCount: columnCount
        )
    }

    static func cellRect(
        rowRect: CGRect,
        rowLocation: Int,
        column: Int,
        columnCount: Int,
        textStorage: NSTextStorage
    ) -> CGRect {
        let frameRect = cellFrameRect(
            rowRect: rowRect,
            rowLocation: rowLocation,
            column: column,
            columnCount: columnCount,
            textStorage: textStorage
        )
        return cellContentRect(in: frameRect)
    }

    static func cellContentRect(in frameRect: CGRect) -> CGRect {
        RenderedTableLayoutManager().contentRect(in: frameRect)
    }

    static func cellFrames(
        in rowRange: NSRange,
        rowRect: CGRect,
        textStorage: NSTextStorage
    ) -> [CellFrame] {
        RenderedTableLayoutManager().cellFrames(in: rowRange, rowRect: rowRect, textStorage: textStorage)
    }

    static func rowFrames(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> [RowFrame] {
        RenderedTableLayoutManager().rowFrames(
            intersecting: displayRange,
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    static func layout(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> RenderedTableLayout? {
        RenderedTableLayoutManager().layout(
            intersecting: displayRange,
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    static func layouts(
        intersecting displayRange: NSRange? = nil,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> [RenderedTableLayout] {
        RenderedTableLayoutManager().layouts(
            intersecting: displayRange,
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    static func layout(
        containing rowFrame: RowFrame,
        among rowFrames: [RowFrame]
    ) -> RenderedTableLayout {
        RenderedTableLayoutManager().layout(
            containing: rowFrame,
            among: rowFrames
        )
    }

    static func tableRect(
        intersecting displayRange: NSRange,
        textView: NSTextView,
        layoutBridge: LayoutBridge?
    ) -> CGRect? {
        RenderedTableLayoutManager().tableRect(
            intersecting: displayRange,
            textView: textView,
            layoutBridge: layoutBridge
        )
    }

    static func cellFrame(
        at point: CGPoint,
        in rowRange: NSRange,
        rowRect: CGRect,
        textStorage: NSTextStorage
    ) -> CellFrame? {
        cellFrames(in: rowRange, rowRect: rowRect, textStorage: textStorage)
            .first { $0.frameRect.contains(point) }
    }

    static func characterOffset(
        in cellFrame: CellFrame,
        at point: CGPoint
    ) -> Int {
        let content = cellFrame.cell.content
        guard content.length > 0,
              cellFrame.drawRect.width.isFinite,
              cellFrame.drawRect.height.isFinite,
              cellFrame.drawRect.width > 0,
              cellFrame.drawRect.height > 0 else {
            return 0
        }
        let fragments = cellFrame.cell.lineFragments
        guard let firstFragment = fragments.first,
              let lastFragment = fragments.last else {
            return 0
        }
        let localPoint = CGPoint(
            x: min(max(0, point.x - cellFrame.drawRect.minX), max(1, cellFrame.drawRect.width)),
            y: point.y - cellFrame.drawRect.minY
        )
        if localPoint.y <= firstFragment.lineRect.minY {
            return firstFragment.characterRange.location
        }
        if localPoint.y >= lastFragment.lineRect.maxY {
            return content.length
        }
        let fragment = fragments.first {
            localPoint.y >= $0.lineRect.minY && localPoint.y <= $0.lineRect.maxY
        } ?? fragments.min {
            abs(localPoint.y - $0.lineRect.midY) < abs(localPoint.y - $1.lineRect.midY)
        }
        return min(max(0, fragment?.nearestCharacterOffset(forLocalX: localPoint.x) ?? 0), content.length)
    }

    static func caretRect(
        forContentOffset contentOffset: Int,
        in cellFrame: CellFrame
    ) -> CGRect? {
        let content = cellFrame.cell.content
        guard cellFrame.drawRect.width.isFinite,
              cellFrame.drawRect.height.isFinite,
              cellFrame.drawRect.width > 0,
              cellFrame.drawRect.height > 0 else {
            return nil
        }
        guard content.length > 0 else {
            return CGRect(
                x: cellFrame.drawRect.minX,
                y: cellFrame.drawRect.minY,
                width: 1,
                height: max(1, cellFrame.drawRect.height)
            )
        }
        guard !cellFrame.cell.lineFragments.isEmpty else { return nil }
        let clampedOffset = min(max(0, contentOffset), content.length)
        let lineFragment = cellFrame.cell.lineFragments.reversed().first {
            clampedOffset >= $0.characterRange.location && clampedOffset <= $0.maxCharacterLocation
        } ?? cellFrame.cell.lineFragments.last
        guard let lineFragment else { return nil }
        let localX = lineFragment.localX(forCharacterOffset: clampedOffset)
        return CGRect(
            x: cellFrame.drawRect.minX + min(max(0, localX), max(1, cellFrame.drawRect.width)),
            y: cellFrame.drawRect.minY + max(0, lineFragment.lineRect.minY),
            width: 1,
            height: max(1, lineFragment.lineRect.height)
        )
    }

    static func displayOffset(
        forContentOffset contentOffset: Int,
        in cell: Cell
    ) -> Int {
        let clampedOffset = min(max(0, contentOffset), cell.content.length)
        guard cell.displayMode == .renderedCell,
              clampedOffset > 0 else {
            return min(clampedOffset, cell.displayRange.length)
        }
        let prefix = (cell.content.string as NSString).substring(with: NSRange(location: 0, length: clampedOffset))
        let nonDisplayBreakCount = prefix.unicodeScalars.reduce(0) { count, scalar in
            count + (CharacterSet.newlines.contains(scalar) ? 1 : 0)
        }
        return min(max(0, clampedOffset - nonDisplayBreakCount), cell.displayRange.length)
    }

    static func sourceLocation(
        forContentOffset contentOffset: Int,
        in cell: Cell,
        sourceText: String
    ) -> Int? {
        guard let sourceRange = cell.sourceRange,
              sourceRange.location != NSNotFound else {
            return nil
        }
        let nsSource = sourceText as NSString
        let fullRange = NSRange(location: 0, length: nsSource.length)
        let clampedSourceRange = NSIntersectionRange(sourceRange, fullRange)
        guard clampedSourceRange.location == sourceRange.location,
              clampedSourceRange.length == sourceRange.length else {
            return nil
        }

        let clampedContentOffset = min(max(0, contentOffset), cell.content.length)
        if cell.displayMode == .cellSourceReveal {
            return sourceRange.location + min(clampedContentOffset, sourceRange.length)
        }

        let sourceFragment = nsSource.substring(with: sourceRange) as NSString
        let renderedContent = cell.content.string as NSString
        let mappedOffset = sourceOffset(
            forRenderedContentOffset: clampedContentOffset,
            sourceFragment: sourceFragment,
            renderedContent: renderedContent
        )
        return sourceRange.location + min(max(0, mappedOffset), sourceRange.length)
    }

    static func contentOffset(
        forSourceLocation sourceLocation: Int,
        in cell: Cell,
        sourceText: String
    ) -> Int? {
        guard let sourceRange = cell.sourceRange,
              sourceRange.location != NSNotFound else {
            return nil
        }
        let nsSource = sourceText as NSString
        let fullRange = NSRange(location: 0, length: nsSource.length)
        let clampedSourceRange = NSIntersectionRange(sourceRange, fullRange)
        guard clampedSourceRange.location == sourceRange.location,
              clampedSourceRange.length == sourceRange.length else {
            return nil
        }

        let sourceOffset = min(
            max(0, sourceLocation - sourceRange.location),
            sourceRange.length
        )
        if cell.displayMode == .cellSourceReveal {
            return min(sourceOffset, cell.content.length)
        }

        let sourceFragment = nsSource.substring(with: sourceRange) as NSString
        let renderedContent = cell.content.string as NSString
        return renderedContentOffset(
            forSourceOffset: sourceOffset,
            sourceFragment: sourceFragment,
            renderedContent: renderedContent
        )
    }

    private static func sourceOffset(
        forRenderedContentOffset targetOffset: Int,
        sourceFragment: NSString,
        renderedContent: NSString
    ) -> Int {
        let target = min(max(0, targetOffset), renderedContent.length)
        guard target > 0 else { return 0 }

        var sourceIndex = 0
        var contentIndex = 0
        var lastMappedSourceIndex = 0

        while sourceIndex < sourceFragment.length, contentIndex < target {
            if let breakLength = htmlBreakLength(at: sourceIndex, in: sourceFragment) {
                if contentIndex < renderedContent.length,
                   isNewline(at: contentIndex, in: renderedContent) {
                    sourceIndex += breakLength
                    contentIndex += composedCharacterLength(at: contentIndex, in: renderedContent)
                    lastMappedSourceIndex = sourceIndex
                    continue
                }
                sourceIndex += breakLength
                lastMappedSourceIndex = sourceIndex
                continue
            }

            let sourceCharacterRange = sourceFragment.rangeOfComposedCharacterSequence(at: sourceIndex)
            if contentIndex < renderedContent.length {
                let contentCharacterRange = renderedContent.rangeOfComposedCharacterSequence(at: contentIndex)
                if sourceFragment.substring(with: sourceCharacterRange) == renderedContent.substring(with: contentCharacterRange) {
                    sourceIndex = NSMaxRange(sourceCharacterRange)
                    contentIndex = NSMaxRange(contentCharacterRange)
                    lastMappedSourceIndex = sourceIndex
                    continue
                }
            }

            sourceIndex = NSMaxRange(sourceCharacterRange)
            lastMappedSourceIndex = sourceIndex
        }

        guard contentIndex >= target else {
            return min(sourceFragment.length, max(lastMappedSourceIndex, target))
        }
        return min(sourceIndex, sourceFragment.length)
    }

    private static func renderedContentOffset(
        forSourceOffset targetOffset: Int,
        sourceFragment: NSString,
        renderedContent: NSString
    ) -> Int {
        let target = min(max(0, targetOffset), sourceFragment.length)
        guard target > 0 else { return 0 }

        var sourceIndex = 0
        var contentIndex = 0
        var lastMappedContentIndex = 0

        while sourceIndex < sourceFragment.length, sourceIndex < target {
            if let breakLength = htmlBreakLength(at: sourceIndex, in: sourceFragment) {
                let breakEnd = min(sourceFragment.length, sourceIndex + breakLength)
                if contentIndex < renderedContent.length,
                   isNewline(at: contentIndex, in: renderedContent) {
                    if target <= breakEnd {
                        return min(renderedContent.length, contentIndex + composedCharacterLength(at: contentIndex, in: renderedContent))
                    }
                    sourceIndex = breakEnd
                    contentIndex += composedCharacterLength(at: contentIndex, in: renderedContent)
                    lastMappedContentIndex = contentIndex
                    continue
                }
                sourceIndex = breakEnd
                lastMappedContentIndex = contentIndex
                continue
            }

            let sourceCharacterRange = sourceFragment.rangeOfComposedCharacterSequence(at: sourceIndex)
            if contentIndex < renderedContent.length {
                let contentCharacterRange = renderedContent.rangeOfComposedCharacterSequence(at: contentIndex)
                if sourceFragment.substring(with: sourceCharacterRange) == renderedContent.substring(with: contentCharacterRange) {
                    sourceIndex = NSMaxRange(sourceCharacterRange)
                    contentIndex = NSMaxRange(contentCharacterRange)
                    lastMappedContentIndex = contentIndex
                    continue
                }
            }

            sourceIndex = NSMaxRange(sourceCharacterRange)
            lastMappedContentIndex = contentIndex
        }

        guard sourceIndex >= target else {
            return min(renderedContent.length, max(lastMappedContentIndex, target))
        }
        return min(contentIndex, renderedContent.length)
    }

    private static func htmlBreakLength(at location: Int, in source: NSString) -> Int? {
        guard location >= 0,
              location < source.length,
              source.substring(with: NSRange(location: location, length: 1)) == "<" else {
            return nil
        }
        let searchEnd = min(source.length, location + 16)
        var cursor = location + 1
        while cursor < searchEnd {
            if source.substring(with: NSRange(location: cursor, length: 1)) == ">" {
                let bodyRange = NSRange(location: location + 1, length: max(0, cursor - location - 1))
                let body = source.substring(with: bodyRange)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let normalizedBody = String(body.filter { !$0.isWhitespace })
                if normalizedBody == "br" || normalizedBody == "br/" {
                    return cursor - location + 1
                }
                return nil
            }
            cursor += 1
        }
        return nil
    }

    private static func isNewline(at location: Int, in string: NSString) -> Bool {
        guard location >= 0, location < string.length else { return false }
        let range = string.rangeOfComposedCharacterSequence(at: location)
        return string.substring(with: range).rangeOfCharacter(from: .newlines) != nil
    }

    private static func composedCharacterLength(at location: Int, in string: NSString) -> Int {
        guard location >= 0, location < string.length else { return 0 }
        return string.rangeOfComposedCharacterSequence(at: location).length
    }

    static func separatorXPositions(
        in rowRange: NSRange,
        rowRect: CGRect,
        textStorage: NSTextStorage
    ) -> [CGFloat] {
        RenderedTableLayoutManager().separatorXPositions(
            in: rowRange,
            rowRect: rowRect,
            textStorage: textStorage
        )
    }

    static func cells(
        in rowRange: NSRange,
        textStorage: NSTextStorage
    ) -> [Cell] {
        guard rowRange.location != NSNotFound,
              rowRange.length > 0,
              textStorage.length > 0 else {
            return []
        }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clampedRange = NSIntersectionRange(rowRange, fullRange)
        guard clampedRange.length > 0 else { return [] }

        var cells: [Cell] = []
        textStorage.enumerateAttribute(.markdownRenderedTableCellContent, in: clampedRange, options: []) { value, attrRange, _ in
            guard let content = value as? NSAttributedString,
                  attrRange.location != NSNotFound,
                  attrRange.length > 0 else {
                return
            }
            let intersection = NSIntersectionRange(attrRange, fullRange)
            guard intersection.length > 0,
                  intersection.location < textStorage.length else {
                return
            }
            let column = integerValue(from: textStorage.attribute(
                .markdownTableCellColumn,
                at: intersection.location,
                effectiveRange: nil
            )) ?? cells.count
            let sourceRange = rangeValue(from: textStorage.attribute(
                .markdownRenderedTableCellSourceRange,
                at: intersection.location,
                effectiveRange: nil
            ))
            let rawMode = textStorage.attribute(
                .markdownRenderedTableCellDisplayMode,
                at: intersection.location,
                effectiveRange: nil
            ) as? String
            let mode = rawMode.flatMap(CellDisplayMode.init(rawValue:)) ?? .renderedCell
            let hasSoftBreak = boolValue(from: textStorage.attribute(
                .markdownRenderedTableCellHasSoftBreak,
                at: intersection.location,
                effectiveRange: nil
            ))
            let hasWrappedContent = boolValue(from: textStorage.attribute(
                .markdownRenderedTableCellHasWrappedContent,
                at: intersection.location,
                effectiveRange: nil
            ))
            let hasOverflow = boolValue(from: textStorage.attribute(
                .markdownRenderedTableCellOverflow,
                at: intersection.location,
                effectiveRange: nil
            ))
            let imageScale = (textStorage.attribute(
                .markdownRenderedTableCellImageScale,
                at: intersection.location,
                effectiveRange: nil
            ) as? NSNumber)?.doubleValue ?? 1
            let rawAlignment = textStorage.attribute(
                .markdownTableCellAlignment,
                at: intersection.location,
                effectiveRange: nil
            ) as? String
            let horizontalAlignment = rawAlignment
                .flatMap(MarkdownTableAlignment.init(rawValue:))
                .map(textAlignment(for:))
                ?? .left
            let rawVertical = textStorage.attribute(
                .markdownRenderedTableCellVerticalAlignment,
                at: intersection.location,
                effectiveRange: nil
            ) as? String
            let verticalAlignment = rawVertical
                .flatMap(RenderedTableVerticalAlignment.init(rawValue:))
                ?? .top
            let unconstrainedLayout = RenderedTableCellLayoutEngine.layout(
                content: content,
                constrainedTo: CGFloat.greatestFiniteMagnitude
            )
            cells.append(Cell(
                column: column,
                displayRange: intersection,
                sourceRange: sourceRange,
                content: content,
                displayMode: mode,
                hasSoftBreak: hasSoftBreak,
                hasWrappedContent: hasWrappedContent,
                hasOverflow: hasOverflow,
                imageScale: CGFloat(imageScale),
                horizontalAlignment: horizontalAlignment,
                verticalAlignment: verticalAlignment,
                runs: unconstrainedLayout.runs,
                lineFragments: unconstrainedLayout.lineFragments
            ))
        }

        return cells.sorted {
            if $0.column != $1.column {
                return $0.column < $1.column
            }
            return $0.displayRange.location < $1.displayRange.location
        }
    }

    private static func textAlignment(for tableAlignment: MarkdownTableAlignment) -> NSTextAlignment {
        switch tableAlignment {
        case .right:
            return .right
        case .center:
            return .center
        case .none, .left:
            return .left
        }
    }
}
