#if canImport(UIKit)
import Foundation
import Testing
import UIKit
import MarkdownEngineCore
@testable import MarkdownEngineUIKit

@Suite("MarkdownEngineUIKit")
struct MarkdownEngineUIKitTests {
    @Test func uiKitStyleApplierMapsSemanticPlanToAttributes() {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let codeFont = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.font(.code), .codeBlockBackground, .syntaxToken(kind: "keyword")],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: MarkdownEditorConfiguration(
                theme: UIKitTheme(syntaxTokenColors: ["keyword": .systemPurple])
            )
        )

        #expect(attrs[.font] as? UIFont == codeFont)
        #expect(attrs[.backgroundColor] is UIColor)
        #expect(attrs[.foregroundColor] is UIColor)
    }

    @Test func uiKitWikiLinkUsesURLSchemeAndIgnoresSpellingSuppression() throws {
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [
                .wikiLink(id: "node 1", exists: true, active: false),
                .spellingSuppressed
            ],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default
        )

        let url = try #require(attrs[.link] as? URL)
        #expect(url.scheme == UIKitMarkdownLink.wikiLinkScheme)
        #expect(UIKitMarkdownLink.wikiLinkID(from: url) == "node 1")
    }

    @MainActor
    @Test func nativeTextViewRestylesBasicMarkdown() {
        let textView = NativeUITextView()
        textView.text = "# Title\n\n`code`"
        textView.baseMarkdownFont = .systemFont(ofSize: 16)
        textView.restyleMarkdown()

        #expect(textView.textStorage.length == (textView.text as NSString).length)
        #expect(textView.textStorage.attribute(.font, at: 2, effectiveRange: nil) is UIFont)
    }
}
#endif
