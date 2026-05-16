#if canImport(UIKit)
import UIKit
import MarkdownEngineCore

public final class NativeUITextView: UITextView {
    public var markdownConfiguration: MarkdownEditorConfiguration = .default
    public var baseMarkdownFont: UIFont = .preferredFont(forTextStyle: .body)
    public var isRestylingMarkdown = false
    public var performMarkdownBacktab: (() -> Void)?
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var onColorAppearanceChange: (() -> Void)?

    public override var keyCommands: [UIKeyCommand]? {
        var commands = super.keyCommands ?? []
        commands.append(UIKeyCommand(
            input: "\t",
            modifierFlags: [.shift],
            action: #selector(handleMarkdownBacktabCommand(_:))
        ))
        return commands
    }

    @objc private func handleMarkdownBacktabCommand(_ command: UIKeyCommand) {
        performMarkdownBacktab?()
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
        let tokens = MarkdownTokenizer.parseTokens(in: sourceText)
        let plans: [StyledRangePlan]
        if let displayState, displayState.mode == .wysiwyg {
            plans = MarkdownStylePlanner.makePlan(
                displayState: displayState,
                activeTokenIndices: activeTokenIndices,
                tokens: tokens,
                scopedRanges: sourceScopedRanges,
                configuration: markdownConfiguration.core,
                wikiLinkResolver: markdownConfiguration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
            )
        } else {
            plans = MarkdownStylePlanner.makePlan(
                text: text,
                activeTokenIndices: activeTokenIndices,
                tokens: tokens,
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
            configuration: markdownConfiguration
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
    }
}
#endif
