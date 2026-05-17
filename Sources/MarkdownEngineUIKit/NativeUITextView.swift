#if canImport(UIKit)
import UIKit
import MarkdownEngineCore
import OSLog

private let markdownEditorUIKitLogger = Logger(
    subsystem: "MarkdownEngineUIKit",
    category: "EditorState"
)

public final class NativeUITextView: UITextView {
    static let caretCenteringDebugNotification = Notification.Name("MarkdownEngineCaretCenteringDebug")
    static let editorDebugNotification = Notification.Name("MarkdownEngineEditorDebug")

    public var markdownConfiguration: MarkdownEditorConfiguration = .default
    public var baseMarkdownFont: UIFont = .preferredFont(forTextStyle: .body)
    public var isRestylingMarkdown = false
    public var performMarkdownBacktab: (() -> Void)?
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var onColorAppearanceChange: (() -> Void)?
    public var centersSelectionAfterEdit = true
    private var managedCaretCenteringBottomInset: CGFloat = 0

    public override var keyCommands: [UIKeyCommand]? {
        var commands = super.keyCommands ?? []
        commands.append(UIKeyCommand(
            input: "\t",
            modifierFlags: [.shift],
            action: #selector(handleMarkdownBacktabCommand(_:))
        ))
        return commands
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        updateCaretCenteringBottomInset()
    }

    @objc private func handleMarkdownBacktabCommand(_ command: UIKeyCommand) {
        performMarkdownBacktab?()
    }

    public override func draw(_ rect: CGRect) {
        drawCodeBlockBackgrounds(in: rect)
        drawTableBackgrounds(in: rect)
        super.draw(rect)
        drawHorizontalRules(in: rect)
        drawBlockQuoteBars(in: rect)
        drawTableBorders(in: rect)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard let previousTraitCollection,
              previousTraitCollection.hasDifferentColorAppearance(comparedTo: traitCollection) else {
            return
        }
        onColorAppearanceChange?()
    }

    public override func paste(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }

        let pasteboard = UIPasteboard.general
        if let imageEmbed = onPasteImage?(pasteboard),
           let edit = MarkdownPasteRules.blockEmbedEdit(
            embed: imageEmbed,
            in: text ?? "",
            selectedRange: selectedRange
           ) {
            applyPasteEdit(edit)
            return
        }

        if let pasted = pasteboard.string {
            let sanitized = MarkdownPasteRules.sanitizedText(pasted)
            if !sanitized.isEmpty {
                applyPasteEdit(MarkdownTextEdit(
                    range: selectedRange,
                    replacement: sanitized,
                    selectedRange: NSRange(location: selectedRange.location + (sanitized as NSString).length, length: 0)
                ))
                return
            }
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            let sanitized = MarkdownPasteRules.sanitizedText(fileText)
            if !sanitized.isEmpty {
                applyPasteEdit(MarkdownTextEdit(
                    range: selectedRange,
                    replacement: sanitized,
                    selectedRange: NSRange(location: selectedRange.location + (sanitized as NSString).length, length: 0)
                ))
                return
            }
        }

