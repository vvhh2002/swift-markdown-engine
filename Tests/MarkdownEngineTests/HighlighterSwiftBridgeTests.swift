import Foundation
import Testing
import MarkdownEngineCore
import MarkdownEngineCodeBlocks

#if canImport(AppKit)
import AppKit

@Suite("HighlighterSwift AppKit Bridge")
struct HighlighterSwiftAppKitBridgeTests {
    @Test func appKitBridgeCanPopulateCacheAsynchronously() throws {
        let highlighter = HighlighterSwiftBridge(mode: .asynchronous)

        #expect(highlighter.highlight(code: "let value = 1", language: "swift") == nil)

        let result = try #require(waitForAppKitHighlight(
            highlighter,
            code: "let value = 1",
            language: "swift"
        ))
        #expect(result.length > 0)
    }

    private func waitForAppKitHighlight(
        _ highlighter: HighlighterSwiftBridge,
        code: String,
        language: String?
    ) -> NSAttributedString? {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if let highlighted = highlighter.highlight(code: code, language: language) {
                return highlighted
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return nil
    }
}
#endif

#if canImport(UIKit)
import UIKit

@Suite("HighlighterSwift UIKit Bridge")
struct HighlighterSwiftUIKitBridgeTests {
    @Test func uiKitBridgeCanPopulateCacheAsynchronously() throws {
        let highlighter = UIKitHighlighterSwiftBridge(mode: .asynchronous)

        #expect(highlighter.highlight(code: "let value = 1", language: "swift").isEmpty)

        let spans = try #require(waitForUIKitHighlight(
            highlighter,
            code: "let value = 1",
            language: "swift"
        ))
        #expect(!spans.isEmpty)
    }

    private func waitForUIKitHighlight(
        _ highlighter: UIKitHighlighterSwiftBridge,
        code: String,
        language: String?
    ) -> [SyntaxHighlightSpan]? {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            let spans = highlighter.highlight(code: code, language: language)
            if !spans.isEmpty {
                return spans
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return nil
    }
}
#endif
