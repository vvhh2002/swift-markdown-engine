//
//  MarkdownEngineCoreTests.swift
//  MarkdownEngineTests
//

import Foundation
import Testing
import MarkdownEngineCore

@Suite("MarkdownEngineCore")
struct MarkdownEngineCoreTests {
    @Test func coreSourcesDoNotImportPlatformUIFrameworks() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let coreURL = packageRoot.appendingPathComponent("Sources/MarkdownEngineCore")
        let enumerator = FileManager.default.enumerator(
            at: coreURL,
            includingPropertiesForKeys: nil
        )

        var offendingFiles: [String] = []
        while let fileURL = enumerator?.nextObject() as? URL {
            guard fileURL.pathExtension == "swift" else { continue }
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            if contents.contains("import AppKit") || contents.contains("import UIKit") {
                offendingFiles.append(fileURL.lastPathComponent)
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func tokenizerParsesSharedMarkdownTokens() {
        let tokens = MarkdownTokenizer.parseTokens(
            in: "# Heading\n\n**bold** *italic* [[Node]] `code`\n```swift\nlet x = 1\n```"
        )
        let kinds = Set(tokens.map(\.kind))

        #expect(kinds.contains(.heading))
        #expect(kinds.contains(.bold))
        #expect(kinds.contains(.italic))
        #expect(kinds.contains(.wikiLink))
        #expect(kinds.contains(.inlineCode))
        #expect(kinds.contains(.codeBlock))
    }

    @Test func wikiLinkStorageStateUsesPlatformNeutralIdentifierProvider() {
        let display = "Open [[Node]] today"
        let result = WikiLinkService.makeStorageState(
            from: display,
            existingMetadata: [:],
            storedIdentifierProvider: { range in
                range.length == 4 ? "node-1" : nil
            }
        )

        #expect(result.storage == "Open [[Node|node-1]] today")
        #expect(result.metadata.values.first?.id == "node-1")
    }

    @Test func listRulesComputeIndentAndContinuation() {
        #expect(MarkdownListRules.indentLevel(from: "\t  ") == 2)
        #expect(MarkdownListRules.listContinuationPrefix(for: "\t1. item") == "\t2. ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "  • item") == "  • ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "- [x] item") == "  - [ ] ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "3. [ ] item") == "4. [ ] ")
    }

    @Test func typingRulesMirrorSharedMarkdownShortcuts() throws {
        #expect(try #require(MarkdownTypingRules.edit(
            for: "-",
            affectedRange: NSRange(location: 1, length: 0),
            replacement: ">"
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 1),
            replacement: "→",
            selectedRange: NSRange(location: 1, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "[",
            affectedRange: NSRange(location: 1, length: 0),
            replacement: "["
        )) == MarkdownTextEdit(
            range: NSRange(location: 1, length: 0),
            replacement: "[]]",
            selectedRange: NSRange(location: 2, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "-",
            affectedRange: NSRange(location: 1, length: 0),
            replacement: " "
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 1),
            replacement: "\t• ",
            selectedRange: NSRange(location: 3, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "```swift",
            affectedRange: NSRange(location: 8, length: 0),
            replacement: "\n"
        )) == MarkdownTextEdit(
            range: NSRange(location: 8, length: 0),
            replacement: "\n\n```",
            selectedRange: NSRange(location: 9, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "- [x] item",
            affectedRange: NSRange(location: 10, length: 0),
            replacement: "\n"
        )) == MarkdownTextEdit(
            range: NSRange(location: 10, length: 0),
            replacement: "\n  - [ ] ",
            selectedRange: NSRange(location: 19, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "$$x$$",
            affectedRange: NSRange(location: 5, length: 0),
            replacement: "a"
        )) == MarkdownTextEdit(
            range: NSRange(location: 5, length: 0),
            replacement: "\na",
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "before\n![[Image]]",
            affectedRange: NSRange(location: 7, length: 0),
            replacement: "x"
        )) == MarkdownTextEdit(
            range: NSRange(location: 6, length: 0),
            replacement: "x",
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.backtabEdit(
            for: "\t\t• item",
            selectedRange: NSRange(location: 4, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 1),
            replacement: "",
            selectedRange: NSRange(location: 3, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.backtabEdit(
            for: "    - item",
            selectedRange: NSRange(location: 6, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 2),
            replacement: "",
            selectedRange: NSRange(location: 4, length: 0)
        ))
    }

    @Test func formattingRulesMirrorHostDrivenCommands() throws {
        #expect(try #require(MarkdownFormattingRules.toggleBold(
            text: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 5),
            replacement: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        ))

        #expect(try #require(MarkdownFormattingRules.toggleBold(
            text: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 9),
            replacement: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        ))

        #expect(try #require(MarkdownFormattingRules.toggleItalic(
            text: "***hello***",
            selectedRange: NSRange(location: 3, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 11),
            replacement: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        ))

        #expect(try #require(MarkdownFormattingRules.applyHeading(
            level: 2,
            text: "# Old\nnext",
            selectedRange: NSRange(location: 2, length: 3)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 6),
            replacement: "## Old\n",
            selectedRange: NSRange(location: 3, length: 3)
        ))

        #expect(try #require(MarkdownFormattingRules.applyUnorderedList(
            text: "item\nnext",
            selectedRange: NSRange(location: 1, length: 2)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 5),
            replacement: "\t• item\n",
            selectedRange: NSRange(location: 3, length: 4)
        ))

        #expect(try #require(MarkdownFormattingRules.applyOrderedList(
            text: "\t• item",
            selectedRange: NSRange(location: 3, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 7),
            replacement: "1. \t• item",
            selectedRange: NSRange(location: 3, length: 7)
        ))

        #expect(MarkdownFormattingRules.isSelectionBold(
            text: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        ))
        #expect(MarkdownFormattingRules.isSelectionItalic(
            text: "*hello*",
            selectedRange: NSRange(location: 1, length: 5)
        ))
        #expect(MarkdownFormattingRules.isSelectionHeading(
            level: 2,
            text: "## Heading",
            selectedRange: NSRange(location: 4, length: 3)
        ))
        #expect(MarkdownFormattingRules.isSelectionList(
            text: "\t• item",
            selectedRange: NSRange(location: 3, length: 4)
        ))
    }

    @Test func pasteRulesSanitizeTextAndInsertBlockEmbeds() throws {
        #expect(MarkdownPasteRules.sanitizedText("  a\n\n\n\nb  ") == "a\n\nb")
        #expect(MarkdownPasteRules.pastableTextExtensions.contains("markdown"))

        #expect(try #require(MarkdownPasteRules.blockEmbedEdit(
            embed: "![[Image]]",
            in: "before after",
            selectedRange: NSRange(location: 6, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 6, length: 0),
            replacement: "\n![[Image]]\n",
            selectedRange: NSRange(location: 18, length: 0)
        ))

        #expect(try #require(MarkdownPasteRules.blockEmbedEdit(
            embed: "![[Image]]",
            in: "before\n",
            selectedRange: NSRange(location: 7, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 7, length: 0),
            replacement: "![[Image]]",
            selectedRange: NSRange(location: 17, length: 0)
        ))
    }

    @Test func stylePlannerEmitsSemanticStylesWithoutPlatformTypes() {
        let resolver = FixedWikiLinkResolver()
        let highlighter = FixedSyntaxHighlighter()
        let text = """
        # Title

        **bold** [[Known]] [site](example.com) ![[Diagram|11111111-2222-3333-4444-555555555555|120]] $x$
        - [x] done
        $$ y $$
        ```swift
        let x = 1
        ```
        """
        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            wikiLinkResolver: resolver,
            syntaxHighlighter: highlighter
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(allStyles.contains(.font(.heading(level: 1))))
        #expect(allStyles.contains(.font(.bold)))
        #expect(allStyles.contains {
            if case .wikiLink(let id, let exists, let active) = $0 {
                return id == "known-id" && exists && !active
            }
            return false
        })
        #expect(allStyles.contains { if case .link(let url) = $0 { url?.absoluteString == "https://example.com" } else { false } })
        #expect(allStyles.contains {
            if case .imageAttachment(.embeddedImage(let reference)) = $0 {
                return reference.name == "Diagram"
                    && reference.id == "11111111-2222-3333-4444-555555555555"
                    && reference.requestedWidth == 120
            }
            return false
        })
        #expect(allStyles.contains(.imageAttachment(.latexInline)))
        #expect(allStyles.contains(.imageAttachment(.latexBlock)))
        #expect(allStyles.contains(.imageAttachment(.taskCheckbox(checked: true))))
        #expect(allStyles.contains(.codeBlockBackground))
        #expect(allStyles.contains(.syntaxToken(kind: "keyword")))
    }
}

private struct FixedWikiLinkResolver: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        displayName == "Known" ? WikiLinkResolution(id: "known-id", exists: true) : nil
    }
}

private struct FixedSyntaxHighlighter: SyntaxHighlightingService {
    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        [SyntaxHighlightSpan(range: NSRange(location: 0, length: min(3, (code as NSString).length)), tokenKind: "keyword")]
    }
}