        super.paste(sender)
    }

    private func applyPasteEdit(_ edit: MarkdownTextEdit) {
        let shouldChange = delegate?.textView?(
            self,
            shouldChangeTextIn: edit.range,
            replacementText: edit.replacement
        ) ?? true
        guard shouldChange else { return }

        textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
        selectedRange = edit.selectedRange
        delegate?.textViewDidChange?(self)
    }

    private func textFromPastedFileURL(pasteboard: UIPasteboard) -> String? {
        var candidates: [URL] = []
        if let url = pasteboard.url {
            candidates.append(url)
        }
        candidates.append(contentsOf: pasteboard.urls ?? [])

        for url in candidates where url.isFileURL {
            guard MarkdownPasteRules.pastableTextExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
            if let text = try? String(contentsOf: url) { return text }
        }
        return nil
    }

    public func restyleMarkdown(
        activeTokenIndices: Set<Int> = [],
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        displayState: MarkdownDisplayState? = nil,
        parsedDocument: MarkdownParsedDocument? = nil,
        sourceScopedRanges: [NSRange]? = nil
    ) {
        isRestylingMarkdown = true
        defer { isRestylingMarkdown = false }

        let text = displayState?.display ?? self.text ?? ""
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let codeFontSize = round(baseMarkdownFont.pointSize * markdownConfiguration.core.codeBlock.fontSizeScale)
        let codeFont = UIFont.monospacedSystemFont(ofSize: codeFontSize, weight: .regular)
        let baseParagraph = NSMutableParagraphStyle()
        baseParagraph.minimumLineHeight = ceil(baseMarkdownFont.lineHeight) + markdownConfiguration.core.paragraph.lineHeightExtraSpacing
        baseParagraph.maximumLineHeight = ceil(baseMarkdownFont.lineHeight) + markdownConfiguration.core.paragraph.lineHeightExtraSpacing
        baseParagraph.paragraphSpacing = ceil(baseMarkdownFont.lineHeight * markdownConfiguration.core.paragraph.spacingFactor)

        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: baseMarkdownFont,
            .foregroundColor: markdownConfiguration.theme.bodyText,
            .paragraphStyle: baseParagraph
        ])

        let sourceText = displayState?.storage ?? text
        let document = parsedDocument ?? MarkdownParsedDocument.parse(sourceText)
        let plans: [StyledRangePlan]
        if let displayState, displayState.mode == .wysiwyg {
            plans = MarkdownStylePlanner.makePlan(
                displayState: displayState,
                document: document,
                activeTokenIndices: activeTokenIndices,
                scopedRanges: sourceScopedRanges,
                configuration: markdownConfiguration.core,
                wikiLinkResolver: markdownConfiguration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
            )
        } else {
            plans = MarkdownStylePlanner.makePlan(
                document: document,
                activeTokenIndices: activeTokenIndices,
                scopedRanges: sourceScopedRanges,
                configuration: markdownConfiguration.core,
                wikiLinkResolver: markdownConfiguration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
            )
        }
        MarkdownStyleApplierUIKit.apply(
            plans: plans,
            to: attributed,
            baseFont: baseMarkdownFont,
            codeFont: codeFont,
            configuration: markdownConfiguration,
            tableLayoutWidth: textContainer.size.width
        )

        let selectedRange = self.selectedRange
        textStorage.beginEditing()
        textStorage.setAttributedString(attributed)
        textStorage.endEditing()
        let safeSelection: NSRange
        if selectedRange.location <= fullRange.length,
           selectedRange.location + selectedRange.length <= fullRange.length {
            safeSelection = selectedRange
        } else {
            safeSelection = NSRange(location: min(selectedRange.location, fullRange.length), length: 0)
        }
        self.selectedRange = safeSelection
        typingAttributes = [
            .font: baseMarkdownFont,
            .foregroundColor: markdownConfiguration.theme.bodyText,
            .paragraphStyle: baseParagraph
        ]
        setNeedsDisplay()
    }

    private func drawBlockQuoteBars(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        layoutManager.ensureLayout(for: textContainer)
        let visibleRect = rect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard glyphRange.length > 0 else { return }
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard characterRange.length > 0 else { return }

        for run in blockQuoteBarRuns(in: characterRange) {
            let visibleCharacterRange = NSIntersectionRange(characterRange, run.range)
            guard visibleCharacterRange.length > 0 else { continue }
            drawBlockQuoteBar(
                depth: run.depth,
                characterRange: visibleCharacterRange,
                dirtyRect: rect
            )
        }
    }

    private func blockQuoteBarRuns(in characterRange: NSRange) -> [MarkdownBlockQuoteBarRun] {
        var runs: [MarkdownBlockQuoteRun] = []
        textStorage.enumerateAttribute(.blockQuoteLevel, in: characterRange, options: []) { value, attrRange, _ in
            guard let level = blockQuoteLevel(from: value), level > 0 else { return }
            let intersection = NSIntersectionRange(characterRange, attrRange)
            guard intersection.length > 0 else { return }
            runs.append(MarkdownBlockQuoteRun(range: intersection, level: level))
        }
        return MarkdownBlockQuoteRunMerging.visualBarRuns(from: runs, in: textStorage.string)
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

    private func drawBlockQuoteBar(depth: Int, characterRange: NSRange, dirtyRect: CGRect) {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return }

        let color = (textStorage.attribute(.blockQuoteBarColor, at: characterRange.location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.mutedText
        let indentPerLevel = markdownConfiguration.core.blockQuote.indentPerLevel
        let barWidth = max(2, min(4, floor(indentPerLevel * 0.16)))
        let horizontalInset = max(4, floor((indentPerLevel - barWidth) * 0.25))
        let scale = window?.screen.scale ?? UIScreen.main.scale

        func snap(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        let originX = textContainerInset.left + textContainer.lineFragmentPadding
        let originY = textContainerInset.top
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { [weak self] _, usedRect, _, lineGlyphRange, _ in
            guard self != nil,
                  NSIntersectionRange(glyphRange, lineGlyphRange).length > 0 else { return }

            let y = floor((originY + usedRect.minY) * scale) / scale
            let lineMaxY = ceil((originY + usedRect.maxY) * scale) / scale
            guard lineMaxY > y else { return }
            minY = min(minY, y)
            maxY = max(maxY, lineMaxY)
        }

        guard minY.isFinite, maxY.isFinite, maxY > minY else { return }

        let x = snap(originX + horizontalInset + (CGFloat(max(depth, 1) - 1) * indentPerLevel))
        let barRect = CGRect(
            x: x,
            y: minY,
            width: snap(barWidth),
            height: maxY - minY
        )
        guard barRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { return }

        color.withAlphaComponent(0.65).setFill()
        UIBezierPath(
            roundedRect: barRect,
            cornerRadius: barWidth / 2
        ).fill()
    }

    private func drawTableBackgrounds(in rect: CGRect) {
        drawTableRows(in: rect, drawsBackgrounds: true)
    }

    private func drawTableBorders(in rect: CGRect) {
        drawTableRows(in: rect, drawsBackgrounds: false)
    }

    private func drawTableRows(in dirtyRect: CGRect, drawsBackgrounds: Bool) {
        guard textStorage.length > 0 else { return }

        layoutManager.ensureLayout(for: textContainer)
        let visibleRect = dirtyRect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard visibleGlyphRange.length > 0 else { return }
        let visibleCharacterRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
        guard visibleCharacterRange.length > 0 else { return }

        var drawnLineStarts = Set<Int>()
        textStorage.enumerateAttribute(.markdownTable, in: visibleCharacterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let tableRange = NSIntersectionRange(visibleCharacterRange, attrRange)
            guard tableRange.length > 0 else { return }
            let tableGlyphRange = layoutManager.glyphRange(forCharacterRange: tableRange, actualCharacterRange: nil)
            guard tableGlyphRange.length > 0 else { return }

            layoutManager.enumerateLineFragments(forGlyphRange: tableGlyphRange) { _, usedRect, _, lineGlyphRange, _ in
                guard NSIntersectionRange(tableGlyphRange, lineGlyphRange).length > 0,
                      !drawnLineStarts.contains(lineGlyphRange.location) else {
                    return
                }
                drawnLineStarts.insert(lineGlyphRange.location)

                let lineCharacterRange = self.layoutManager.characterRange(forGlyphRange: lineGlyphRange, actualGlyphRange: nil)
                let rowRect = self.tableRowRect(forUsedRect: usedRect)
                guard rowRect.width > 1, rowRect.height > 1,
                      rowRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else {
                    return
                }
                let borderColor = self.tableBorderColor(at: lineCharacterRange.location)

                if drawsBackgrounds {
                    guard self.tableRangeContainsHeader(lineCharacterRange) else { return }
                    borderColor.withAlphaComponent(0.10).setFill()
                    UIBezierPath(rect: rowRect).fill()
                } else {
                    borderColor.setStroke()
                    let path = UIBezierPath(rect: rowRect)
                    path.lineWidth = self.tableStrokeWidth()
                    path.stroke()

                    for x in self.tableSeparatorXPositions(in: lineCharacterRange, rowRect: rowRect) {
                        let separator = UIBezierPath()
                        separator.move(to: CGPoint(x: x, y: rowRect.minY))
                        separator.addLine(to: CGPoint(x: x, y: rowRect.maxY))
                        separator.lineWidth = self.tableStrokeWidth()
                        separator.stroke()
                    }
                }
            }
        }
    }

    private func tableRowRect(forUsedRect usedRect: CGRect) -> CGRect {
        let x = textContainerInset.left + usedRect.minX - 6
        let containerRight = textContainerInset.left + textContainer.size.width
        return CGRect(
            x: x,
            y: textContainerInset.top + usedRect.minY + 1,
            width: max(containerRight - x, usedRect.width + 12, 72),
            height: max(usedRect.height - 2, 12)
        ).integral
    }

    private func tableSeparatorXPositions(in characterRange: NSRange, rowRect: CGRect) -> [CGFloat] {
        let nsString = textStorage.string as NSString
        guard NSMaxRange(characterRange) <= nsString.length else { return [] }
        var positions: [CGFloat] = []
        var tabOrdinal = 0
        let tabInterval = tableTabInterval(at: characterRange.location)

        for offset in 0..<characterRange.length {
            let location = characterRange.location + offset
            guard nsString.character(at: location) == 9 else { continue }

            if tabOrdinal > 0 {
                positions.append(rowRect.minX + CGFloat(tabOrdinal) * tabInterval)
            }
            tabOrdinal += 1
        }

        return positions
    }

    private func tableTabInterval(at location: Int) -> CGFloat {
        if let paragraphStyle = textStorage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle,
           paragraphStyle.defaultTabInterval > 0 {
            return paragraphStyle.defaultTabInterval
        }
        if let font = textStorage.attribute(.font, at: location, effectiveRange: nil) as? UIFont {
            return max(128, ceil(font.pointSize * 10))
        }
        return 128
    }

    private func tableRangeContainsHeader(_ range: NSRange) -> Bool {
        var found = false
        textStorage.enumerateAttribute(.markdownTableHeader, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func tableBorderColor(at location: Int) -> UIColor {
        (textStorage.attribute(.markdownTableBorderColor, at: location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.mutedText.withAlphaComponent(0.32)
    }

    private func tableStrokeWidth() -> CGFloat {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        return max(1.0 / scale, 0.5)
    }

    private func drawCodeBlockBackgrounds(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        layoutManager.ensureLayout(for: textContainer)
        let visibleRect = rect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard glyphRange.length > 0 else { return }
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard characterRange.length > 0 else { return }

        var drawnLineStarts = Set<Int>()
        textStorage.enumerateAttribute(.markdownCodeBlock, in: characterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let visibleCharacterRange = NSIntersectionRange(characterRange, attrRange)
            guard visibleCharacterRange.length > 0 else { return }
            let codeGlyphRange = layoutManager.glyphRange(
                forCharacterRange: visibleCharacterRange,
                actualCharacterRange: nil
            )
            guard codeGlyphRange.length > 0 else { return }
            let color = (textStorage.attribute(.backgroundColor, at: visibleCharacterRange.location, effectiveRange: nil) as? UIColor)
                ?? markdownConfiguration.theme.codeBlockBackground

            layoutManager.enumerateLineFragments(forGlyphRange: codeGlyphRange) { _, usedRect, _, lineGlyphRange, _ in
                guard NSIntersectionRange(codeGlyphRange, lineGlyphRange).length > 0,
                      !drawnLineStarts.contains(lineGlyphRange.location) else {
                    return
                }
                drawnLineStarts.insert(lineGlyphRange.location)
                let rowRect = CGRect(
                    x: self.textContainerInset.left,
                    y: self.textContainerInset.top + usedRect.minY,
                    width: self.textContainer.size.width,
                    height: max(usedRect.height, ceil(self.baseMarkdownFont.lineHeight))
                ).integral
                guard rowRect.intersects(rect.insetBy(dx: -8, dy: -4)) else { return }
                color.setFill()
                UIBezierPath(rect: rowRect).fill()
            }
        }
    }

    private func drawHorizontalRules(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        layoutManager.ensureLayout(for: textContainer)
        let visibleRect = rect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard glyphRange.length > 0 else { return }
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard characterRange.length > 0 else { return }

        textStorage.enumerateAttribute(.horizontalRule, in: characterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let visibleCharacterRange = NSIntersectionRange(characterRange, attrRange)
            guard visibleCharacterRange.length > 0 else { return }
            drawHorizontalRule(characterRange: visibleCharacterRange, dirtyRect: rect)
        }
    }

    private func drawHorizontalRule(characterRange: NSRange, dirtyRect: CGRect) {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return }

        let color = (textStorage.attribute(.horizontalRuleColor, at: characterRange.location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.mutedText
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let lineHeight = max(1.0 / scale, 1.0)
        let x = textContainerInset.left + textContainer.lineFragmentPadding
        let width = max(0, bounds.width - textContainerInset.left - textContainerInset.right - (textContainer.lineFragmentPadding * 2))
        guard width > 0 else { return }

        color.withAlphaComponent(0.65).setFill()
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, lineGlyphRange, _ in
            guard NSIntersectionRange(glyphRange, lineGlyphRange).length > 0 else { return }
            let y = ((self.textContainerInset.top + usedRect.midY - (lineHeight / 2)) * scale)
                .rounded(.toNearestOrAwayFromZero) / scale
            let lineRect = CGRect(x: x, y: y, width: width, height: lineHeight)
            guard lineRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { return }
            UIBezierPath(roundedRect: lineRect, cornerRadius: lineHeight / 2).fill()
        }
    }

    func scheduleRevealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.revealSelectionInVisibleRect(policy: policy, reason: reason)
        }
    }

    func scheduleMinimalRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: markdownConfiguration.core.caretReveal.minimalPolicy,
            reason: reason
        )
    }

    func scheduleJumpRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: markdownConfiguration.core.caretReveal.centerIfFarAwayPolicy,
            reason: reason
        )
    }

    func scheduleCenterSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        revealCharacterRangeInVisibleRect(selectedRange, policy: policy, reason: reason)
    }

    @discardableResult
    func centerSelectionInVisibleRect(reason: String) -> Bool {
        revealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealCharacterRangeInVisibleRect(
        _ range: NSRange,
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        guard centersSelectionAfterEdit,
              bounds.height > 0,
              textContainer.size.height > 0 else {
            markdownEditorUIKitLogger.debug("Caret reveal skipped. reason=\(reason, privacy: .public)")
            return false
        }

        updateCaretCenteringBottomInset()
        layoutIfNeeded()
        layoutManager.ensureLayout(for: textContainer)

        let documentLength = ((text ?? "") as NSString).length
        let selection = clampedRange(range, documentLength: documentLength)
        let queryRange = revealQueryRange(for: selection, documentLength: documentLength)

        var caretRect = CGRect(
            x: textContainerInset.left,
            y: textContainerInset.top,
            width: 1,
            height: baseMarkdownFont.lineHeight
        )
        if queryRange.length > 0 {
            let glyphRange = layoutManager.glyphRange(
                forCharacterRange: queryRange,
                actualCharacterRange: nil
            )
            if glyphRange.length > 0 {
                caretRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                caretRect.origin.x += textContainerInset.left
                caretRect.origin.y += textContainerInset.top
            }
        }
        if caretRect.height <= 0 || !caretRect.height.isFinite {
            caretRect.size.height = baseMarkdownFont.lineHeight
        }

        let visibleHeight = bounds.height
        let minY = -adjustedContentInset.top
        let maxY = max(minY, contentSize.height + adjustedContentInset.bottom - visibleHeight)
        let currentY = contentOffset.y
        guard let targetY = revealTargetY(
            for: policy,
            caretRect: caretRect,
            currentY: currentY,
            visibleHeight: visibleHeight,
            lineHeight: baseMarkdownFont.lineHeight
        ) else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentY,
                visibleHeight: visibleHeight
            )
            markdownEditorUIKitLogger.debug(
                "Caret reveal already satisfied. reason=\(reason, privacy: .public), policy=\(self.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
            )
            return false
        }

        let clampedY = min(max(targetY, minY), maxY)
        guard abs(clampedY - currentY) > 0.5 else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentY,
                visibleHeight: visibleHeight
            )
            markdownEditorUIKitLogger.debug(
                "Caret reveal target already reached. reason=\(reason, privacy: .public), policy=\(self.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentY, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
            )
            return false
        }

        setContentOffset(CGPoint(x: contentOffset.x, y: clampedY), animated: false)
        publishCaretCenteringDebug(
            reason: reason,
            policy: policy,
            selection: selection,
            caretMidY: caretRect.midY,
            scrollY: contentOffset.y,
            visibleHeight: visibleHeight
        )
        markdownEditorUIKitLogger.debug(
            "Caret revealed. reason=\(reason, privacy: .public), policy=\(self.debugName(for: policy), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), caretMidY=\(caretRect.midY, privacy: .public), fromY=\(currentY, privacy: .public), targetY=\(clampedY, privacy: .public), finalY=\(self.contentOffset.y, privacy: .public), visibleHeight=\(visibleHeight, privacy: .public)"
        )
        return true
    }

    private func clampedRange(_ range: NSRange, documentLength: Int) -> NSRange {
        guard range.location != NSNotFound else {
            return NSRange(location: 0, length: 0)
        }
        let location = min(max(range.location, 0), documentLength)
        let length = min(max(range.length, 0), max(0, documentLength - location))
        return NSRange(location: location, length: length)
    }

    private func revealQueryRange(for range: NSRange, documentLength: Int) -> NSRange {
        guard documentLength > 0 else {
            return NSRange(location: 0, length: 0)
        }
        if range.length > 0 {
            return range
        }
        let caretLocation = min(max(range.location, 0), documentLength)
        let queryLocation = caretLocation < documentLength ? caretLocation : max(0, documentLength - 1)
        return NSRange(location: queryLocation, length: 1)
    }

    private func revealTargetY(
        for policy: MarkdownCaretRevealPolicy,
        caretRect: CGRect,
        currentY: CGFloat,
        visibleHeight: CGFloat,
        lineHeight: CGFloat
    ) -> CGFloat? {
        switch policy {
        case .none:
            return nil
        case .center:
            return centeredRevealTargetY(caretRect: caretRect, visibleHeight: visibleHeight)
        case .minimal(let edgePaddingLines):
            return minimalRevealTargetY(
                caretRect: caretRect,
                currentY: currentY,
                visibleHeight: visibleHeight,
                lineHeight: lineHeight,
                edgePaddingLines: edgePaddingLines
            )
        case .centerIfFarAway(let edgePaddingLines):
            let visibleTop = currentY
            let visibleBottom = currentY + visibleHeight
            let visibleMidY = currentY + (visibleHeight / 2)
            let farAway = caretRect.maxY < visibleTop
                || caretRect.minY > visibleBottom
                || abs(caretRect.midY - visibleMidY) > visibleHeight * markdownConfiguration.core.caretReveal.centerIfFarAwayViewportFraction
            if farAway {
                return centeredRevealTargetY(caretRect: caretRect, visibleHeight: visibleHeight)
            }
            return minimalRevealTargetY(
                caretRect: caretRect,
                currentY: currentY,
                visibleHeight: visibleHeight,
                lineHeight: lineHeight,
                edgePaddingLines: edgePaddingLines
            )
        }
    }

    private func centeredRevealTargetY(
        caretRect: CGRect,
        visibleHeight: CGFloat
    ) -> CGFloat {
        let anchor = min(max(markdownConfiguration.core.caretReveal.jumpAnchorFraction, 0.05), 0.95)
        return caretRect.midY - (visibleHeight * anchor)
    }

    private func minimalRevealTargetY(
        caretRect: CGRect,
        currentY: CGFloat,
        visibleHeight: CGFloat,
        lineHeight: CGFloat,
        edgePaddingLines: Int
    ) -> CGFloat? {
        let padding = revealEdgePadding(
            visibleHeight: visibleHeight,
            lineHeight: lineHeight,
            edgePaddingLines: edgePaddingLines
        )
        let safeTop = currentY + padding
        let safeBottom = currentY + visibleHeight - padding
        if caretRect.minY < safeTop {
            return caretRect.minY - padding
        }
        if caretRect.maxY > safeBottom {
            return caretRect.maxY + padding - visibleHeight
        }
        return nil
    }

    private func revealEdgePadding(
        visibleHeight: CGFloat,
        lineHeight: CGFloat,
        edgePaddingLines: Int
    ) -> CGFloat {
        let configuration = markdownConfiguration.core.caretReveal
        let linePadding = max(0, lineHeight * CGFloat(max(edgePaddingLines, 0)))
        let minimumFraction = min(max(configuration.minimumEdgePaddingFraction, 0), 0.9)
        let maximumFraction = min(max(configuration.maximumEdgePaddingFraction, minimumFraction), 0.9)
        let minimumPadding = visibleHeight * minimumFraction
        let maximumPadding = visibleHeight * maximumFraction
        let halfViewportLimit = max(0, (visibleHeight / 2) - 1)
        return min(max(linePadding, minimumPadding), maximumPadding, halfViewportLimit)
    }

    private func debugName(for policy: MarkdownCaretRevealPolicy) -> String {
        switch policy {
        case .none:
            return "none"
        case .minimal:
            return "minimal"
        case .center:
            return "center"
        case .centerIfFarAway:
            return "centerIfFarAway"
        }
    }

    private func updateCaretCenteringBottomInset() {
        let desiredManagedInset = centersSelectionAfterEdit && bounds.height > 0 ? bounds.height / 2 : 0
        guard abs(desiredManagedInset - managedCaretCenteringBottomInset) > 0.5 else { return }

        let baseBottomInset = max(0, contentInset.bottom - managedCaretCenteringBottomInset)
        managedCaretCenteringBottomInset = desiredManagedInset
        contentInset.bottom = baseBottomInset + desiredManagedInset
        scrollIndicatorInsets.bottom = contentInset.bottom
    }

    private func publishCaretCenteringDebug(
        reason: String,
        policy: MarkdownCaretRevealPolicy,
        selection: NSRange,
        caretMidY: CGFloat,
        scrollY: CGFloat,
        visibleHeight: CGFloat
    ) {
        let visibleMidY = scrollY + (visibleHeight / 2)
        let delta = caretMidY - visibleMidY
        NotificationCenter.default.post(
            name: Self.caretCenteringDebugNotification,
            object: self,
            userInfo: [
                "reason": reason,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "caretMidY": Double(caretMidY),
                "scrollY": Double(scrollY),
                "visibleHeight": Double(visibleHeight),
                "delta": Double(delta),
                "policy": debugName(for: policy)
            ]
        )
    }

    func publishEditorDebug(reason: String) {
        NotificationCenter.default.post(
            name: Self.editorDebugNotification,
            object: self,
            userInfo: [
                "reason": reason,
                "selectionLocation": selectedRange.location,
                "selectionLength": selectedRange.length,
                "textLength": ((text ?? "") as NSString).length,
                "isFirstResponder": isFirstResponder,
                "containsFence": (text ?? "").contains("```")
            ]
        )
    }
}
#endif
