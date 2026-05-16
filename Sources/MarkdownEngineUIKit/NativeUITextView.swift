#if canImport(UIKit)
import UIKit
import MarkdownEngineCore

public final class NativeUITextView: UITextView {
    public var markdownConfiguration: MarkdownEditorConfiguration = .default
    public var baseMarkdownFont: UIFont = .preferredFont(forTextStyle: .body)
    public var isRestylingMarkdown = false
    public var performMarkdownBacktab: (() -> Void)?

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

    public func restyleMarkdown(
        activeTokenIndices: Set<Int> = [],
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil }
    ) {
        isRestylingMarkdown = true
        defer { isRestylingMarkdown = false }

        let text = self.text ?? ""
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

        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: activeTokenIndices,
            tokens: tokens,
            configuration: markdownConfiguration.core,
            wikiLinkResolver: markdownConfiguration.services.wikiLinks,
            wikiLinkIDProvider: wikiLinkIDProvider,
            syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
        )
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
