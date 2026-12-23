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

    @Test func platformEditorSurfacesDoNotMutateDocumentTextDirectly() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let platformRoots = [
            packageRoot.appendingPathComponent("Sources/MarkdownEngineAppKit"),
            packageRoot.appendingPathComponent("Sources/MarkdownEngineUIKit")
        ]
        // Paths are relative to the platform root, so a same-named file elsewhere
        // cannot slip past the allow list.
        let allowedFiles: Set<String> = [
            "Styling/AppKitRenderAdapter.swift",
            "UIKitRenderAdapter.swift"
        ]
        // The plain typing batch shows a keystroke immediately and hands the edit to the
        // editor session once typing settles. It is the only other place that may write
        // the storage: one call site, and only while the session sync exists alongside it.
        let narrowExemptions: [String: [String: (maxOccurrences: Int, evidence: String)]] = [
            "TextView/Coordinator/PlainTypingBatch.swift": [
                "textStorage?.replaceCharacters": (1, "editorSession.applyPrecomputedTextEdit(")
            ]
        ]
        let forbiddenPatterns = [
            "textStorage?.replaceCharacters",
            "textStorage.replaceCharacters",
            "textStorage?.setAttributedString",
            "textStorage.setAttributedString",
            "textStorage?.setAttributes",
            "textStorage.setAttributes",
            "textStorage?.addAttribute",
            "textStorage.addAttribute",
            "textStorage?.removeAttribute",
            "textStorage.removeAttribute",
            "tv.replaceCharacters",
            "textView.string = ",
            "tv.string = ",
            "textView.text = ",
            "uiView.text = "
        ]

        var offendingFiles: [String] = []
        for root in platformRoots {
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                let relativePath = String(fileURL.path.dropFirst(root.path.count + 1))
                guard fileURL.pathExtension == "swift",
                      !allowedFiles.contains(relativePath) else { continue }
                let contents = try String(contentsOf: fileURL, encoding: .utf8)
                let exemptions = narrowExemptions[relativePath] ?? [:]
                let matches = forbiddenPatterns.filter { pattern in
                    let occurrences = contents.components(separatedBy: pattern).count - 1
                    guard occurrences > 0 else { return false }
                    guard let rule = exemptions[pattern] else { return true }
                    return occurrences > rule.maxOccurrences || !contents.contains(rule.evidence)
                }
                if !matches.isEmpty {
                    offendingFiles.append("\(relativePath): \(matches.joined(separator: ", "))")
                }
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func viewportCoordinatorAccountsForManagedInsets() {
        let viewport = MarkdownViewportLayoutCoordinator.caretVisibleViewport(
            from: MarkdownViewportLayoutSnapshot(
                bounds: CGRect(x: 0, y: 0, width: 320, height: 500),
                contentSize: CGSize(width: 320, height: 1200),
                contentOffset: CGPoint(x: 0, y: 120),
                adjustedContentInset: MarkdownViewportInsets(top: 10, left: 0, bottom: 260, right: 0),
                managedCaretBottomInset: 200,
                managedKeyboardBottomInset: 60,
                lineHeight: 20
            )
        )

        #expect(viewport.visibleTopY == 130)
        #expect(viewport.visibleHeight == 430)
        #expect(viewport.minContentOffsetY == -10)
        #expect(viewport.maxContentOffsetY == 960)
    }

    @Test func stylingPerformanceRulesSwitchToWindowedWorkForLongDocuments() {
        let longText = (0..<6_100).map { "Line \($0)" }.joined(separator: "\n")
        let decision = MarkdownStylingPerformanceRules.decision(
            for: longText,
            tokens: [],
            policy: StylingPerformancePolicy(
                simplifiedStylingLineThreshold: 2_000,
                skipSyntaxHighlightingLineThreshold: 5_000,
                skipSyntaxHighlightingCodeBlockCount: 20,
                maxHighlightedCodeBlockLength: 3_000
            )
        )

        #expect(decision.usesSimplifiedStyling)
        #expect(decision.skipsSyntaxHighlighting)
    }

    @Test func textLayoutPolicyAndLineHeightMultiplierAreConfigurable() {
        let textLayout = TextLayoutPolicy(
            lineWrapping: .noWrap,
            showsLineNumbers: true,
            lineNumberGutterWidth: 52
        )
        let paragraph = ParagraphStyle(
            spacingFactor: 0.25,
            lineHeightExtraSpacing: 3,
            lineHeightMultiplier: 1.4
        )
        let config = MarkdownCoreConfiguration(
            paragraph: paragraph,
            textLayout: textLayout
        )

        #expect(config.textLayout.lineWrapping == .noWrap)
        #expect(config.textLayout.showsLineNumbers)
        #expect(config.textLayout.lineNumberGutterWidth == 52)
        #expect(config.paragraph.resolvedLineHeight(baseLineHeight: 10) == 17)
    }

    @Test func completionProviderDefaultsToNoSuggestions() {
        let provider = NoOpMarkdownCompletionProvider()
        let completions = provider.completions(for: MarkdownCompletionContext(
            text: "alpha",
            selectedRange: NSRange(location: 5, length: 0),
            partialWordRange: NSRange(location: 0, length: 5),
            partialWord: "alpha"
        ))

        #expect(completions.isEmpty)
    }

    @Test func rtlTextRoundtripsThroughDisplayMapping() throws {
        let text = "English עברית عربي\n\n> اقتباس"
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let nsDisplay = state.display as NSString
        let arabicRange = nsDisplay.range(of: "عربي")

        #expect(arabicRange.location != NSNotFound)
        let storageRange = state.storageRange(forDisplayRange: arabicRange)
        #expect((state.storage as NSString).substring(with: storageRange) == "عربي")
    }

    @Test func selectionNavigatorUsesLayoutBridgeForVerticalMovement() throws {
        let bridge = FixedLayoutBridge(
            documentLength: 30,
            caretRects: [5: CGRect(x: 40, y: 80, width: 2, height: 20)],
            hitLocations: [(CGPoint(x: 41, y: 70), 2)]
        )

        let result = try #require(MarkdownTextSelectionNavigator.verticalMovement(
            from: NSRange(location: 5, length: 0),
            direction: .up,
            lineAdvance: 20,
            documentLength: 30,
            layoutBridge: bridge
        ))

        #expect(result.selection == NSRange(location: 2, length: 0))
        #expect(result.targetPoint == CGPoint(x: 41, y: 70))
    }

    @Test func compositionSessionClampsAndProjectsWysiwygRanges() {
        let state = MarkdownDisplayService.makeDisplayState(from: "**bold**", mode: .wysiwyg)
        let session = MarkdownInputCompositionSession(
            displayLength: (state.display as NSString).length,
            storageLength: (state.storage as NSString).length,
            displayState: state
        )
        let composition = session.editorCompositionState(
            markedText: "pin",
            replacementDisplayRange: NSRange(location: 1, length: 999),
            markedSelection: NSRange(location: 999, length: 0)
        )

        #expect(composition.markedSelection == NSRange(location: 3, length: 0))
        #expect(composition.replacementSelection.storageRange.location >= 0)
        #expect(NSMaxRange(composition.replacementSelection.storageRange) <= (state.storage as NSString).length)
    }

    @Test func elementOverlayCoordinatorProducesSourceRevealBoxes() throws {
        let storage = "> Quote"
        let state = MarkdownDisplayService.makeDisplayState(from: storage, mode: .wysiwyg)
        let document = MarkdownParsedDocument.parse(storage)
        let bridge = FixedLayoutBridge(
            documentLength: (state.display as NSString).length,
            contentRects: [NSRange(location: 0, length: (state.display as NSString).length): CGRect(x: 10, y: 20, width: 80, height: 24)]
        )

        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: state,
            document: document,
            layoutBridge: bridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: CGPoint(x: 0, y: -10),
                blockOriginX: 4,
                blockWidth: 200,
                lineHeight: 20,
                includeTextRect: true
            )
        )

        let blockquote = try #require(boxes.first { $0.kind == "blockQuote" })
        #expect(blockquote.boxRect.origin.x == 2)
        #expect(blockquote.boxRect.width >= 200)
        #expect(blockquote.textRect != nil)
    }

    @Test func elementOverlayCoordinatorUsesPreciseInlineTextRects() throws {
        let storage = "Inline `lifecycleCode()` text"
        let state = MarkdownDisplayService.makeDisplayState(from: storage, mode: .wysiwyg)
        let document = MarkdownParsedDocument.parse(storage)
        let inlineToken = try #require(document.tokens.first { $0.kind == .inlineCode })
        let displayRange = try #require(state.mergedDisplayRange(intersectingStorageRange: inlineToken.range))
        let fullDisplayRange = NSRange(location: 0, length: (state.display as NSString).length)
        let inlineRect = CGRect(x: 74, y: 20, width: 118, height: 24)
        let lineRect = CGRect(x: 10, y: 20, width: 220, height: 24)
        let bridge = FixedLayoutBridge(
            documentLength: fullDisplayRange.length,
            contentRects: [
                displayRange: inlineRect,
                fullDisplayRange: lineRect
            ],
            lineFragmentRects: [fullDisplayRange: lineRect]
        )

        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: state,
            document: document,
            layoutBridge: bridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: .zero,
                blockOriginX: 4,
                blockWidth: 200,
                lineHeight: 20,
                includeTextRect: true
            )
        )

        let inlineCode = try #require(boxes.first { $0.kind == "inlineCode" })
        #expect(inlineCode.textRect == inlineRect)
        #expect(inlineCode.boxRect.width < lineRect.width)
    }

    @Test func elementOverlayCoordinatorKeepsRenderedTableBoxesWithoutSourceReveal() throws {
        let storage = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let state = MarkdownDisplayService.makeDisplayState(from: storage, mode: .wysiwyg)
        let document = MarkdownParsedDocument.parse(storage)
        let displayLength = (state.display as NSString).length
        let bridge = FixedLayoutBridge(
            documentLength: displayLength,
            contentRects: [
                NSRange(location: 0, length: displayLength): CGRect(x: 10, y: 20, width: 140, height: 48)
            ]
        )

        let boxes = MarkdownElementOverlayCoordinator.renderedElementBoxes(
            displayState: state,
            document: document,
            layoutBridge: bridge,
            options: MarkdownElementOverlayOptions(
                contentToViewOffset: .zero,
                blockOriginX: 4,
                blockWidth: 200,
                lineHeight: 20,
                includeTextRect: true
            )
        )

        let table = try #require(boxes.first { $0.kind == "table" })
        #expect(table.sourceSnippet.contains("| Name | Count |"))
        #expect(!MarkdownMarkupKind.table(columns: []).isSourceRevealBlockWhenActive)
        #expect(table.textRect != nil)
    }

    @Test func platformEditorSurfacesDoNotOwnParsedDocumentCaches() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let platformRoots = [
            packageRoot.appendingPathComponent("Sources/MarkdownEngineAppKit"),
            packageRoot.appendingPathComponent("Sources/MarkdownEngineUIKit")
        ]
        let forbiddenPatterns = [
            "parsedDocumentCache",
            "ParsedDocumentCache",
            "cachedParsedDocument",
            "cachedParsedText"
        ]

        var offendingFiles: [String] = []
        for root in platformRoots {
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                guard fileURL.pathExtension == "swift" else { continue }
                let contents = try String(contentsOf: fileURL, encoding: .utf8)
                let matches = forbiddenPatterns.filter { contents.contains($0) }
                if !matches.isEmpty {
                    offendingFiles.append("\(fileURL.lastPathComponent): \(matches.joined(separator: ", "))")
                }
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func platformEditorSurfacesDoNotParseMarkdownDocumentsDirectly() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let platformRoots = [
            packageRoot.appendingPathComponent("Sources/MarkdownEngineAppKit"),
            packageRoot.appendingPathComponent("Sources/MarkdownEngineUIKit")
        ]

        var offendingFiles: [String] = []
        for root in platformRoots {
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                guard fileURL.pathExtension == "swift" else { continue }
                let contents = try String(contentsOf: fileURL, encoding: .utf8)
                if contents.contains("MarkdownParsedDocument.parse") {
                    offendingFiles.append(fileURL.lastPathComponent)
                }
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func platformEditorSurfacesUseDocumentBackedTableAndTaskPaths() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let platformRoots = [
            packageRoot.appendingPathComponent("Sources/MarkdownEngineAppKit"),
            packageRoot.appendingPathComponent("Sources/MarkdownEngineUIKit")
        ]
        let forbiddenPatterns = [
            "MarkdownTableEditingRules.edit(for:",
            "MarkdownTableEditingRules.availability(for:",
            "MarkdownTaskEditingRules.toggleCheckboxEdit(for:",
            "MarkdownTaskEditingRules.canToggleCheckbox(for:"
        ]

        var offendingFiles: [String] = []
        for root in platformRoots {
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                guard fileURL.pathExtension == "swift" else { continue }
                let contents = try String(contentsOf: fileURL, encoding: .utf8)
                let matches = forbiddenPatterns.filter { contents.contains($0) }
                if !matches.isEmpty {
                    offendingFiles.append("\(fileURL.lastPathComponent): \(matches.joined(separator: ", "))")
                }
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func appKitWysiwygInputUsesDefaultScopedRestyling() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let textDelegate = packageRoot.appendingPathComponent(
            "Sources/MarkdownEngineAppKit/TextView/Coordinator/NativeTextViewCoordinator+TextDelegate.swift"
        )
        let contents = try String(contentsOf: textDelegate, encoding: .utf8)

        #expect(contents.contains("let shouldUseScopedWYSIWYGRestyling = configuration.editingMode == .wysiwyg"))
        #expect(!contents.contains("MarkdownStylingPerformanceRules.prefersScopedRestyling"))
    }

    @Test func uiKitAdapterDoesNotUseTextKit1LayoutAPIs() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let uiKitRoot = packageRoot.appendingPathComponent("Sources/MarkdownEngineUIKit")
        let forbiddenPatterns = [
            ".layoutManager",
            "NSLayoutManager",
            "glyphRange",
            "forGlyphRange",
            "characterRange(forGlyphRange",
            "enumerateLineFragments",
            "TextKit1",
            "retainTextKit1Stack",
            "makeTextKit1Stack"
        ]

        var offendingFiles: [String] = []
        let enumerator = FileManager.default.enumerator(
            at: uiKitRoot,
            includingPropertiesForKeys: nil
        )
        while let fileURL = enumerator?.nextObject() as? URL {
            guard fileURL.pathExtension == "swift" else { continue }
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            let matches = forbiddenPatterns.filter { contents.contains($0) }
            if !matches.isEmpty {
                offendingFiles.append("\(fileURL.lastPathComponent): \(matches.joined(separator: ", "))")
            }
        }

        #expect(offendingFiles.isEmpty)
    }

    @Test func caretRevealPlannerComputesPlatformNeutralRangesAndTargets() {
        let configuration = CaretRevealConfiguration(
            edgePaddingLines: 2,
            minimumEdgePaddingFraction: 0.1,
            maximumEdgePaddingFraction: 0.2,
            centerIfFarAwayViewportFraction: 0.4,
            jumpAnchorFraction: 0.5
        )
        let clamped = CaretRevealPlanner.clampedRange(
            NSRange(location: 8, length: 10),
            documentLength: 12
        )
        #expect(clamped == NSRange(location: 8, length: 4))
        #expect(CaretRevealPlanner.queryRange(for: NSRange(location: 12, length: 0), documentLength: 12) == NSRange(location: 11, length: 1))

        let caret = CGRect(x: 0, y: 20, width: 1, height: 10)
        #expect(CaretRevealPlanner.targetY(
            for: .minimal(edgePaddingLines: 2),
            caretRect: caret,
            currentY: 0,
            visibleHeight: 100,
            lineHeight: 10,
            configuration: configuration
        ) == nil)
        #expect(CaretRevealPlanner.targetY(
            for: .center,
            caretRect: caret,
            currentY: 0,
            visibleHeight: 100,
            lineHeight: 10,
            configuration: configuration
        ) == -25)
    }

    @Test func tokenizerParsesSharedMarkdownTokens() {
        let tokens = MarkdownTokenizer.parseTokens(
            in: "# Heading\n\n**bold** *italic* [[Node]] `code`\n```swift\nlet x = 1\n```\n```mermaid\ngraph TD\n```"
        )
        let kinds = Set(tokens.map(\.kind))

        #expect(kinds.contains(.heading))
        #expect(kinds.contains(.bold))
        #expect(kinds.contains(.italic))
        #expect(kinds.contains(.wikiLink))
        #expect(kinds.contains(.inlineCode))
        #expect(kinds.contains(.codeBlock))
        #expect(kinds.contains(.mermaidBlock))
    }

    @Test func markupKindsDeclareSourceRevealBlocks() {
        #expect(MarkdownMarkupKind.heading(level: 1).isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.blockQuote(level: 1).isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.callout(kind: .note, level: 1).isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.thematicBreak.isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.codeBlock(language: "swift").isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.mermaidBlock.isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.listItem(marker: "-", orderedNumber: nil, indentLevel: 0, checked: true).isSourceRevealBlockWhenActive)
        #expect(!MarkdownMarkupKind.table(columns: []).isSourceRevealBlockWhenActive)
        #expect(!MarkdownMarkupKind.strong.isSourceRevealBlockWhenActive)
        #expect(!MarkdownMarkupKind.image.isSourceRevealBlockWhenActive)
        #expect(!MarkdownMarkupKind.latexInline.isSourceRevealBlockWhenActive)
        #expect(MarkdownMarkupKind.latexBlock.isSourceRevealBlockWhenActive)
    }

    @Test func markupKindsDeclareSourceRevealInlineNodes() {
        #expect(MarkdownMarkupKind.strong.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.emphasis.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.strikethrough.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.underline.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.highlight.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.subscriptText.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.superscriptText.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.htmlEntity.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.escapedCharacter.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.emojiShortcode.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.link.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.wikiLink.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.image.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.imageEmbed.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.inlineCode.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.latexInline.isSourceRevealInlineWhenActive)
        #expect(MarkdownMarkupKind.strong.isSourceRevealWhenActive)
        #expect(MarkdownMarkupKind.heading(level: 1).isSourceRevealWhenActive)
    }

    @Test func tokenizerParsesStandardMarkdownImagesAndReferenceDefinitions() throws {
        let text = """
        ![Minion](https://octodex.github.com/images/minion.png)
        ![Stormtroopocat](https://octodex.github.com/images/stormtroopocat.jpg "The Stormtroopocat")
        ![Alt text][id]

        [id]: https://octodex.github.com/images/dojocat.jpg  "The Dojocat"
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let images = tokens.filter { $0.kind == .image }
        let definitions = tokens.filter { $0.kind == .linkReferenceDefinition }

        #expect(images.count == 3)
        #expect(tokens.filter { $0.kind == .link }.isEmpty)
        #expect(definitions.count == 1)

        let inline = try #require(images.first)
        let inlineRequest = try #require(MarkdownTokenizer.markdownImageRequest(from: inline, in: text, tokens: tokens))
        #expect(inlineRequest.altText == "Minion")
        #expect(inlineRequest.source == "https://octodex.github.com/images/minion.png")
        #expect(inlineRequest.title == nil)

        let titled = try #require(images.dropFirst().first)
        let titledRequest = try #require(MarkdownTokenizer.markdownImageRequest(from: titled, in: text, tokens: tokens))
        #expect(titledRequest.altText == "Stormtroopocat")
        #expect(titledRequest.source == "https://octodex.github.com/images/stormtroopocat.jpg")
        #expect(titledRequest.title == "The Stormtroopocat")

        let referenced = try #require(images.last)
        let referencedRequest = try #require(MarkdownTokenizer.markdownImageRequest(from: referenced, in: text, tokens: tokens))
        #expect(referencedRequest.altText == "Alt text")
        #expect(referencedRequest.source == "https://octodex.github.com/images/dojocat.jpg")
        #expect(referencedRequest.title == "The Dojocat")
        #expect(referencedRequest.referenceID == "id")

        let parsed = MarkdownParsedDocument.parse(text)
        let documentBackedRequest = try #require(MarkdownTokenizer.markdownImageRequest(
            from: referenced,
            in: text,
            tokens: tokens,
            document: parsed
        ))
        #expect(documentBackedRequest == referencedRequest)

        let definition = try #require(definitions.first)
        let referenceDefinition = try #require(MarkdownTokenizer.linkReferenceDefinition(
            from: definition,
            in: text,
            tokens: tokens,
            document: parsed
        ))
        #expect(referenceDefinition.id == "id")
        #expect(referenceDefinition.destination == "https://octodex.github.com/images/dojocat.jpg")
        #expect(referenceDefinition.title == "The Dojocat")
    }

    @Test func tokenizerParsesAsteriskUnderscoreEmphasisAndStrikethrough() throws {
        let text = """
        **This is bold text**

        __This is bold text__

        *This is italic text*

        _This is italic text_

        ~~Strikethrough~~
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let nsText = text as NSString

        let boldTokens = tokens.filter { $0.kind == .bold }
        let italicTokens = tokens.filter { $0.kind == .italic }
        let strikeTokens = tokens.filter { $0.kind == .strikethrough }

        #expect(boldTokens.count == 2)
        #expect(italicTokens.count == 2)
        #expect(strikeTokens.count == 1)
        #expect(boldTokens.allSatisfy { nsText.substring(with: $0.contentRange) == "This is bold text" })
        #expect(italicTokens.allSatisfy { nsText.substring(with: $0.contentRange) == "This is italic text" })
        let strike = try #require(strikeTokens.first)
        #expect(nsText.substring(with: strike.contentRange) == "Strikethrough")
        #expect(strike.markerRanges.map(\.length) == [2, 2])
    }

    @Test func tokenizerTreatsBackslashEscapedPunctuationAsLiteralText() {
        // `\(x\)` is inline LaTeX here, so the escaped parentheses are kept apart.
        let text = ##"""
        5 \* 3 \_ \[not a link\] \!\[not an image\] \`not code\` \# \> \-\-\- \\ end
        \(paren\) \{brace\}
        """##
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let escapes = MarkdownMarkupParser.parse(text).descendants().filter { $0.kind == .escapedCharacter }
        let nsText = text as NSString

        // Nothing escaped is markup.
        #expect(tokens.isEmpty)
        #expect(escapes.count == 19)
        #expect(escapes.allSatisfy { node in
            node.markerRanges.count == 1
                && nsText.substring(with: node.markerRanges[0]) == "\\"
                && node.contentRange.map { NSMaxRange($0) == NSMaxRange(node.range) } == true
        })

        // A backslash before anything but ASCII punctuation is an ordinary character.
        let path = #"C:\Users\shared and \n"#
        #expect(MarkdownTokenizer.parseTokens(in: path).isEmpty)
        #expect(MarkdownMarkupParser.parse(path).descendants().allSatisfy { $0.kind != .escapedCharacter })
    }

    /// The link and image tokens of `text`, as written.
    private func bracketTokens(_ text: String) -> [String] {
        let nsText = text as NSString
        return MarkdownTokenizer.parseTokens(in: text)
            .filter { $0.kind == .link || $0.kind == .image }
            .map { nsText.substring(with: $0.range) }
    }

    /// The destinations of the links in `text`, as the style plan hands them to the editor.
    private func styledLinkDestinations(_ text: String) -> [String] {
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        return plans.flatMap { plan in
            plan.styles.compactMap { style in
                if case .link(let url) = style { return url?.absoluteString }
                return nil
            }
        }
    }

    @Test func bareEmailDetectionSkipsLongWordsAndPreservesAddresses() {
        let word = String(repeating: "a", count: 16_000)
        #expect(bracketTokens(word).isEmpty)
        let email = "first.last+tag@example.org"
        #expect(bracketTokens(word + " " + email + " and \\*escaped\\*") == [email])
        #expect(bracketTokens("before " + word + "@example.org") == [word + "@example.org"])
    }

    @Test func tokenizerParsesLinkTextWithCodeSpansNestedBracketsAndParenthesizedDestinations() {
        let text = """
        [link with `code`](https://example.com/a) and [outer [inner] text](https://example.com/b)

        [wiki](https://en.wikipedia.org/wiki/URL_(disambiguation)) ![alt [x] `y`](image.png)
        """
        let nsText = text as NSString
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let links = tokens.filter { $0.kind == .link }

        #expect(links.map { nsText.substring(with: $0.contentRange) } == ["link with `code`", "outer [inner] text", "wiki"])
        #expect(tokens.filter { $0.kind == .image }.map { nsText.substring(with: $0.contentRange) } == ["alt [x] `y`"])
        #expect(tokens.filter { $0.kind == .inlineCode }.map { nsText.substring(with: $0.contentRange) } == ["code", "y"])

        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        #expect(state.display == "link with code and outer [inner] text\n\nwiki \u{FFFC}")

        // The link style covers the whole link text, code span included, and a destination
        // keeps its balanced parentheses.
        #expect(styledLinkDestinations(text) == [
            "https://example.com/a", "https://example.com/a", "https://example.com/b",
            "https://en.wikipedia.org/wiki/URL_(disambiguation)",
        ])
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        #expect(plans.contains {
            $0.range == NSRange(location: 10, length: 4) && $0.styles.contains(.font(.code))
        })
        // Bold around a code span is bold too: the code span no longer cancels it.
        #expect(MarkdownStylePlanner.makePlan(
            displayState: MarkdownDisplayService.makeDisplayState(from: "**bold `code` bold**", mode: .wysiwyg),
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        ).contains { $0.range == NSRange(location: 0, length: 5) && $0.styles.contains(.font(.bold)) })
    }

    @Test func tokenizerResolvesLinksAndImagesLikeCommonMark() throws {
        // The innermost link wins, so link text never holds another link.
        #expect(bracketTokens("[a [b](u) c](v)") == ["[b](u)"])
        #expect(MarkdownDisplayService.makeDisplayState(from: "[a [b](u) c](v)", mode: .wysiwyg).display == "[a b c](v)")
        // An image may sit in link text: the usual way to make an image clickable.
        #expect(bracketTokens("[![img](i.png)](https://example.com)") == [
            "[![img](i.png)](https://example.com)", "![img](i.png)",
        ])
        #expect(styledLinkDestinations("[![img](i.png)](https://example.com)") == ["https://example.com"])
        #expect(styledLinkDestinations("[a ![i](u) b](v)") == ["v", "v", "v"])

        // A destination is a literal string: nothing in it is markup.
        let markedUp = "[a](https://example.com/*p*==q==$r$~~s~~^t^\\(x\\)<b>)"
        #expect(bracketTokens(markedUp) == [markedUp])
        let markedUpTokens = MarkdownTokenizer.parseTokens(in: markedUp)
        #expect(!markedUpTokens.contains { $0.kind == .italic || $0.kind == .inlineCode || $0.kind == .htmlInline })
        #expect(styledLinkDestinations(markedUp) == ["https://example.com/*p*==q==$r$~~s~~%5Et%5E(x)%3Cb%3E"])

        // An angle-bracket destination is not an HTML tag, unlike a link-looking
        // stretch inside a tag.
        #expect(MarkdownDisplayService.makeDisplayState(from: "[text](<url with spaces>)", mode: .wysiwyg).display == "text")
        #expect(bracketTokens(#"<b title="[x](y)">t</b>"#).isEmpty)
        #expect(bracketTokens(#"\[not a link\](u)"#).isEmpty)
        #expect(bracketTokens(#"[not a link\](u)"#).isEmpty)
        #expect(MarkdownDisplayService.makeDisplayState(from: #"\[not a link\](u)"#, mode: .wysiwyg).display == "[not a link](u)")

        // A link spans a soft line break, not a blank line or a code block.
        #expect(bracketTokens("[a\nb](u)") == ["[a\nb](u)"])
        #expect(bracketTokens("[a\n\nb](u)").isEmpty)
        #expect(bracketTokens("[a\n\n```\ncode ](x)\n```\nb](u)").isEmpty)
        #expect(bracketTokens("`[a](b)`").isEmpty)
    }

    @Test func inlineLinkDestinationsResolveEscapesAndKeepRelativeTargets() {
        // Backslash escapes are resolved in an inline destination.
        #expect(styledLinkDestinations(#"[a](https://example.com/u\(x\)a\)b)"#) == ["https://example.com/u(x)a)b"])

        // A destination without a scheme that is a document stays relative, so the host
        // can resolve it against the current document.
        #expect(styledLinkDestinations("[t](./Other.md)") == ["./Other.md"])
        #expect(styledLinkDestinations("[t](notes/Page.md#Section)") == ["notes/Page.md#Section"])
        #expect(styledLinkDestinations("[t](<My Note.md>)") == ["My%20Note.md"])
        #expect(styledLinkDestinations("[t](笔记.md)") == ["%E7%AC%94%E8%AE%B0.md"])
        // Escapes the document already contains are kept, and a lone `%` is encoded.
        #expect(styledLinkDestinations("[t](notes/Missing%20Note.md)") == ["notes/Missing%20Note.md"])
        #expect(styledLinkDestinations("[t](100%.md)") == ["100%25.md"])
        #expect(styledLinkDestinations("[t](/abs/path.md)") == ["/abs/path.md"])

        // A bare host is a web address, and gets its scheme.
        #expect(styledLinkDestinations("[t](example.com)") == ["https://example.com"])
        #expect(styledLinkDestinations("[t](www.example.com/x)") == ["https://www.example.com/x"])
        #expect(styledLinkDestinations("[t](//example.com/x)") == ["https://example.com/x"])
        #expect(styledLinkDestinations("[t](file:///Users/me/a%20b.md)") == ["file:///Users/me/a%20b.md"])
        #expect(styledLinkDestinations("[t](#heading)") == ["markdownengine-heading://heading"])
    }

    @Test func wysiwygDisplayStateHidesEscapeBackslashes() {
        let text = #"a \* b \\ c"#
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(state.storage == text)
        #expect(state.display == #"a * b \ c"#)
        // Only the backslash is hidden; it stays in the storage text around the character.
        #expect(state.storageRange(forDisplayRange: NSRange(location: 2, length: 1)) == NSRange(location: 3, length: 1))
        #expect(state.displayRange(forStorageRange: NSRange(location: 7, length: 2)) == NSRange(location: 6, length: 1))

        let nested = MarkdownDisplayService.makeDisplayState(
            from: #"**bold \* star** [link \] end](https://example.com)"#,
            mode: .wysiwyg
        )
        #expect(nested.display == "bold * star link ] end")
    }

    @Test func tokenizerDoesNotParseIntrawordUnderscoreEmphasis() {
        let tokens = MarkdownTokenizer.parseTokens(in: "foo_bar_baz")

        #expect(!tokens.contains { $0.kind == .italic || $0.kind == .bold })
    }

    @Test func tokenizerParsesHorizontalRulesAtDocumentStart() throws {
        let text = """
        ---
        __Advertisement :)__

        - __[pica](https://nodeca.github.io/pica/demo/)__ - high quality and fast image
          resize in browser.
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let rule = try #require(tokens.first { $0.kind == .horizontalRule })

        #expect(rule.range == NSRange(location: 0, length: 3))
        #expect(rule.markerRanges == [NSRange(location: 0, length: 3)])
        #expect(!tokens.contains { $0.kind == .horizontalRule && $0.range.location > 0 })
    }

    @Test func tokenizerParsesCommonMarkHorizontalRuleFormsOutsideCodeBlocks() {
        let text = """
        ___
        * * *
        ---
        ```swift
        ---
        ***
        ```
        """
        let rules = MarkdownTokenizer.parseTokens(in: text).filter { $0.kind == .horizontalRule }

        #expect(rules.count == 3)
        #expect(rules.map(\.range.location) == [0, 4, 10])
    }

    @Test func parserKeepsAsteriskHorizontalRuleAfterInlineLineAsThematicBreak() throws {
        let text = """
        [[Lifecycle Wiki|lifecycle-wiki]]
        ***
        """
        let parsed = MarkdownParsedDocument.parse(text)
        let rule = try #require(parsed.tokens.first { $0.kind == .horizontalRule })
        let nodes = parsed.markup.descendants(includingSelf: true)
        let nsText = text as NSString

        #expect(nsText.substring(with: rule.range) == "***")
        #expect(nodes.contains { $0.kind == .paragraph })
        #expect(nodes.contains { $0.kind == .thematicBreak })
        #expect(!nodes.contains { node in
            if case .heading = node.kind { return true }
            return false
        })
    }

    @Test func tokenizerParsesBlockQuotesOutsideCodeBlocks() throws {
        let text = """
        > Quote
        > > Nested
        ```
        > not quote
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text).filter { $0.kind == .blockQuote }

        #expect(tokens.count == 2)
        let first = try #require(tokens.first)
        let second = try #require(tokens.dropFirst().first)
        #expect((text as NSString).substring(with: first.contentRange) == "Quote")
        #expect(MarkdownTokenizer.blockQuoteLevel(from: first, in: text) == 1)
        #expect((text as NSString).substring(with: second.contentRange) == "Nested")
        #expect(MarkdownTokenizer.blockQuoteLevel(from: second, in: text) == 2)
    }

    @Test func tokenizerPromotesMermaidFencesToDiagramTokens() throws {
        let text = """
        ```mermaid
        graph TD
          A --> B
        ```
        """
        let token = try #require(MarkdownTokenizer.parseTokens(in: text).first { $0.kind == .mermaidBlock })
        let request = try #require(MarkdownTokenizer.mermaidDiagramRequest(from: token, in: text))

        #expect(MarkdownTokenizer.extractLanguage(from: token, in: text) == "mermaid")
        #expect(request.language == "mermaid")
        #expect(request.source.contains("graph TD"))
        #expect(!MarkdownTokenizer.parseTokens(in: text).contains { $0.kind == .codeBlock })
    }

    @Test func tokenizerParsesGFMTableTaskListAndFootnotes() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |

        - [ ] Task item
        See note[^note].

        [^note]: Footnote body
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let kinds = Set(tokens.map(\.kind))

        #expect(kinds.contains(.table))
        #expect(kinds.contains(.taskListItem))
        #expect(kinds.contains(.footnoteReference))
        #expect(kinds.contains(.footnoteDefinition))

        let table = try #require(tokens.first { $0.kind == .table })
        let structure = try #require(MarkdownTokenizer.tableStructure(from: table, in: text))
        #expect(structure.columns.map(\.alignment) == [.left, .right])
        #expect(structure.bodyRanges.count == 1)
        #expect(structure.rows.count == 2)
        #expect(structure.rows[0].cells.count == 2)
        #expect((text as NSString).substring(with: structure.rows[0].cells[1].contentRange) == "Count")

        let task = try #require(tokens.first { $0.kind == .taskListItem })
        let item = try #require(MarkdownTokenizer.taskListItem(from: task, in: text))
        #expect(!item.checked)
        #expect((text as NSString).substring(with: item.contentRange) == "Task item")

        let reference = try #require(tokens.first { $0.kind == .footnoteReference })
        #expect(MarkdownTokenizer.footnote(from: reference, in: text)?.id == "note")

        let definition = try #require(tokens.first { $0.kind == .footnoteDefinition })
        let footnote = try #require(MarkdownTokenizer.footnote(from: definition, in: text))
        #expect(footnote.id == "note")
        #expect((text as NSString).substring(with: footnote.contentRange) == "Footnote body")
    }

    @Test func tokenizerParsesCommonMarkListMarkersAndOrderedOffsets() throws {
        let text = "+ \n" + """
        + Create a list by starting a line with `+`, `-`, or `*`
        + Sub-lists are made by indenting 2 spaces:
          - Marker character change forces new list start:
            * Ac tristique libero volutpat at
            + Facilisis in pretium nisl aliquet
            - Nulla volutpat aliquam velit
        + Very easy!

        1. Lorem ipsum dolor sit amet
        2. Consectetur adipiscing elit
        3. Integer molestie lorem at massa

        1. You can use sequential numbers...
        1. ...or keep all the numbers as `1.`

        57. foo
        1. bar
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text).filter { $0.kind == .listItem }
        let items = try tokens.map { token in
            try #require(MarkdownTokenizer.listItem(from: token, in: text))
        }

        #expect(items.count == 15)
        #expect(items.first?.marker == "+")
        #expect(items.first?.contentRange.length == 0)
        #expect(items.map(\.marker).contains("+"))
        #expect(items.map(\.marker).contains("-"))
        #expect(items.map(\.marker).contains("*"))
        #expect(Array(items.compactMap(\.orderedNumber).suffix(2)) == [57, 1])
        #expect(items.contains { $0.marker == "*" && $0.indentLevel == 2 })
    }

    @Test func tokenizerParsesTaskListsWithAllBulletMarkers() throws {
        let text = """
        + [ ] plus task
        * [x] star task
        - [ ] dash task
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text).filter { $0.kind == .taskListItem }
        let items = try tokens.map { token in
            try #require(MarkdownTokenizer.taskListItem(from: token, in: text))
        }

        #expect(items.count == 3)
        #expect(items.map(\.checked) == [false, true, false])
    }

    @Test func tokenizerParsesMultiRowGFMTableExample() throws {
        let text = """
        | Option | Description |
        | ------ | ----------- |
        | data   | path to data files to supply the data that will be passed into templates. |
        | engine | engine to be used for processing templates. Handlebars is the default. |
        | ext    | extension to be used for dest files. |
        """
        let table = try #require(MarkdownTokenizer.parseTokens(in: text).first { $0.kind == .table })
        let structure = try #require(MarkdownTokenizer.tableStructure(from: table, in: text))

        #expect(structure.columns.map(\.alignment) == [.none, .none])
        #expect(structure.bodyRanges.count == 3)
        #expect(structure.rows.count == 4)
        #expect(structure.rows.allSatisfy { $0.cells.count == 2 })
        #expect((text as NSString).substring(with: structure.rows[0].cells[0].contentRange) == "Option")
        #expect((text as NSString).substring(with: structure.rows[1].cells[0].contentRange) == "data")
        #expect((text as NSString).substring(with: structure.rows[2].cells[1].contentRange).contains("Handlebars"))
        #expect((text as NSString).substring(with: structure.rows[3].cells[0].contentRange) == "ext")
    }

    @Test func tokenizerNormalizesGFMTableRowsToColumnCount() throws {
        let text = """
        | A | B |
        |---|---|
        | one |
        | x | y | z |
        """
        let table = try #require(MarkdownTokenizer.parseTokens(in: text).first { $0.kind == .table })
        let structure = try #require(MarkdownTokenizer.tableStructure(from: table, in: text))
        let nsText = text as NSString

        #expect(structure.bodyRanges.count == 2)
        #expect(structure.rows.allSatisfy { $0.cells.count == 2 })
        #expect(nsText.substring(with: structure.rows[1].cells[0].contentRange) == "one")
        #expect(structure.rows[1].cells[1].contentRange.length == 0)
        #expect(nsText.substring(with: structure.rows[2].cells[1].contentRange) == "y")
    }

    @Test func tokenizerParsesFixtureDerivedTableVariants() throws {
        let noLeadingPipe = """
        First Header | Second Header
        ------------ | -------------
        Content from cell 1 | Content from cell 2
        Content in the first column | Content in the second column
        """
        #expect(!MarkdownTokenizer.parseTokens(in: noLeadingPipe).contains { $0.kind == .table })

        let mixedAlignment = """
        | Default | Left  | Right | Center |
        | ------- | :---- | ----: | :----: |
        | cell1   | cell2 | cell3 | cell4  |
        """
        let alignmentToken = try #require(MarkdownTokenizer.parseTokens(in: mixedAlignment).first { $0.kind == .table })
        let alignmentStructure = try #require(MarkdownTokenizer.tableStructure(from: alignmentToken, in: mixedAlignment))

        #expect(alignmentStructure.columns.map(\.alignment) == [.none, .left, .right, .center])
        #expect(alignmentStructure.rows.count == 2)

        let inlineMarkdown = """
        | Style | Value |
        | --- | --- |
        | **Bold** and *italic* | [Link](https://example.com) |
        """
        let inlineDocument = MarkdownMarkupParser.parse(inlineMarkdown)
        let inlineTable = try #require(inlineDocument.firstDescendant { node in
            if case .table = node.kind { return true }
            return false
        })

        #expect(inlineTable.descendants().contains { $0.kind == .strong })
        #expect(inlineTable.descendants().contains { $0.kind == .emphasis })
        #expect(inlineTable.descendants().contains { $0.kind == .link })

        let cjkContent = """
        | 名称 | 数量 |
        | --- | ---: |
        | 数据 | 42 |
        """
        let cjkToken = try #require(MarkdownTokenizer.parseTokens(in: cjkContent).first { $0.kind == .table })
        let cjkStructure = try #require(MarkdownTokenizer.tableStructure(from: cjkToken, in: cjkContent))
        let cjkText = cjkContent as NSString

        #expect(cjkStructure.columns.map(\.alignment) == [.none, .right])
        #expect(cjkText.substring(with: cjkStructure.rows[0].cells[0].contentRange) == "名称")
        #expect(cjkText.substring(with: cjkStructure.rows[1].cells[0].contentRange) == "数据")
        #expect(cjkText.substring(with: cjkStructure.rows[1].cells[1].contentRange) == "42")
    }

    @Test func tableEditingRulesCompleteFixtureHeaderOnlyTables() throws {
        let pipedHeader = "|First Header | Second Header|"
        let pipedEdit = try #require(MarkdownTableEditingRules.completeTableHeaderEdit(
            for: pipedHeader,
            selectedRange: NSRange(location: (pipedHeader as NSString).length, length: 0)
        ))
        let completedPiped = (pipedHeader as NSString).replacingCharacters(in: pipedEdit.range, with: pipedEdit.replacement)

        #expect(pipedEdit.replacement == "\n| --- | --- |\n|  |  |")
        #expect(completedPiped == """
        |First Header | Second Header|
        | --- | --- |
        |  |  |
        """)

        let unpipedHeader = "First Header | Second Header"
        let unpipedEdit = try #require(MarkdownTableEditingRules.completeTableHeaderEdit(
            for: unpipedHeader,
            selectedRange: NSRange(location: (unpipedHeader as NSString).length, length: 0)
        ))
        let completedUnpiped = (unpipedHeader as NSString).replacingCharacters(
            in: unpipedEdit.range,
            with: unpipedEdit.replacement
        )

        #expect(completedUnpiped == """
        First Header | Second Header
        | --- | --- |
        |  |  |
        """)
        #expect((completedUnpiped as NSString).substring(with: unpipedEdit.selectedRange).isEmpty)
    }

    @Test func markdownSourceMapRoundtripsUTF8ColumnsToNSRanges() throws {
        let text = """
        😀 alpha
        第二行 value
        """
        let nsText = text as NSString
        let sourceMap = MarkdownSourceMap(text: text)

        let alphaRange = nsText.range(of: "alpha")
        let alphaSourceRange = sourceMap.sourceRange(for: alphaRange)
        #expect(alphaSourceRange.start.line == 1)
        #expect(alphaSourceRange.start.columnUTF8 == 5)
        #expect(sourceMap.nsRange(from: alphaSourceRange) == alphaRange)

        let cjkRange = nsText.range(of: "第二")
        let cjkSourceRange = sourceMap.sourceRange(for: cjkRange)
        #expect(cjkSourceRange.start.line == 2)
        #expect(cjkSourceRange.start.columnUTF8 == 0)
        #expect(sourceMap.nsRange(from: cjkSourceRange) == cjkRange)
    }

    @Test func markdownDocumentModelBuildsBlockInlineAndSourceMapping() throws {
        let text = """
        # **Title**

        | Option | Description |
        | :----- | ----------: |
        | data   | path        |

        - [ ] 任务

        <div>HTML</div>

        See [link](https://example.com) and `code`.
        """
        let nsText = text as NSString
        let model = MarkdownDocumentModel.build(from: text)

        let heading = try #require(model.flattenedBlocks.first { $0.kind == .heading(level: 1) })
        #expect(heading.inlineTree.flattened().contains { $0.kind == .strong })

        let table = try #require(model.flattenedBlocks.first {
            if case .table(let columns) = $0.kind {
                return columns.map(\.alignment) == [.left, .right]
            }
            return false
        })
        #expect(table.children.contains { $0.kind == .tableHead })
        #expect(table.descendants().contains {
            if case .tableCell(row: 1, column: 1, alignment: .right) = $0.kind { return true }
            return false
        })

        let task = try #require(model.flattenedBlocks.first {
            if case .listItem(_, _, _, let checked) = $0.kind {
                return checked == false
            }
            return false
        })
        #expect(nsText.substring(with: try #require(task.contentRange)) == "任务")

        let html = try #require(model.flattenedBlocks.first { $0.kind == .htmlBlock })
        #expect(nsText.substring(with: html.range).contains("<div>HTML</div>"))

        let paragraph = try #require(model.flattenedBlocks.first {
            $0.kind == .paragraph && $0.inlineTree.flattened().contains { $0.kind == .link }
        })
        #expect(paragraph.inlineTree.flattened().contains { $0.kind == .inlineCode })

        let taskLocation = nsText.range(of: "[ ]").location
        #expect(model.block(containingStorageLocation: taskLocation)?.id == task.id)
        #expect(model.sourceMapping.sourceRange(for: table.id) == table.range)
    }

    @Test func markdownDocumentModelProvidesStableIdentityIndex() throws {
        let text = """
        # Title

        Body with **strong** text.
        """
        let model = MarkdownDocumentModel.build(from: text)
        let heading = try #require(model.flattenedBlocks.first { $0.kind == .heading(level: 1) })
        let paragraph = try #require(model.flattenedBlocks.first { $0.kind == .paragraph })
        let strong = try #require(model.flattenedInlineNodes.first { $0.kind == .strong })
        let index = model.identityIndex

        #expect(index.block(for: heading.stableID)?.id == heading.id)
        #expect(index.inline(for: strong.stableID)?.id == strong.id)
        #expect(index.blockStableIDsByRangeID[heading.id] == heading.stableID)
        #expect(model.sourceMapping.entry(for: paragraph.id)?.stableID == paragraph.stableID)

        let rebuilt = MarkdownDocumentModel.build(from: text)
        #expect(rebuilt.block(forStableID: heading.stableID)?.kind == heading.kind)
        #expect(rebuilt.inline(forStableID: strong.stableID)?.kind == strong.kind)

        let shifted = MarkdownDocumentModel.build(from: "Intro\n\n" + text)
        #expect(shifted.flattenedBlocks.contains {
            $0.kind == heading.kind && $0.stableID == heading.stableID
        })
        #expect(shifted.flattenedInlineNodes.contains {
            $0.kind == strong.kind && $0.stableID == strong.stableID
        })
    }

    @Test func markdownDocumentModelUnifiesRenderedBlockRuntimeStates() throws {
        let text = """
        ![Alt][id]

        ![[Diagram|320]]

        ```mermaid
        graph TD
        ```

        $$x^2$$

        [id]: https://example.com/image.png "Image title"
        """
        let initial = MarkdownDocumentModel.build(from: text)
        let renderedBlocks = initial.flattenedBlocks.compactMap(\.renderedRuntime)

        #expect(renderedBlocks.contains {
            if case .markdownImage(let request) = $0.kind {
                return request.altText == "Alt"
                    && request.source == "https://example.com/image.png"
                    && request.title == "Image title"
                    && $0.state == .rendered
            }
            return false
        })
        #expect(renderedBlocks.contains {
            if case .embeddedImage(let request) = $0.kind {
                return request.name == "Diagram"
                    && request.requestedWidth == 320
                    && $0.state == .rendered
            }
            return false
        })
        let mermaidBlock = try #require(initial.flattenedBlocks.first { $0.kind == .mermaidBlock })
        #expect(mermaidBlock.renderedRuntime?.state == .rendered)
        #expect(renderedBlocks.contains {
            if case .mermaidDiagram(let request) = $0.kind {
                return request.source == "graph TD"
            }
            return false
        })
        let latexBlock = try #require(initial.flattenedBlocks.first { $0.kind == .latexBlock })
        #expect(latexBlock.renderedRuntime?.kind == .latexBlock)

        let expanded = MarkdownDocumentModel.build(
            from: text,
            expandedBlockIDs: [mermaidBlock.id],
            failedBlockIDs: [latexBlock.id]
        )
        #expect(expanded.block(for: mermaidBlock.id)?.renderedRuntime?.state == .sourceExpanded)
        #expect(expanded.block(for: latexBlock.id)?.renderedRuntime?.state == .failedFallback)
    }

    @Test func markdownDisplayStateExposesBlockAwareMapping() throws {
        let text = """
        Before

        ```mermaid
        graph TD
        ```

        After
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let mermaidIndex = try #require(tokens.firstIndex { $0.kind == .mermaidBlock })
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [mermaidIndex]
        )
        let mermaidBlock = try #require(state.documentModel.flattenedBlocks.first { $0.kind == .mermaidBlock })

        #expect(state.storageRange(forBlockID: mermaidBlock.id) == mermaidBlock.range)
        #expect(state.displayRanges(forBlockID: mermaidBlock.id).count == 1)
        #expect(state.block(containingDisplayLocation: state.displayRanges(forBlockID: mermaidBlock.id)[0].location)?.id == mermaidBlock.id)
        #expect(mermaidBlock.renderedRuntime?.state == .sourceExpanded)
    }

    @Test func displaySegmentsFollowInnermostBlockBoundaries() {
        let text = """
        # Title

        > A **quote**
        > next

        - one
          - two

        | a | b |
        | - | - |
        |   | c |

        ![Alt](https://example.com/image.png)
        """
        for mode in [MarkdownEditingMode.source, .wysiwyg] {
            let state = MarkdownDisplayService.makeDisplayState(from: text, mode: mode)
            let mapping = state.documentModel.sourceMapping
            for segment in state.segments {
                let range = segment.storageRange
                #expect(segment.blockID == mapping.blockID(containingStorageLocation: range.location))
                guard case .text = segment.kind, range.length == segment.displayRange.length else { continue }
                for entry in mapping.entries(intersecting: range) {
                    #expect(NSIntersectionRange(entry.sourceRange.nsRange, range) == range)
                }
            }
        }
    }

    @Test func markdownDisplaySegmentsCarryBlockIdentityAcrossWysiwygProjection() throws {
        let text = """
        Intro

        | Option | Description |
        | ------ | ----------- |
        | data   | path        |

        ![Alt](https://example.com/image.png)
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let paragraph = try #require(state.documentModel.flattenedBlocks.first {
            $0.kind == .paragraph && (text as NSString).substring(with: $0.range).contains("Intro")
        })
        let tableCell = try #require(state.documentModel.flattenedBlocks.first {
            if case .tableCell(row: 1, column: 0, alignment: .none) = $0.kind { return true }
            return false
        })
        let imageBlock = try #require(state.documentModel.flattenedBlocks.first {
            if case .markdownImage = $0.renderedRuntime?.kind { return true }
            return false
        })

        #expect(state.displaySegments(forBlockID: paragraph.id).contains {
            (state.display as NSString).substring(with: $0.displayRange).contains("Intro")
        })
        #expect(state.displaySegments(forBlockID: tableCell.id).contains {
            (state.display as NSString).substring(with: $0.displayRange) == "data"
        })
        let imageSegments = state.displaySegments(forBlockID: imageBlock.id)
        #expect(imageSegments.count == 1)
        #expect(imageSegments.first?.kind == .atom(.markdownImage(MarkdownImageRequest(
            altText: "Alt",
            source: "https://example.com/image.png"
        ))))
        #expect(state.blockID(containingDisplayLocation: try #require(imageSegments.first).displayRange.location) == imageBlock.id)
    }

    @Test func markdownMarkupParserBuildsVisitorFriendlyGFMTree() throws {
        let text = """
        # Title

        | Name | Count |
        | :--- | ----: |
        | A    |     1 |

        57. Offset
        1. Next
        """
        let document = MarkdownMarkupParser.parse(text)
        let table = try #require(document.firstDescendant { node in
            if case .table = node.kind { return true }
            return false
        })
        let columns = try #require(Self.tableColumns(from: table.kind))
        #expect(columns.map(\.alignment) == [.left, .right])
        #expect(table.firstDescendant { $0.kind == .tableHead } != nil)
        #expect(table.firstDescendant { $0.kind == .tableBody } != nil)
        #expect(table.descendants().contains { node in
            if case .tableCell(row: 1, column: 1, alignment: .right) = node.kind { return true }
            return false
        })

        let list = try #require(document.firstDescendant { node in
            if case .orderedList = node.kind { return true }
            return false
        })
        #expect(Self.orderedListStart(from: list.kind) == 57)
        #expect(list.children.count == 2)

        var collector = MarkupKindCollector()
        collector.visit(document)
        #expect(collector.kinds.contains(.document))
        #expect(collector.kinds.contains(.tableHead))
        #expect(collector.kinds.contains(.tableBody))
    }

    @Test func markdownMarkupParserAttachesInlineNodesToSemanticParents() throws {
        let text = """
        # **Bold** [Site](https://example.com)

        - Item with `code` and [[Page]]

        Paragraph ![Alt](https://example.com/a.png) and $x^2$ [^n]

        [^n]: Note
        """
        let document = MarkdownMarkupParser.parse(text)

        let heading = try #require(document.firstDescendant { $0.kind == .heading(level: 1) })
        #expect(heading.children.contains { $0.kind == .strong })
        #expect(heading.children.contains { $0.kind == .link })

        let listItem = try #require(document.firstDescendant { node in
            if case .listItem = node.kind { return true }
            return false
        })
        #expect(listItem.children.contains { $0.kind == .inlineCode })
        #expect(listItem.children.contains { $0.kind == .wikiLink })

        let paragraph = try #require(document.firstDescendant { node in
            node.kind == .paragraph && node.children.contains { $0.kind == .image }
        })
        #expect(paragraph.children.contains { $0.kind == .latexInline })
        #expect(paragraph.children.contains { $0.kind == .footnoteReference(id: "n") })

        #expect(document.firstDescendant { $0.kind == .footnoteDefinition(id: "n") } != nil)
    }

    @Test func tokenizerDoesNotParseGFMBlocksInsideFencedCode() {
        let text = """
        ```markdown
        | Name | Count |
        | ---- | ----- |
        - [ ] Task
        [^note]: Body
        ```
        """
        let kinds = Set(MarkdownTokenizer.parseTokens(in: text).map(\.kind))

        #expect(!kinds.contains(.table))
        #expect(!kinds.contains(.taskListItem))
        #expect(!kinds.contains(.footnoteDefinition))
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

    @Test func sourceDisplayStateKeepsWikiLinkTextVisibleAcrossEdits() {
        let initial = MarkdownDisplayService.makeDisplayState(
            from: "Open [[Old|alias]] today",
            mode: .source
        )
        #expect(initial.display == "Open [[Old|alias]] today")
        // A wiki link stores no opaque id: the text after the `|` is its alias.
        #expect(initial.wikiLinkMetadata.values.first?.id == nil)
        #expect(initial.segments.allSatisfy {
            $0.kind == .text && $0.displayRange == $0.storageRange
        })

        let edited = MarkdownDisplayService.makeStorageState(
            from: "Open [[New|alias]] today",
            previousState: initial
        )
        #expect(edited.storage == "Open [[New|alias]] today")
        #expect(edited.display == "Open [[New|alias]] today")
    }

    @Test func sourceDisplayStateEqualsStorageForMarkdownElements() {
        let cases = [
            "# Heading\n\nText",
            "[site](https://example.com) and [[Node|node-id]]",
            "![Alt](https://example.com/image.png)",
            "| A | B |\n|---|---|\n| 1 | 2 |",
            "```mermaid\ngraph TD\n```",
            "<div>HTML</div>",
            "$$\nx + y\n$$"
        ]

        for text in cases {
            let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .source)
            let fullRange = NSRange(location: 0, length: (text as NSString).length)

            #expect(state.storage == text)
            #expect(state.display == text)
            #expect(state.storageRange(forDisplayRange: fullRange) == fullRange)
            #expect(state.displayRange(forStorageRange: fullRange) == fullRange)
            #expect(!state.containsSourcePreviews)
            #expect(state.sourcePreviewRequests.isEmpty)
            #expect(state.segments.allSatisfy {
                $0.kind == .text && $0.displayRange == $0.storageRange
            })
        }
    }

    @Test func wysiwygDisplayStateHidesMarkdownMarkersAndKeepsSourceMapping() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "# Title\n\n**bold** and [site](https://example.com) with `code`",
            mode: .wysiwyg
        )

        #expect(state.display == "Title\n\nbold and site with code")
        #expect(state.storageRange(forDisplayRange: NSRange(location: 0, length: 5)) == NSRange(location: 2, length: 5))

        let edited = MarkdownDisplayService.makeStorageState(
            from: "Title\n\nboldtext and site with code",
            previousState: state
        )
        #expect(edited.storage == "# Title\n\n**boldtext** and [site](https://example.com) with `code`")
    }

    @Test func wysiwygCollapsedDisplaySegmentBoundariesPreferFollowingSegment() {
        let source = "A **bold** B"
        let state = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let nsSource = source as NSString
        let nsDisplay = state.display as NSString
        let boldDisplayRange = nsDisplay.range(of: "bold")
        let boldStorageRange = nsSource.range(of: "bold")
        let afterBoldStorageRange = nsSource.range(
            of: " B",
            options: [],
            range: NSRange(
                location: NSMaxRange(boldStorageRange),
                length: nsSource.length - NSMaxRange(boldStorageRange)
            )
        )

        #expect(state.display == "A bold B")
        #expect(state.storageRange(forDisplayRange: NSRange(
            location: boldDisplayRange.location,
            length: 0
        )) == NSRange(location: boldStorageRange.location, length: 0))
        #expect(state.storageRange(forDisplayRange: NSRange(
            location: NSMaxRange(boldDisplayRange),
            length: 0
        )) == NSRange(location: afterBoldStorageRange.location, length: 0))
        #expect(state.displayRange(forStorageRange: NSRange(
            location: boldStorageRange.location,
            length: 0
        )) == NSRange(location: boldDisplayRange.location, length: 0))
        #expect(state.displayRange(forStorageRange: NSRange(
            location: afterBoldStorageRange.location,
            length: 0
        )) == NSRange(location: NSMaxRange(boldDisplayRange), length: 0))
    }

    @Test func wysiwygStorageLineStartAfterHiddenMarkersMapsToNextDisplayLine() throws {
        let text = """
        Before delete previous

        # Lifecycle H1 Heading
        DELETE_BACKSPACE_TARGET

        After delete previous
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let targetStorageLocation = (text as NSString).range(of: "DELETE_BACKSPACE_TARGET").location
        let targetDisplayLocation = (state.display as NSString).range(of: "DELETE_BACKSPACE_TARGET").location
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let headingIndex = try #require(tokens.firstIndex { $0.kind == .heading })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex]
        )
        let activeTargetDisplayLocation = (activeState.display as NSString).range(of: "DELETE_BACKSPACE_TARGET").location

        #expect(targetStorageLocation != NSNotFound)
        #expect(targetDisplayLocation != NSNotFound)
        #expect(activeTargetDisplayLocation != NSNotFound)
        #expect(state.displayRange(forStorageRange: NSRange(location: targetStorageLocation, length: 0)) == NSRange(
            location: targetDisplayLocation,
            length: 0
        ))
        let newlineStorageRange = state.storageRange(forDisplayRange: NSRange(location: targetDisplayLocation - 1, length: 1))
        #expect((text as NSString).substring(with: newlineStorageRange) == "\n")
        #expect(activeState.displayRange(forStorageRange: NSRange(location: targetStorageLocation, length: 0)) == NSRange(
            location: activeTargetDisplayLocation,
            length: 0
        ))
        let activeNewlineStorageRange = activeState.storageRange(forDisplayRange: NSRange(location: activeTargetDisplayLocation - 1, length: 1))
        #expect((text as NSString).substring(with: activeNewlineStorageRange) == "\n")
    }

    @Test func wysiwygDisplayStateShowsActiveInlineSourceMarkers() throws {
        let text = "Start **bold** *italic* ~~gone~~ [site](https://example.com) [[Node|alias]] `code` end"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let activeKinds: [MarkdownTokenKind] = [.bold, .italic, .strikethrough, .link, .wikiLink, .inlineCode]
        let activeIndices = Set(tokens.indices.filter { activeKinds.contains(tokens[$0].kind) })

        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: activeIndices
        )

        // `[[target|alias]]` renders as the alias; a revealed link shows its whole source.
        #expect(inactive.display == "Start bold italic gone site alias code end")
        #expect(active.display == "Start **bold** *italic* ~~gone~~ [site](https://example.com) [[Node|alias]] `code` end")
        #expect(active.display.contains("**bold**"))
        #expect(active.display.contains("*italic*"))
        #expect(active.display.contains("~~gone~~"))
        #expect(active.display.contains("[site](https://example.com)"))
        #expect(active.display.contains("[[Node|alias]]"))
        #expect(active.display.contains("`code`"))

        let edited = MarkdownDisplayService.makeStorageState(
            from: active.display.replacingOccurrences(of: "`code`", with: "`code2`"),
            previousState: active
        )
        #expect(edited.storage.contains("`code2`"))
        #expect(edited.display.contains("`code2`"))
    }

    @Test func wysiwygDisplayStateShowsActiveImageSourceMarkers() throws {
        let markdownImage = "![Alt](https://example.com/image.png)"
        let imageEmbed = "![[Diagram|11111111-2222-3333-4444-555555555555|120]]"
        let text = "Start \(markdownImage) \(imageEmbed) end"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let activeKinds: [MarkdownTokenKind] = [.image, .imageEmbed]
        let activeIndices = Set(tokens.indices.filter { activeKinds.contains(tokens[$0].kind) })

        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: activeIndices
        )

        let atom = MarkdownDisplayService.objectReplacementCharacter
        #expect(inactive.display == "Start \(atom) \(atom) end")
        #expect(active.display == text)
        #expect(active.display.contains(markdownImage))
        #expect(active.display.contains(imageEmbed))

        let edited = MarkdownDisplayService.makeStorageState(
            from: active.display.replacingOccurrences(of: "![Alt]", with: "![Caption]"),
            previousState: active
        )
        #expect(edited.storage.contains("![Caption](https://example.com/image.png)"))
    }

    @Test func wysiwygDisplayStateShowsActiveHeadingSource() throws {
        let text = "# **Title**"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let headingIndex = try #require(tokens.firstIndex { $0.kind == .heading })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex]
        )

        #expect(inactive.display == "Title")
        #expect(active.display == "# **Title**")
        #expect(active.storageRange(forDisplayRange: NSRange(location: 0, length: 1)) == NSRange(location: 0, length: 1))
    }

    @Test func wysiwygDisplayStateShowsActiveBlockQuoteSource() throws {
        let text = "> **Quote**"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let quoteIndex = try #require(tokens.firstIndex { $0.kind == .blockQuote })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [quoteIndex]
        )

        #expect(inactive.display == "Quote")
        #expect(active.display == "> **Quote**")
        #expect(active.storageRange(forDisplayRange: NSRange(location: 0, length: 1)) == NSRange(location: 0, length: 1))
    }

    @Test func wysiwygDisplayStateShowsActiveFencedCodeBlockSourceMarkers() throws {
        let text = "Before\n\n``` js\nlet value = 1\n```\n\nAfter"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )

        #expect(!inactive.display.contains("```"))
        #expect(active.display.contains("``` js"))
        #expect(active.display.contains("```"))
        #expect(active.activeTokenIndices == [codeIndex])
        #expect(active.storageRange(forDisplayRange: (active.display as NSString).range(of: "js")) == (text as NSString).range(of: "js"))

        let edited = MarkdownDisplayService.makeStorageState(
            from: active.display.replacingOccurrences(of: "js", with: "swift"),
            previousState: active
        )
        #expect(edited.storage.contains("``` swift"))
        #expect(edited.display.contains("``` swift"))
        #expect(edited.activeTokenIndices == [codeIndex])
    }

    @Test func wysiwygDisplayStateHidesStrikethroughMarkers() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "~~Strikethrough~~",
            mode: .wysiwyg
        )

        #expect(state.display == "Strikethrough")
        #expect(state.storageRange(forDisplayRange: NSRange(location: 0, length: 13)) == NSRange(location: 2, length: 13))
    }

    @Test func wysiwygDisplayStateHidesBlockQuoteMarkers() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "> Quote\n> second",
            mode: .wysiwyg
        )

        #expect(state.display == "Quote\nsecond")
        #expect(state.storageRange(forDisplayRange: NSRange(location: 0, length: 5)) == NSRange(location: 2, length: 5))
    }

    @Test func wysiwygDisplayStateUsesAtomForHorizontalRuleAtDocumentStart() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "---\n__Advertisement :)__",
            mode: .wysiwyg
        )
        let firstSegment = try #require(state.segments.first)

        #expect(state.display.hasPrefix(MarkdownDisplayService.objectReplacementCharacter + "\n"))
        #expect(firstSegment.displayRange == NSRange(location: 0, length: 1))
        #expect(firstSegment.storageRange == NSRange(location: 0, length: 3))
        #expect(firstSegment.kind == .atom(.horizontalRule))
    }

    @Test func wysiwygDisplayStateShowsActiveHorizontalRuleSourceForEditing() throws {
        let source = "Before\n\n---\n\nAfter"
        let tokens = MarkdownTokenizer.parseTokens(in: source)
        let ruleIndex = try #require(tokens.firstIndex { $0.kind == .horizontalRule })
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg,
            activeTokenIndices: [ruleIndex]
        )

        #expect(state.display.contains("---"))
        #expect(!state.display.contains(MarkdownDisplayService.objectReplacementCharacter))
        let ruleDisplayRange = (state.display as NSString).range(of: "---")
        #expect(ruleDisplayRange.location != NSNotFound)
        #expect(state.storageRange(forDisplayRange: NSRange(location: ruleDisplayRange.location, length: 0)) == NSRange(location: 8, length: 0))
    }

    @Test func wysiwygDisplayStateShowsActiveTaskListSource() throws {
        let text = "- [ ] Open task\n- [x] Done task"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let firstTaskIndex = try #require(tokens.firstIndex { $0.kind == .taskListItem })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [firstTaskIndex]
        )

        #expect(inactive.display == """
        \(MarkdownDisplayService.uncheckedTaskCharacter) Open task
        \(MarkdownDisplayService.checkedTaskCharacter) Done task
        """)
        #expect(active.display == """
        - [ ] Open task
        \(MarkdownDisplayService.checkedTaskCharacter) Done task
        """)
        #expect(!active.display.contains("[ x ]"))
        #expect(active.storageRange(forDisplayRange: NSRange(location: 0, length: 5)) == NSRange(location: 0, length: 5))
    }

    @Test func wysiwygDisplayStateKeepsActiveTableRendered() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let tableIndex = try #require(tokens.firstIndex { $0.kind == .table })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [tableIndex]
        )
        let sourceRevealed = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [tableIndex]
        )

        #expect(inactive.display == "\tName\tCount\n\tA\t1")
        #expect(active.display == inactive.display)
        #expect(!active.display.contains("| :--- | ----: |"))
        #expect(sourceRevealed.display.contains("| Name | Count |"))
        #expect(sourceRevealed.display.contains("| :--- | ----: |"))
    }

    @Test func wysiwygRenderedTableKeepsHTMLBreaksAsCellLineBreaks() {
        let text = """
        | Left | Center | Right |
        | --- | --- | --- |
        | one | two<br>three | four |
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(state.display.contains("\tone\ttwothree\tfour"))
        #expect(!state.display.contains("<br>"))
        #expect(state.display.components(separatedBy: "\n").count == 2)
    }

    @Test func wysiwygRenderedTableKeepsOverlongCellInSingleSourceRow() {
        let longCell = String(repeating: "abcdef", count: 20)
        let text = """
        | Name | Value |
        | --- | --- |
        | \(longCell) | ok |
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(!state.display.contains("…"))
        #expect(state.display.contains(longCell))
        #expect(state.display.components(separatedBy: "\n").count == 2)
        #expect(state.display.contains("\tok"))
    }

    @Test func wysiwygSourceRevealStylePlanPreservesTableSemanticsWithoutSourcePreview() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let tableToken = try #require(tokens.first { $0.kind == .table })
        let tableIndex = try #require(tokens.firstIndex { $0.kind == .table })
        let configuration = MarkdownCoreConfiguration(
            editingMode: .wysiwyg,
            sourcePreviews: .disabled
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [tableIndex],
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            tokens: tokens,
            configuration: configuration
        )
        let sourceDisplayRanges = state.displayRanges(intersectingStorageRange: tableToken.range)

        #expect(plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && plan.styles.contains(.table(.table))
        })
        #expect(plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && plan.styles.contains(.table(.columnLayout(columns: [
                MarkdownTableColumn(index: 0, alignment: .left),
                MarkdownTableColumn(index: 1, alignment: .right)
            ])))
        })
        #expect(plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && plan.styles.contains(.table(.delimiterRow))
        })
        #expect(!plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && (plan.styles.contains(.codeBlockBackground)
                || plan.styles.contains(.paragraph(.codeBlock)))
        })
    }

    @Test func stylePlannerPreservesWysiwygBlockStylesForActiveSourceReveal() throws {
        let text = """
        > Quote

        > [!NOTE] Helpful

        - Item
        - [x] Done
        """
        let document = MarkdownParsedDocument.parse(text)
        let activeKinds: Set<MarkdownTokenKind> = [.blockQuote, .callout, .listItem, .taskListItem]
        let activeIndices = Set(document.tokens.indices.filter { activeKinds.contains(document.tokens[$0].kind) })
        let plans = MarkdownStylePlanner.makePlan(
            document: document,
            activeTokenIndices: activeIndices,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let nsText = text as NSString
        let quoteRange = nsText.range(of: "> Quote")
        let calloutRange = nsText.range(of: "> [!NOTE] Helpful")
        let listRange = nsText.range(of: "- Item")
        let taskRange = nsText.range(of: "- [x] Done")

        #expect(plans.contains {
            NSIntersectionRange($0.range, quoteRange).length > 0
                && $0.styles.contains(.paragraph(.blockQuote(level: 1)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            NSIntersectionRange($0.range, calloutRange).length > 0
                && $0.styles.contains(.paragraph(.callout(kind: .note, level: 1)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            NSIntersectionRange($0.range, listRange).length > 0
                && $0.styles.contains(.paragraph(.list(indentLevel: 0, checked: nil)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            NSIntersectionRange($0.range, taskRange).length > 0
                && $0.styles.contains(.paragraph(.list(indentLevel: 0, checked: true)))
                && $0.styles.contains(.spellingSuppressed)
        })
        for range in [quoteRange, calloutRange, listRange, taskRange] {
            #expect(!plans.contains {
                NSIntersectionRange($0.range, range).length > 0
                    && ($0.styles.contains(.font(.code))
                        || $0.styles.contains(.paragraph(.codeBlock))
                        || $0.styles.contains(.codeBlockBackground))
            })
        }
        #expect(!plans.flatMap(\.styles).contains(.imageAttachment(.taskCheckbox(checked: true))))
    }

    @Test func wysiwygDisplayStateShowsActiveMermaidSource() throws {
        let text = """
        ```mermaid
        graph TD
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let mermaidIndex = try #require(tokens.firstIndex { $0.kind == .mermaidBlock })
        let inactive = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let active = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [mermaidIndex]
        )

        #expect(inactive.display == MarkdownDisplayService.objectReplacementCharacter)
        #expect(active.display == text)
        #expect(active.display.contains("```mermaid"))
    }

    @Test func sourceModeIgnoresSourcePreviewInsertionAndKeepsStorageVisible() throws {
        let text = """
        ![Alt](https://example.com/image.png)

        ```mermaid
        graph TD
        ```

        $$
        x + y
        $$

        | A | B |
        |---|---|
        | 1 | 2 |

        <div>HTML preview</div>
        """
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )

        #expect(state.storage == text)
        #expect(state.display == text)
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
        #expect(state.segments.allSatisfy {
            $0.kind == .text && $0.displayRange == $0.storageRange
        })
    }

    @Test func sourceModeIgnoresSourcePreviewPlacement() throws {
        let text = """
        | A | B |
        |---|---|
        | 1 | 2 |
        """
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: MarkdownSourcePreviewOptions(isEnabled: true, placement: .belowSource)
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )

        #expect(state.storage == text)
        #expect(state.display == text)
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
    }

    @Test func sourceModeIgnoresSourcePreviewLocalizedLabel() throws {
        let text = "![Alt](https://example.com/image.png)"
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: MarkdownSourcePreviewOptions(isEnabled: true, label: "预览")
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: configuration
        )

        #expect(state.display == text)
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
        #expect(!plans.contains { plan in
            plan.styles.contains {
                if case .imageAttachment(.sourcePreviewLabel("预览")) = $0 { return true }
                return false
            }
        })
    }

    @Test func sourceModeStylePlanKeepsMarkdownSourcePlain() throws {
        let text = "# Title\n\n**Bold** and `code`\n\n- Item"
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: configuration
        )
        let styles = plans.flatMap(\.styles)

        #expect(state.display == text)
        #expect(!styles.contains(.paragraph(.heading(level: 1))))
        #expect(!styles.contains(.font(.heading(level: 1))))
        #expect(!styles.contains(.headingMarker))
        #expect(!styles.contains(.font(.bold)))
        #expect(!styles.contains(.font(.code)))
        #expect(!styles.contains(.font(.hiddenMarker)))
    }

    @Test func sourceModePreviewNavigationLeavesSelectionUnchanged() throws {
        let text = """
        Intro

        ![Alt](https://example.com/image.png)
        """
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )
        let selection = NSRange(location: 1, length: 0)

        #expect(state.displaySelectionAvoidingSourcePreview(
            selection,
            direction: .down
        ) == selection)
        #expect(state.displaySelectionAvoidingSourcePreview(
            selection,
            direction: .up
        ) == selection)
    }

    @Test func wysiwygSourceRevealDoesNotShowSourcePreview() throws {
        let text = """
        | A | B |
        |---|---|
        | 1 | 2 |
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let tableIndex = try #require(tokens.firstIndex { $0.kind == .table })
        let configuration = MarkdownCoreConfiguration(
            editingMode: .wysiwyg,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [tableIndex],
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            tokens: tokens,
            configuration: configuration
        )

        #expect(state.display.hasPrefix("| A | B |"))
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
        #expect(!plans.contains {
            $0.styles.contains { style in
                if case .imageAttachment(.sourcePreviewLabel("Preview")) = style { return true }
                return false
            }
        })
        let sourceDisplayRanges = state.displayRanges(intersectingStorageRange: tokens[tableIndex].range)
        #expect(plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && plan.styles.contains {
                if case .table = $0 { return true }
                return false
            }
        })
        #expect(!plans.contains { plan in
            sourceDisplayRanges.contains { sourceRange in
                NSIntersectionRange(plan.range, sourceRange).length > 0
            } && (plan.styles.contains(.codeBlockBackground)
                || plan.styles.contains(.paragraph(.codeBlock)))
        })
    }

    @Test func sourcePreviewDisplayStateCanSuppressExplicitWysiwygSourceRevealPreview() throws {
        let cases: [(text: String, kind: MarkdownTokenKind, sourceProbe: String)] = [
            (
                """
                | A | B |
                |---|---|
                | 1 | 2 |
                """,
                .table,
                "| A | B |"
            ),
            (
                "![Alt](https://example.com/image.png)",
                .image,
                "![Alt](https://example.com/image.png)"
            ),
            (
                """
                ```swift
                let value = 1
                ```
                """,
                .codeBlock,
                "```swift"
            ),
            (
                """
                ```mermaid
                graph TD
                ```
                """,
                .mermaidBlock,
                "```mermaid"
            )
        ]
        let configuration = MarkdownCoreConfiguration(
            editingMode: .wysiwyg,
            sourcePreviews: .all
        )

        for item in cases {
            let tokens = MarkdownTokenizer.parseTokens(in: item.text)
            let tokenIndex = try #require(tokens.firstIndex { $0.kind == item.kind })
            let state = MarkdownDisplayService.makeDisplayState(
                from: item.text,
                mode: .wysiwyg,
                sourceRevealTokenIndices: [tokenIndex],
                sourcePreviewSuppressedTokenIndices: [tokenIndex],
                configuration: configuration
            )

            #expect(state.display.contains(item.sourceProbe))
            #expect(!state.containsSourcePreviews)
            #expect(state.sourcePreviewRequests.isEmpty)
        }
    }

    @Test func sourceModePreviewConfigurationDoesNotAddPreviewTableStyles() throws {
        let text = """
        | A | B |
        |---|---|
        | 1 | 2 |
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let tableToken = try #require(tokens.first { $0.kind == .table })
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            tokens: tokens,
            configuration: configuration
        )
        let tableDisplayRanges = state.displayRanges(intersectingStorageRange: tableToken.range)

        #expect(state.display == text)
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
        #expect(!plans.contains { $0.styles.contains(.sourcePreviewContainer) })
        #expect(!plans.contains { $0.styles.contains(.sourcePreviewContent) })
        #expect(!plans.contains { plan in
            tableDisplayRanges.contains { tableRange in
                NSIntersectionRange(plan.range, tableRange).length > 0
            } && plan.styles.contains(.font(.code))
                && plan.styles.contains(.codeBlockBackground)
                && plan.styles.contains(.paragraph(.codeBlock))
        })
    }

    @Test func sourceModePreviewConfigurationDoesNotAttachPreviewImages() throws {
        let text = "![Alt](https://example.com/image.png)"
        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration
        )
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: configuration
        )
        let roles = plans.flatMap(\.styles).compactMap { style -> ImageRole? in
            if case .imageAttachment(let role) = style { return role }
            return nil
        }

        #expect(state.display == text)
        #expect(!state.containsSourcePreviews)
        #expect(state.sourcePreviewRequests.isEmpty)
        #expect(!roles.contains {
            if case .sourcePreview = $0 { return true }
            return false
        })
        #expect(!roles.contains {
            if case .sourcePreviewLabel("Preview") = $0 { return true }
            return false
        })
        #expect(!plans.contains { plan in
            plan.styles.contains(.sourcePreviewContainer)
        })
        #expect(!plans.contains { plan in
            plan.styles.contains(.sourcePreviewContent)
        })
    }

    @Test func wysiwygDisplayStateNormalizesUnorderedListMarkers() {
        let source = "+ Parent\n  * Child\n57. Offset"
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg
        )

        #expect(state.display == "• Parent\n  ◦ Child\n57. Offset")
        #expect(state.storageRange(forDisplayRange: NSRange(location: 0, length: 2)) == NSRange(location: 0, length: 2))
        #expect(state.storageRange(forDisplayRange: NSRange(location: 11, length: 2)) == NSRange(location: 11, length: 2))
        #expect(state.storageRange(forDisplayRange: NSRange(location: 19, length: 4)) == NSRange(location: 19, length: 4))
    }

    @Test func wysiwygDisplayStateUsesHierarchicalUnorderedListMarkers() {
        let source = """
        + Parent
          - Child
            * Grandchild
        + Next
        """
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg
        )

        #expect(state.display == """
        • Parent
          ◦ Child
            ▪ Grandchild
        • Next
        """)
    }

    @Test func wysiwygDisplayStateRenumbersOrderedListMarkersForDisplay() {
        let source = """
        1. First
        1. Second
        """
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg
        )

        #expect(state.display == """
        1. First
        2. Second
        """)
    }

    @Test func wysiwygDisplayStateRespectsOrderedListStartOffsetsAfterTextBreaks() {
        let source = """
        Intro

        57. Offset
        1. Next
        """
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg
        )

        #expect(state.display == """
        Intro

        57. Offset
        58. Next
        """)
    }

    @Test func wysiwygDisplayStateNormalizesMixedListSample() {
        let source = """
        Lists

        Unordered

        + Create a list by starting a line with `+`, `-`, or `*`
        + Sub-lists are made by indenting 2 spaces:
          - Marker character change forces new list start:
            * Ac tristique libero volutpat at
            + Facilisis in pretium nisl aliquet
            - Nulla volutpat aliquam velit
        + Very easy!

        Ordered

        1. Lorem ipsum dolor sit amet
        2. Consectetur adipiscing elit
        3. Integer molestie lorem at massa


        1. You can use sequential numbers...
        1. ...or keep all the numbers as `1.`

        Start numbering with offset:

        57. foo
        1. bar
        """
        let state = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg
        )

        #expect(state.display == """
        Lists

        Unordered

        • Create a list by starting a line with +, -, or *
        • Sub-lists are made by indenting 2 spaces:
          ◦ Marker character change forces new list start:
            ▪ Ac tristique libero volutpat at
            ▪ Facilisis in pretium nisl aliquet
            ▪ Nulla volutpat aliquam velit
        • Very easy!

        Ordered

        1. Lorem ipsum dolor sit amet
        2. Consectetur adipiscing elit
        3. Integer molestie lorem at massa


        4. You can use sequential numbers...
        5. ...or keep all the numbers as 1.

        Start numbering with offset:

        57. foo
        58. bar
        """)
    }

    @Test func wysiwygDisplayStateUsesAtomicSegmentsForEmbedsAndTaskCheckboxes() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "- [x] done\n![[Image|320]]\n$x^2$\n```mermaid\ngraph TD\n```",
            mode: .wysiwyg
        )

        #expect(state.display.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(state.display.contains(MarkdownDisplayService.objectReplacementCharacter))
        #expect(state.segments.contains { segment in
            segment.kind == .atom(.taskCheckbox(checked: true))
        })
        #expect(state.segments.contains { segment in
            if case .atom(.embeddedImage(let request)) = segment.kind {
                return request.name == "Image" && request.requestedWidth == 320
            }
            return false
        })
        #expect(state.segments.contains { segment in
            segment.kind == .atom(.latexInline)
        })
        #expect(state.segments.contains { segment in
            if case .atom(.mermaidDiagram(let request)) = segment.kind {
                return request.source == "graph TD"
            }
            return false
        })
    }

    @Test func wysiwygDisplayStateUsesCheckboxAsTaskListMarker() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "- [ ] Open task\n- [x] Done task",
            mode: .wysiwyg
        )

        #expect(state.display == """
        \(MarkdownDisplayService.uncheckedTaskCharacter) Open task
        \(MarkdownDisplayService.checkedTaskCharacter) Done task
        """)
        #expect(state.storageRange(forDisplayRange: NSRange(location: 0, length: 1)) == NSRange(location: 2, length: 3))
        #expect(state.storageRange(forDisplayRange: NSRange(location: 12, length: 1)) == NSRange(location: 18, length: 3))
    }

    @Test func wysiwygStorageStateMapsTaskCheckboxGlyphTogglesBackToMarkdownMarkers() {
        let initial = MarkdownDisplayService.makeDisplayState(
            from: "- [ ] todo",
            mode: .wysiwyg
        )
        let editedDisplay = initial.display.replacingOccurrences(
            of: MarkdownDisplayService.uncheckedTaskCharacter,
            with: MarkdownDisplayService.checkedTaskCharacter
        )

        let edited = MarkdownDisplayService.makeStorageState(
            from: editedDisplay,
            previousState: initial
        )

        #expect(edited.storage == "- [x] todo")
        #expect(edited.display == "\(MarkdownDisplayService.checkedTaskCharacter) todo")
    }

    @Test func wysiwygStorageStateDeletesObjectAtomsWithoutLeakingPlaceholder() throws {
        let cases = [
            (
                source: "Before ![Alt](https://example.com/image.png) After",
                deletedSource: "![Alt](https://example.com/image.png)"
            ),
            (
                source: "Before ![[Diagram|11111111-2222-3333-4444-555555555555|120]] After",
                deletedSource: "![[Diagram|11111111-2222-3333-4444-555555555555|120]]"
            ),
            (
                source: "Before\n\n```mermaid\ngraph TD\n```\n\nAfter",
                deletedSource: "```mermaid"
            ),
            (
                source: "Before\n\n---\n\nAfter",
                deletedSource: "---"
            )
        ]

        for (source, deletedSource) in cases {
            let initial = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
            let atomRange = (initial.display as NSString).range(of: MarkdownDisplayService.objectReplacementCharacter)
            try #require(atomRange.location != NSNotFound)

            let editedDisplay = (initial.display as NSString).replacingCharacters(in: atomRange, with: "")
            let edited = MarkdownDisplayService.makeStorageState(
                from: editedDisplay,
                previousState: initial
            )

            #expect(!edited.storage.contains(MarkdownDisplayService.objectReplacementCharacter))
            #expect(!edited.storage.contains(deletedSource))
            #expect(!edited.display.contains(MarkdownDisplayService.objectReplacementCharacter))
        }
    }

    @Test func wysiwygStorageStatePreservesObjectAtomSourceWhenReplacementStillContainsPlaceholder() throws {
        let source = "Before ![Alt](https://example.com/image.png) After"
        let initial = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let atomRange = (initial.display as NSString).range(of: MarkdownDisplayService.objectReplacementCharacter)
        try #require(atomRange.location != NSNotFound)

        let editedDisplay = (initial.display as NSString).replacingCharacters(
            in: atomRange,
            with: "X\(MarkdownDisplayService.objectReplacementCharacter)Y"
        )
        let edited = MarkdownDisplayService.makeStorageState(
            from: editedDisplay,
            previousState: initial
        )

        #expect(edited.storage == "Before X![Alt](https://example.com/image.png)Y After")
        #expect(!edited.storage.contains(MarkdownDisplayService.objectReplacementCharacter))
    }

    @Test func taskEditingRulesToggleTaskCheckboxes() throws {
        let text = "- [ ] todo\n- [x] done"
        let nsText = text as NSString

        let checkedEdit = try #require(MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: text,
            selectedRange: nsText.range(of: "todo")
        ))
        #expect(checkedEdit.range == nsText.range(of: "[ ]"))
        #expect(checkedEdit.replacement == "[x]")
        #expect(nsText.replacingCharacters(in: checkedEdit.range, with: checkedEdit.replacement) == "- [x] todo\n- [x] done")

        let uncheckedEdit = try #require(MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: text,
            selectedRange: nsText.range(of: "done")
        ))
        #expect(uncheckedEdit.range == nsText.range(of: "[x]"))
        #expect(uncheckedEdit.replacement == "[ ]")

        let uncheckedAvailability = MarkdownTaskEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "todo")
        )
        #expect(uncheckedAvailability.canToggle)
        #expect(uncheckedAvailability.isChecked == false)

        let checkedAvailability = MarkdownTaskEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "done")
        )
        #expect(checkedAvailability.canToggle)
        #expect(checkedAvailability.isChecked == true)

        #expect(MarkdownTaskEditingRules.availability(
            for: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .none)
        #expect(MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == nil)
    }

    @Test func taskEditingRulesToggleOrderedTaskCheckboxesThroughMarkupTree() throws {
        let text = "1. [ ] todo\n2. plain"
        let nsText = text as NSString

        let edit = try #require(MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: text,
            selectedRange: nsText.range(of: "todo")
        ))

        #expect(edit.range == nsText.range(of: "[ ]"))
        #expect(edit.replacement == "[x]")
        #expect(MarkdownTaskEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "todo")
        ) == MarkdownTaskCheckboxAvailability(canToggle: true, isChecked: false))
        #expect(MarkdownTaskEditingRules.toggleCheckboxEdit(
            for: text,
            selectedRange: nsText.range(of: "plain")
        ) == nil)
    }

    @Test func wysiwygDisplayStateHidesFootnoteReferenceMarkers() {
        let initial = MarkdownDisplayService.makeDisplayState(
            from: "See [^note].\n\n[^note]: Footnote body",
            mode: .wysiwyg
        )

        #expect(initial.display == "See note.\n\n[^note]: Footnote body")
        #expect(initial.storageRange(forDisplayRange: NSRange(location: 4, length: 4)) == NSRange(location: 6, length: 4))

        let edited = MarkdownDisplayService.makeStorageState(
            from: "See other.\n\n[^note]: Footnote body",
            previousState: initial
        )

        #expect(edited.storage == "See [^other].\n\n[^note]: Footnote body")
        #expect(edited.display == "See other.\n\n[^note]: Footnote body")
    }

    @Test func wysiwygDisplayStateProjectsTablesAsEditableCells() {
        let source = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let initial = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)

        #expect(initial.display == "\tName\tCount\n\tA\t1")
        #expect(initial.storageRange(forDisplayRange: NSRange(location: 6, length: 5)) == NSRange(location: 9, length: 5))

        let edited = MarkdownDisplayService.makeStorageState(
            from: "\tName\tTotal\n\tA\t1",
            previousState: initial
        )

        #expect(edited.storage.contains("| Name | Total |"))
        #expect(edited.display == "\tName\tTotal\n\tA\t1")
    }

    @Test func markupParserParsesIndentedCodeBlocks() throws {
        let source = """
        Intro

            // Some comments
            line 1 of code
            line 2 of code

        After
        """
        let document = MarkdownMarkupParser.parse(source)
        let codeNode = try #require(document.firstDescendant {
            if case .codeBlock(let language) = $0.kind {
                return language == nil
                    && (source as NSString).substring(with: $0.range).contains("// Some comments")
            }
            return false
        })
        let token = try #require(MarkdownTokenizer.parseTokens(in: source).first {
            $0.kind == .codeBlock && $0.range == codeNode.range
        })
        let state = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let display = state.display as NSString
        let codeRange = display.range(of: "// Some comments\nline 1 of code\nline 2 of code")
        let plans = MarkdownStylePlanner.makePlan(displayState: state, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(token.markerRanges.count == 3)
        #expect(codeNode.markerRanges.count == 3)
        #expect(codeRange.location != NSNotFound)
        #expect(!state.display.contains("    // Some comments"))
        #expect(plans.contains {
            NSIntersectionRange($0.range, codeRange).length > 0
                && $0.styles.contains(.paragraph(.codeBlock))
                && $0.styles.contains(.codeBlockBackground)
        })
    }

    @Test func stylePlannerProjectsSourcePlansIntoWysiwygDisplayCoordinates() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "# Title\n\n**bold** and [site](https://example.com)",
            mode: .wysiwyg
        )
        let plans = MarkdownStylePlanner.makePlan(displayState: state, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 5)
                && $0.styles.contains(.font(.heading(level: 1)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 7, length: 4)
                && $0.styles.contains(.font(.bold))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 16, length: 4)
                && $0.styles.contains { style in
                    if case .link(let url) = style {
                        return url?.absoluteString == "https://example.com"
                    }
                    return false
                }
        })
    }

    @Test func stylePlannerEmitsBlockQuoteParagraphAndMarkerStyles() {
        let text = "> Quote"
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 7)
                && $0.styles.contains(.paragraph(.blockQuote(level: 1)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 2)
                && $0.styles.contains(.mutedText)
        })
    }

    @Test func wysiwygDisplayStateUsesAtomsForStandardMarkdownImagesAndHidesDefinitions() {
        let text = """
        ![Minion](https://octodex.github.com/images/minion.png)
        ![Alt text][id]

        [id]: https://octodex.github.com/images/dojocat.jpg "The Dojocat"
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let atoms = state.segments.compactMap { segment -> MarkdownDisplayAtomRole? in
            if case .atom(let role) = segment.kind { return role }
            return nil
        }

        #expect(atoms.count == 2)
        #expect(!state.display.contains("[id]:"))
        #expect(atoms.contains {
            if case .markdownImage(let request) = $0 {
                return request.altText == "Minion"
                    && request.source == "https://octodex.github.com/images/minion.png"
            }
            return false
        })
        #expect(atoms.contains {
            if case .markdownImage(let request) = $0 {
                return request.altText == "Alt text"
                    && request.source == "https://octodex.github.com/images/dojocat.jpg"
                    && request.title == "The Dojocat"
            }
            return false
        })
    }

    @Test func stylePlannerEmitsStandardMarkdownImageAttachments() {
        let text = """
        ![Minion](https://octodex.github.com/images/minion.png)
        ![Alt text][id]

        [id]: https://octodex.github.com/images/dojocat.jpg "The Dojocat"
        """
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let imageStyles = plans.flatMap(\.styles).compactMap { style -> MarkdownImageRequest? in
            if case .imageAttachment(.markdownImage(let request)) = style {
                return request
            }
            return nil
        }

        #expect(imageStyles.count == 2)
        #expect(imageStyles.contains {
            $0.altText == "Minion"
                && $0.source == "https://octodex.github.com/images/minion.png"
        })
        #expect(imageStyles.contains {
            $0.altText == "Alt text"
                && $0.source == "https://octodex.github.com/images/dojocat.jpg"
                && $0.title == "The Dojocat"
        })
    }

    @Test func blockQuoteBarRunsMergeAdjacentParagraphRangesWithoutCrossingBlankLines() {
        let text = "> one\n> two\n\n> three"
        let runs = [
            MarkdownBlockQuoteRun(range: NSRange(location: 0, length: 6), level: 1),
            MarkdownBlockQuoteRun(range: NSRange(location: 6, length: 6), level: 1),
            MarkdownBlockQuoteRun(range: NSRange(location: 13, length: 7), level: 1)
        ]

        let merged = MarkdownBlockQuoteRunMerging.visualBarRuns(from: runs, in: text)

        #expect(merged == [
            MarkdownBlockQuoteBarRun(range: NSRange(location: 0, length: 12), depth: 1),
            MarkdownBlockQuoteBarRun(range: NSRange(location: 13, length: 7), depth: 1)
        ])
    }

    @Test func blockQuoteBarRunsMergeLineRangesWithoutTerminators() {
        let text = "> one\n> two\n\n> three"
        let runs = [
            MarkdownBlockQuoteRun(range: NSRange(location: 0, length: 5), level: 1),
            MarkdownBlockQuoteRun(range: NSRange(location: 6, length: 5), level: 1),
            MarkdownBlockQuoteRun(range: NSRange(location: 13, length: 7), level: 1)
        ]

        let merged = MarkdownBlockQuoteRunMerging.visualBarRuns(from: runs, in: text)

        #expect(merged == [
            MarkdownBlockQuoteBarRun(range: NSRange(location: 0, length: 11), depth: 1),
            MarkdownBlockQuoteBarRun(range: NSRange(location: 13, length: 7), depth: 1)
        ])
    }

    @Test func blockQuoteBarRunsKeepOuterDepthContinuousAcrossNestedQuotes() {
        let text = "> one\n>> two\n> three"
        let runs = [
            MarkdownBlockQuoteRun(range: NSRange(location: 0, length: 6), level: 1),
            MarkdownBlockQuoteRun(range: NSRange(location: 6, length: 7), level: 2),
            MarkdownBlockQuoteRun(range: NSRange(location: 13, length: 7), level: 1)
        ]

        let merged = MarkdownBlockQuoteRunMerging.visualBarRuns(from: runs, in: text)

        #expect(merged == [
            MarkdownBlockQuoteBarRun(range: NSRange(location: 0, length: 20), depth: 1),
            MarkdownBlockQuoteBarRun(range: NSRange(location: 6, length: 7), depth: 2)
        ])
    }

    @Test func stylePlannerEmitsUnderscoreEmphasisAndStrikethroughStyles() {
        let text = "__bold__ _italic_ ***both*** ~~strike~~"
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 2, length: 4)
                && $0.styles.contains(.font(.bold))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 10, length: 6)
                && $0.styles.contains(.font(.italic))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 21, length: 4)
                && $0.styles.contains(.font(.boldItalic))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 31, length: 6)
                && $0.styles.contains(.strikethrough)
        })
    }

    @Test func stylePlannerDoesNotHideActiveInlineSourceMarkers() throws {
        let text = "__bold__ _italic_ ~~strike~~"
        let document = MarkdownParsedDocument.parse(text)
        let activeKinds: [MarkdownTokenKind] = [.bold, .italic, .strikethrough]
        let activeIndices = Set(document.tokens.indices.filter { activeKinds.contains(document.tokens[$0].kind) })
        let plans = MarkdownStylePlanner.makePlan(
            document: document,
            activeTokenIndices: activeIndices,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )

        let markerRanges = [
            NSRange(location: 0, length: 2),
            NSRange(location: 6, length: 2),
            NSRange(location: 9, length: 1),
            NSRange(location: 16, length: 1),
            NSRange(location: 18, length: 2),
            NSRange(location: 26, length: 2)
        ]

        for markerRange in markerRanges {
            #expect(plans.contains {
                $0.range == markerRange
                    && $0.styles.contains(.mutedText)
                    && !$0.styles.contains(.font(.hiddenMarker))
            })
        }
    }

    @Test func stylePlannerEmitsRegularListParagraphAndMarkerStyles() {
        let text = "+ Parent\n  * Child\n57. Offset"
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 8)
                && $0.styles.contains(.paragraph(.list(indentLevel: 0, checked: nil)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 9, length: 9)
                && $0.styles.contains(.paragraph(.list(indentLevel: 1, checked: nil)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 19, length: 10)
                && $0.styles.contains(.paragraph(.list(indentLevel: 0, checked: nil)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 2)
                && $0.styles.contains(.mutedText)
                && !$0.styles.contains(.font(.hiddenMarker))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 11, length: 2)
                && $0.styles.contains(.mutedText)
                && !$0.styles.contains(.font(.hiddenMarker))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 19, length: 4)
                && $0.styles.contains(.mutedText)
                && !$0.styles.contains(.font(.hiddenMarker))
        })
    }

    @Test func stylePlannerEmitsHorizontalRuleStyleAtDocumentStart() {
        let text = "---\nBody"
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 3)
                && $0.styles.contains(.horizontalRule)
                && $0.styles.contains(.font(.hiddenMarker))
                && $0.styles.contains(.spellingSuppressed)
        })
    }

    @Test func stylePlannerDoesNotHideActiveHorizontalRuleSource() throws {
        let text = "---\nBody"
        let document = MarkdownParsedDocument.parse(text)
        let ruleIndex = try #require(document.tokens.firstIndex { $0.kind == .horizontalRule })
        let plans = MarkdownStylePlanner.makePlan(
            document: document,
            activeTokenIndices: [ruleIndex],
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )

        #expect(!plans.contains {
            $0.range == NSRange(location: 0, length: 3)
                && $0.styles.contains(.horizontalRule)
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 4)
                && $0.styles.contains(.codeBlockBackground)
                && $0.styles.contains(.paragraph(.codeBlock))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 3)
                && $0.styles.contains(.font(.code))
                && $0.styles.contains(.spellingSuppressed)
        })
    }

    @Test func stylePlannerHighlightsActiveWYSIWYGSourceRevealBlocks() throws {
        let text = """
        # Title

        - [x] Done

        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let document = MarkdownParsedDocument.parse(text)
        let activeKinds: Set<MarkdownTokenKind> = [.heading, .taskListItem, .table]
        let activeIndices = Set(document.tokens.indices.filter { activeKinds.contains(document.tokens[$0].kind) })
        let plans = MarkdownStylePlanner.makePlan(
            document: document,
            activeTokenIndices: activeIndices,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let nsText = text as NSString
        let headingRange = nsText.range(of: "# Title")
        let taskRange = nsText.range(of: "- [x] Done")
        let tableRange = nsText.range(of: "| Name | Count |")

        #expect(plans.contains {
            NSIntersectionRange($0.range, headingRange).length > 0
                && $0.styles.contains(.paragraph(.heading(level: 1)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            NSIntersectionRange($0.range, headingRange).length > 0
                && $0.styles.contains(.font(.heading(level: 1)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(plans.contains {
            $0.range == NSRange(location: headingRange.location, length: 1)
                && $0.styles.contains(.headingMarker)
                && $0.styles.contains(.font(.heading(level: 1)))
        })
        #expect(!plans.contains {
            NSIntersectionRange($0.range, headingRange).length > 0
                && ($0.styles.contains(.font(.code))
                    || $0.styles.contains(.paragraph(.codeBlock))
                    || $0.styles.contains(.codeBlockBackground))
        })

        #expect(plans.contains {
            NSIntersectionRange($0.range, taskRange).length > 0
                && $0.styles.contains(.paragraph(.list(indentLevel: 0, checked: true)))
                && $0.styles.contains(.spellingSuppressed)
        })
        #expect(!plans.contains {
            NSIntersectionRange($0.range, taskRange).length > 0
                && ($0.styles.contains(.font(.code))
                    || $0.styles.contains(.paragraph(.codeBlock))
                    || $0.styles.contains(.codeBlockBackground))
        })

        #expect(!plans.flatMap(\.styles).contains(.imageAttachment(.taskCheckbox(checked: true))))
        #expect(plans.contains {
            NSIntersectionRange($0.range, tableRange).length > 0
                && $0.styles.contains(.table(.table))
        })
        #expect(plans.flatMap(\.styles).contains(.table(.delimiterRow)))
    }

    @Test func stylePlannerProjectsFootnoteLinksIntoWysiwygDisplayCoordinates() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "See [^note].\n\n[^note]: Body",
            mode: .wysiwyg
        )
        let plans = MarkdownStylePlanner.makePlan(displayState: state, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(plans.contains {
            $0.range == NSRange(location: 4, length: 4)
                && $0.styles.contains { style in
                    if case .link(let url) = style {
                        return url?.scheme == "markdownengine-footnote"
                            && url?.host == "note"
                    }
                    return false
                }
        })
        #expect(!plans.contains { $0.range.location == 4 && $0.range.length > 4 })
    }

    @Test func stylePlannerProjectsTablePlanIntoWysiwygDisplayCoordinates() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| :--- | ----: |\n| A | 1 |",
            mode: .wysiwyg
        )
        let plans = MarkdownStylePlanner.makePlan(displayState: state, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(state.display == "\tName\tCount\n\tA\t1")
        #expect(plans.flatMap(\.styles).contains(.table(.columnLayout(columns: [
            MarkdownTableColumn(index: 0, alignment: .left),
            MarkdownTableColumn(index: 1, alignment: .right)
        ]))))
        #expect(plans.contains {
            $0.range == NSRange(location: 1, length: 4)
                && $0.styles.contains(.table(.table))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 1, length: 4)
                && $0.styles.contains(.table(.headerCell(column: 0, alignment: .left)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 6, length: 5)
                && $0.styles.contains(.table(.table))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 6, length: 5)
                && $0.styles.contains(.table(.headerCell(column: 1, alignment: .right)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 13, length: 1)
                && $0.styles.contains(.table(.bodyCell(row: 1, column: 0, alignment: .left)))
        })
        #expect(plans.contains {
            $0.range == NSRange(location: 15, length: 1)
                && $0.styles.contains(.table(.bodyCell(row: 1, column: 1, alignment: .right)))
        })
        #expect(!plans.flatMap(\.styles).contains(.font(.code)))
    }

    @Test func tableEditingRulesNavigateAcrossCells() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let nsText = text as NSString
        let nameRange = nsText.range(of: "Name")
        let countRange = nsText.range(of: "Count")
        let aRange = nsText.range(of: "A")
        let oneRange = nsText.range(of: "1")

        #expect(try #require(MarkdownTableEditingRules.nextCellEdit(
            for: text,
            selectedRange: NSRange(location: NSMaxRange(nameRange), length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: NSMaxRange(nameRange), length: 0),
            replacement: "",
            selectedRange: countRange
        ))

        #expect(try #require(MarkdownTableEditingRules.nextCellEdit(
            for: text,
            selectedRange: countRange
        )) == MarkdownTextEdit(
            range: NSRange(location: countRange.location, length: 0),
            replacement: "",
            selectedRange: aRange
        ))

        #expect(try #require(MarkdownTableEditingRules.previousCellEdit(
            for: text,
            selectedRange: oneRange
        )) == MarkdownTextEdit(
            range: NSRange(location: oneRange.location, length: 0),
            replacement: "",
            selectedRange: aRange
        ))

        #expect(MarkdownTableEditingRules.previousCellEdit(for: text, selectedRange: nameRange) == nil)

        let bodyRowRange = nsText.range(of: "| A    |     1 |")
        let appendEdit = try #require(MarkdownTableEditingRules.nextCellEdit(
            for: text,
            selectedRange: oneRange
        ))
        #expect(appendEdit.range == NSRange(location: NSMaxRange(bodyRowRange), length: 0))
        #expect(appendEdit.replacement == "\n|  |  |")
        #expect(appendEdit.selectedRange == NSRange(location: NSMaxRange(bodyRowRange) + 4, length: 0))
    }

    @Test func tableEditingRulesInsertCellSoftBreakInsideCurrentCell() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        """
        let nsText = text as NSString
        let aRange = nsText.range(of: "A")
        let edit = try #require(MarkdownTableEditingRules.insertCellSoftBreakEdit(
            for: text,
            selectedRange: NSRange(location: NSMaxRange(aRange), length: 0)
        ))

        #expect(edit.range == NSRange(location: NSMaxRange(aRange), length: 0))
        #expect(edit.replacement == "<br>")
        #expect(edit.selectedRange == NSRange(location: NSMaxRange(aRange) + 4, length: 0))
    }

    @Test func tableEditingRulesInsertRowsBelowCurrentCell() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |
        | B    |     2 |
        """
        let nsText = text as NSString
        let oneRange = nsText.range(of: "1")
        let firstBodyRowRange = nsText.range(of: "| A    |     1 |")

        let edit = try #require(MarkdownTableEditingRules.insertRowBelowEdit(
            for: text,
            selectedRange: oneRange
        ))

        #expect(edit.range == NSRange(location: NSMaxRange(firstBodyRowRange), length: 0))
        #expect(edit.replacement == "\n|  |  |")
        #expect(edit.selectedRange == NSRange(location: NSMaxRange(firstBodyRowRange) + 7, length: 0))

        let headerRange = nsText.range(of: "Name")
        let headerEdit = try #require(MarkdownTableEditingRules.insertRowBelowEdit(
            for: text,
            selectedRange: headerRange
        ))
        let delimiterRange = nsText.range(of: "| :--- | ----: |")

        #expect(headerEdit.range == NSRange(location: NSMaxRange(delimiterRange), length: 0))
        #expect(headerEdit.selectedRange == NSRange(location: NSMaxRange(delimiterRange) + 4, length: 0))
    }

    @Test func tableEditingRulesInsertRowsAboveAndDeleteRows() throws {
        let text = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        | B | 2 |
        """
        let nsText = text as NSString
        let twoRange = nsText.range(of: "2")
        let bRowRange = nsText.range(of: "| B | 2 |")

        let insertAbove = try #require(MarkdownTableEditingRules.insertRowAboveEdit(
            for: text,
            selectedRange: twoRange
        ))

        #expect(insertAbove.range == NSRange(location: bRowRange.location, length: 0))
        #expect(insertAbove.replacement == "|  |  |\n")
        #expect(insertAbove.selectedRange == NSRange(location: bRowRange.location + 6, length: 0))

        let headerEdit = try #require(MarkdownTableEditingRules.insertRowAboveEdit(
            for: text,
            selectedRange: nsText.range(of: "Name")
        ))
        let delimiterRange = nsText.range(of: "| --- | --- |")
        #expect(headerEdit.range == NSRange(location: NSMaxRange(delimiterRange), length: 0))

        let oneRange = nsText.range(of: "1")
        let aRowRange = nsText.range(of: "| A | 1 |")
        let deleteRow = try #require(MarkdownTableEditingRules.deleteRowEdit(
            for: text,
            selectedRange: oneRange
        ))

        #expect(deleteRow.range == NSRange(location: aRowRange.location - 1, length: aRowRange.length + 1))
        #expect(deleteRow.replacement == "")
        #expect(deleteRow.selectedRange == NSRange(
            location: twoRange.location - deleteRow.range.length,
            length: twoRange.length
        ))
        #expect(MarkdownTableEditingRules.deleteRowEdit(for: text, selectedRange: nsText.range(of: "Name")) == nil)
    }

    @Test func tableEditingRulesDeleteEmptyBodyRows() throws {
        let text = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        |  |  |
        | B | 2 |
        """
        let token = try #require(MarkdownTokenizer.parseTokens(in: text).first { $0.kind == .table })
        let structure = try #require(MarkdownTokenizer.tableStructure(from: token, in: text))
        let emptyRow = try #require(structure.rows.first { $0.index == 2 })
        let nextRow = try #require(structure.rows.first { $0.index == 3 })
        let emptyCellRange = try #require(emptyRow.cells.first?.contentRange)
        let nextCellRange = try #require(nextRow.cells.first?.contentRange)

        let edit = try #require(MarkdownTableEditingRules.deleteEmptyRowEdit(
            for: text,
            selectedRange: emptyCellRange
        ))

        #expect(edit.range == NSRange(location: emptyRow.range.location - 1, length: emptyRow.range.length + 1))
        #expect(edit.replacement == "")
        #expect(edit.selectedRange == NSRange(
            location: nextCellRange.location - edit.range.length,
            length: nextCellRange.length
        ))

        #expect(MarkdownTableEditingRules.deleteEmptyRowEdit(
            for: text,
            selectedRange: (text as NSString).range(of: "A")
        ) == nil)
    }

    @Test func tableEditingRulesInsertAndDeleteColumns() throws {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A | 1 |
        """
        let nsText = text as NSString
        let nameRange = nsText.range(of: "Name")

        let insertEdit = try #require(MarkdownTableEditingRules.insertColumnAfterEdit(
            for: text,
            selectedRange: nameRange
        ))
        let inserted = nsText.replacingCharacters(in: insertEdit.range, with: insertEdit.replacement)
        let insertedToken = try #require(MarkdownTokenizer.parseTokens(in: inserted).first { $0.kind == .table })
        let insertedStructure = try #require(MarkdownTokenizer.tableStructure(from: insertedToken, in: inserted))
        let insertedHeaderRow = try #require(insertedStructure.rows.first)
        let insertedHeaderCell = try #require(insertedHeaderRow.cells.first { $0.columnIndex == 1 })

        #expect(insertEdit.replacement == """
        | Name |  | Count |
        | :--- | --- | ---: |
        | A |  | 1 |
        """)
        #expect(insertedStructure.columns.map(\.alignment) == [.left, .none, .right])
        #expect(insertEdit.selectedRange == insertedHeaderCell.contentRange)

        let deleteEdit = try #require(MarkdownTableEditingRules.deleteColumnEdit(
            for: inserted,
            selectedRange: insertedHeaderCell.contentRange
        ))
        let deleted = (inserted as NSString).replacingCharacters(in: deleteEdit.range, with: deleteEdit.replacement)
        let deletedToken = try #require(MarkdownTokenizer.parseTokens(in: deleted).first { $0.kind == .table })
        let deletedStructure = try #require(MarkdownTokenizer.tableStructure(from: deletedToken, in: deleted))
        let deletedHeaderRow = try #require(deletedStructure.rows.first)
        let selectedCell = try #require(deletedHeaderRow.cells.first { $0.columnIndex == 1 })

        #expect(deleted == """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """)
        #expect(deleteEdit.selectedRange == selectedCell.contentRange)
        #expect(MarkdownTableEditingRules.deleteColumnEdit(for: "| Only |\n| --- |", selectedRange: NSRange(location: 2, length: 4)) == nil)
    }

    @Test func tableEditingRulesCompleteHeaderOnReturn() throws {
        let text = "Intro\n\n| Name | Count |"
        let nsText = text as NSString
        let edit = try #require(MarkdownTableEditingRules.completeTableHeaderEdit(
            for: text,
            selectedRange: NSRange(location: nsText.length, length: 0)
        ))
        let completed = nsText.replacingCharacters(in: edit.range, with: edit.replacement)

        #expect(edit.replacement == "\n| --- | --- |\n|  |  |")
        #expect(completed == """
        Intro

        | Name | Count |
        | --- | --- |
        |  |  |
        """)
        #expect(edit.selectedRange == NSRange(location: nsText.length + ("\n| --- | --- |\n| " as NSString).length, length: 0))

        let alreadyCompleted = "| Name | Count |\n| --- | --- |\n| A | 1 |"
        #expect(MarkdownTableEditingRules.completeTableHeaderEdit(
            for: alreadyCompleted,
            selectedRange: NSRange(location: ("| Name | Count |" as NSString).length, length: 0)
        ) == nil)
    }

    @Test func typingRulesCompleteTableHeaderOnReturn() throws {
        let text = "| First | Second |"
        let edit = try #require(MarkdownTypingRules.edit(
            for: text,
            affectedRange: NSRange(location: (text as NSString).length, length: 0),
            replacement: "\n"
        ))

        #expect(edit.replacement == "\n| --- | --- |\n|  |  |")

        let codeBlock = "```\n| First | Second |"
        #expect(MarkdownTypingRules.edit(
            for: codeBlock,
            affectedRange: NSRange(location: (codeBlock as NSString).length, length: 0),
            replacement: "\n"
        ) == nil)
    }

    @Test func tableEditingRulesInsertColumnBeforeAndResizeTables() throws {
        let text = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        let nsText = text as NSString
        let countRange = nsText.range(of: "Count")

        let insertBefore = try #require(MarkdownTableEditingRules.insertColumnBeforeEdit(
            for: text,
            selectedRange: countRange
        ))
        #expect(insertBefore.replacement == """
        | Name |  | Count |
        | :--- | --- | ---: |
        | A |  | 1 |
        """)
        let inserted = nsText.replacingCharacters(in: insertBefore.range, with: insertBefore.replacement)
        #expect((inserted as NSString).substring(with: insertBefore.selectedRange).isEmpty)

        let resize = try #require(MarkdownTableEditingRules.resizeTableEdit(
            for: text,
            selectedRange: nsText.range(of: "A"),
            columnCount: 3,
            bodyRowCount: 2
        ))
        #expect(resize.replacement == """
        | Name | Count |  |
        | :--- | ---: | --- |
        | A | 1 |  |
        |  |  |  |
        """)
        let resized = nsText.replacingCharacters(in: resize.range, with: resize.replacement)
        let resizedToken = try #require(MarkdownTokenizer.parseTokens(in: resized).first { $0.kind == .table })
        let resizedStructure = try #require(MarkdownTokenizer.tableStructure(from: resizedToken, in: resized))
        #expect(resizedStructure.columns.map(\.alignment) == [.left, .right, .none])
        #expect(resizedStructure.rows.count == 3)
    }

    @Test func tableEditingRulesMoveRowsAndColumns() throws {
        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        | B | 2 |
        | C | 3 |
        """
        let nsText = text as NSString

        let moveRowUp = try #require(MarkdownTableEditingRules.moveRowUpEdit(
            for: text,
            selectedRange: nsText.range(of: "B")
        ))
        #expect(moveRowUp.replacement == """
        | Name | Count |
        | --- | ---: |
        | B | 2 |
        | A | 1 |
        | C | 3 |
        """)
        let movedRowUp = nsText.replacingCharacters(in: moveRowUp.range, with: moveRowUp.replacement)
        #expect((movedRowUp as NSString).substring(with: moveRowUp.selectedRange) == "B")

        let moveRowDown = try #require(MarkdownTableEditingRules.moveRowDownEdit(
            for: text,
            selectedRange: nsText.range(of: "A")
        ))
        #expect(moveRowDown.replacement == """
        | Name | Count |
        | --- | ---: |
        | B | 2 |
        | A | 1 |
        | C | 3 |
        """)
        #expect(MarkdownTableEditingRules.moveRowUpEdit(for: text, selectedRange: nsText.range(of: "Name")) == nil)

        let moveColumnRight = try #require(MarkdownTableEditingRules.moveColumnRightEdit(
            for: text,
            selectedRange: nsText.range(of: "Name")
        ))
        #expect(moveColumnRight.replacement == """
        | Count | Name |
        | ---: | --- |
        | 1 | A |
        | 2 | B |
        | 3 | C |
        """)
        let movedColumnRight = nsText.replacingCharacters(in: moveColumnRight.range, with: moveColumnRight.replacement)
        #expect((movedColumnRight as NSString).substring(with: moveColumnRight.selectedRange) == "Name")

        let moveColumnLeft = try #require(MarkdownTableEditingRules.moveColumnLeftEdit(
            for: text,
            selectedRange: nsText.range(of: "Count")
        ))
        #expect(moveColumnLeft.replacement == moveColumnRight.replacement)
        #expect(MarkdownTableEditingRules.moveColumnLeftEdit(for: text, selectedRange: nsText.range(of: "Name")) == nil)
    }

    @Test func tableEditCommandDispatchesAndDecodesNotificationValues() throws {
        let text = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        """
        let selectedRange = (text as NSString).range(of: "A")

        #expect(MarkdownTableEditCommand(userInfoValue: MarkdownTableEditCommand.insertRowBelow) == .insertRowBelow)
        #expect(MarkdownTableEditCommand(userInfoValue: "insertTable") == .insertTable)
        #expect(MarkdownTableEditCommand(userInfoValue: "showSource") == .showSource)
        #expect(MarkdownTableEditCommand(userInfoValue: "deleteColumn") == .deleteColumn)
        #expect(MarkdownTableEditCommand(userInfoValue: "insertColumnBefore") == .insertColumnBefore)
        #expect(MarkdownTableEditCommand(userInfoValue: "resizeTable") == .resizeTable)
        #expect(MarkdownTableEditCommand(userInfoValue: "moveRowUp") == .moveRowUp)
        #expect(MarkdownTableEditCommand(userInfoValue: "moveColumnRight") == .moveColumnRight)
        #expect(MarkdownTableEditCommand(userInfoValue: "alignColumnCenter") == .alignColumnCenter)
        #expect(MarkdownTableEditCommand(userInfoValue: "unknown") == nil)

        let insertTable = try #require(MarkdownTableEditingRules.edit(
            for: "Intro",
            selectedRange: NSRange(location: 5, length: 0),
            command: .insertTable
        ))
        let insertedTableText = ("Intro" as NSString).replacingCharacters(
            in: insertTable.range,
            with: insertTable.replacement
        )
        #expect(insertedTableText.hasPrefix("Intro\n| Column 1 | Column 2 | Column 3 |"))
        #expect((insertedTableText as NSString).substring(with: insertTable.selectedRange) == "Column 1")
        #expect(MarkdownTableEditingRules.edit(
            for: text,
            selectedRange: selectedRange,
            command: .showSource
        ) == nil)

        let edit = try #require(MarkdownTableEditingRules.edit(
            for: text,
            selectedRange: selectedRange,
            command: .insertRowBelow
        ))
        #expect(edit.replacement == "\n|  |  |")

        let resize = try #require(MarkdownTableEditingRules.edit(
            for: text,
            selectedRange: selectedRange,
            command: .resizeTable,
            userInfo: [
                MarkdownTableEditingRules.columnCountUserInfoKey: 3,
                MarkdownTableEditingRules.bodyRowCountUserInfoKey: "2"
            ]
        ))
        #expect(resize.replacement == """
        | Name | Count |  |
        | --- | --- | --- |
        | A | 1 |  |
        |  |  |  |
        """)
    }

    @Test func tableEditingRulesSetColumnAlignment() throws {
        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let nsText = text as NSString
        let selectedRange = nsText.range(of: "Name")

        let centerEdit = try #require(MarkdownTableEditingRules.setColumnAlignmentEdit(
            for: text,
            selectedRange: selectedRange,
            alignment: .center
        ))
        let centered = nsText.replacingCharacters(in: centerEdit.range, with: centerEdit.replacement)

        #expect(centerEdit.replacement == """
        | Name | Count |
        | :---: | ---: |
        | A | 1 |
        """)
        #expect((centered as NSString).substring(with: centerEdit.selectedRange) == "Name")

        let defaultEdit = try #require(MarkdownTableEditingRules.edit(
            for: centered,
            selectedRange: centerEdit.selectedRange,
            command: .alignColumnNone
        ))
        #expect(defaultEdit.replacement == """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """)
    }

    @Test func tableEditAvailabilityReportsApplicableCommands() {
        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let nsText = text as NSString
        let bodyAvailability = MarkdownTableEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "A")
        )

        #expect(bodyAvailability.isInTable)
        #expect(bodyAvailability.canApply(.insertRowAbove))
        #expect(bodyAvailability.canApply(.insertRowBelow))
        #expect(bodyAvailability.canApply(.deleteRow))
        #expect(bodyAvailability.canApply(.insertColumnBefore))
        #expect(bodyAvailability.canApply(.insertColumnAfter))
        #expect(bodyAvailability.canApply(.deleteColumn))
        #expect(bodyAvailability.canApply(.resizeTable))
        #expect(bodyAvailability.canApply(.showSource))
        #expect(!bodyAvailability.canApply(.moveColumnLeft))
        #expect(bodyAvailability.canApply(.moveColumnRight))
        #expect(bodyAvailability.canApply(.alignColumnNone))
        #expect(bodyAvailability.canApply(.alignColumnLeft))
        #expect(bodyAvailability.canApply(.alignColumnCenter))
        #expect(bodyAvailability.canApply(.alignColumnRight))
        #expect(bodyAvailability.availableCommandRawValues.contains("deleteRow"))
        #expect(bodyAvailability.currentColumnAlignment == MarkdownTableAlignment.none)
        #expect(bodyAvailability.currentColumnAlignmentRawValue == "none")

        let rightColumnAvailability = MarkdownTableEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "1")
        )
        #expect(rightColumnAvailability.currentColumnAlignment == .right)
        #expect(rightColumnAvailability.currentColumnAlignmentRawValue == "right")
        #expect(rightColumnAvailability.canApply(.moveColumnLeft))
        #expect(!rightColumnAvailability.canApply(.moveColumnRight))

        let headerAvailability = MarkdownTableEditingRules.availability(
            for: text,
            selectedRange: nsText.range(of: "Name")
        )
        #expect(headerAvailability.isInTable)
        #expect(!headerAvailability.canApply(.deleteRow))
        #expect(headerAvailability.canApply(.deleteColumn))

        let plainAvailability = MarkdownTableEditingRules.availability(
            for: "plain text",
            selectedRange: NSRange(location: 0, length: 0)
        )
        #expect(!plainAvailability.isInTable)
        #expect(plainAvailability.availableCommands.isEmpty)
    }

    @Test func tableEditingRulesReportsTableContextForToolbar() throws {
        let text = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        | B | 2 |
        """
        let nsText = text as NSString
        let context = try #require(MarkdownTableEditingRules.context(
            for: text,
            selectedRange: nsText.range(of: "1")
        ))

        #expect(context.columnCount == 2)
        #expect(context.bodyRowCount == 2)
        #expect(context.selectedRowIndex == 1)
        #expect(context.selectedColumnIndex == 1)
        #expect(context.currentColumnAlignment == .right)
        #expect(context.tableRange.location == 0)
        #expect(context.availability.canApply(.resizeTable))
    }

    @Test func wysiwygDisplayStateKeepsEmptyTableCellsEditable() {
        let source = "| Name | Count |\n| --- | --- |\n|  |  |"
        let state = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let placeholder = MarkdownDisplayService.emptyTableCellPlaceholder

        #expect(state.display == "\tName\tCount\n\t\(placeholder)\t\(placeholder)")

        let firstPlaceholderRange = (state.display as NSString).range(of: placeholder)
        #expect(state.storageRange(forDisplayRange: firstPlaceholderRange).length == 0)

        let editedDisplay = (state.display as NSString).replacingCharacters(
            in: firstPlaceholderRange,
            with: "A"
        )
        let edited = MarkdownDisplayService.makeStorageState(
            from: editedDisplay,
            previousState: state
        )

        #expect(edited.storage.contains("A"))
        #expect(edited.display == "\tName\tCount\n\tA\t\(placeholder)")
    }

    @Test func typingRulesRouteWysiwygTableTabNavigationThroughStorage() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| :--- | ----: |\n| A | 1 |",
            mode: .wysiwyg
        )
        let display = state.display as NSString
        let nameDisplayRange = display.range(of: "Name")
        let countDisplayRange = display.range(of: "Count")
        let nameStorageCaret = state.storageRange(forDisplayRange: NSRange(location: NSMaxRange(nameDisplayRange), length: 0))
        let countStorageRange = state.storageRange(forDisplayRange: countDisplayRange)
        let oneStorageRange = state.storageRange(forDisplayRange: display.range(of: "1"))

        var configuration = MarkdownCoreConfiguration.default
        configuration.editingMode = .wysiwyg

        let nextEdit = try #require(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: nameStorageCaret,
            replacement: "\t",
            configuration: configuration
        ))
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: nextEdit.range, with: nextEdit.replacement),
            mode: .wysiwyg
        )
        #expect(nextState.displayRange(forStorageRange: nextEdit.selectedRange) == countDisplayRange)

        let previousEdit = try #require(MarkdownTypingRules.backtabEdit(
            for: state.storage,
            selectedRange: countStorageRange,
            configuration: configuration
        ))
        let previousState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: previousEdit.range, with: previousEdit.replacement),
            mode: .wysiwyg
        )
        #expect(previousState.displayRange(forStorageRange: previousEdit.selectedRange) == nameDisplayRange)

        #expect(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: nameStorageCaret,
            replacement: "\t"
        ) == nil)

        let appendedEdit = try #require(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: oneStorageRange,
            replacement: "\t",
            configuration: configuration
        ))
        let appendedState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(
                in: appendedEdit.range,
                with: appendedEdit.replacement
            ),
            mode: .wysiwyg
        )
        let insertedDisplayRow = "\n\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\t\(MarkdownDisplayService.emptyTableCellPlaceholder)"
        let insertedDisplayRange = (appendedState.display as NSString).range(of: insertedDisplayRow)

        #expect(appendedEdit.replacement == "\n|  |  |")
        #expect(appendedState.display.hasSuffix(insertedDisplayRow))
        #expect(appendedState.displayRange(forStorageRange: appendedEdit.selectedRange) == NSRange(
            location: insertedDisplayRange.location + 2,
            length: 0
        ))
    }

    @Test func typingRulesRouteWysiwygTableEnterInsertionThroughStorage() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| --- | --- |\n| A | 1 |\n| B | 2 |",
            mode: .wysiwyg
        )
        let display = state.display as NSString
        let oneDisplayRange = display.range(of: "1")
        let oneStorageRange = state.storageRange(forDisplayRange: oneDisplayRange)
        let oneStorageCaret = NSRange(location: NSMaxRange(oneStorageRange), length: 0)

        var configuration = MarkdownCoreConfiguration.default
        configuration.editingMode = .wysiwyg

        let edit = try #require(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: oneStorageCaret,
            replacement: "\n",
            configuration: configuration
        ))
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: edit.range, with: edit.replacement),
            mode: .wysiwyg
        )

        #expect(edit.replacement == "<br>")
        #expect(nextState.storage.contains("| A | 1<br> |"))
        #expect(nextState.display.contains("\tA\t1\n"))
        #expect(nextState.displayRange(forStorageRange: edit.selectedRange).location >= NSMaxRange(oneDisplayRange))

        #expect(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: oneStorageCaret,
            replacement: "\n"
        ) == nil)
    }

    @Test func typingRulesRouteWysiwygEmptyTableRowDeletionThroughStorage() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| --- | --- |\n| A | 1 |\n|  |  |\n| B | 2 |",
            mode: .wysiwyg
        )
        let display = state.display as NSString
        let emptyRowDisplayRange = display.range(of: "\n\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\t")
        let emptyCellDisplayRange = NSRange(location: emptyRowDisplayRange.location + 2, length: 1)
        let emptyCellStorageRange = state.storageRange(forDisplayRange: emptyCellDisplayRange)

        var configuration = MarkdownCoreConfiguration.default
        configuration.editingMode = .wysiwyg

        let edit = try #require(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: emptyCellStorageRange,
            replacement: "",
            configuration: configuration
        ))
        let nextState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: edit.range, with: edit.replacement),
            mode: .wysiwyg
        )
        let bDisplayRange = (nextState.display as NSString).range(of: "B")

        #expect(nextState.display == "\tName\tCount\n\tA\t1\n\tB\t2")
        #expect(nextState.displayRange(forStorageRange: edit.selectedRange) == bDisplayRange)

        #expect(MarkdownTypingRules.edit(
            for: state.storage,
            affectedRange: emptyCellStorageRange,
            replacement: ""
        ) == nil)
    }

    @Test func tableRowRulesProjectThroughWysiwygDisplayState() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| --- | --- |\n| A | 1 |\n| B | 2 |",
            mode: .wysiwyg
        )
        let display = state.display as NSString
        let twoStorageRange = state.storageRange(forDisplayRange: display.range(of: "2"))

        let insertAbove = try #require(MarkdownTableEditingRules.insertRowAboveEdit(
            for: state.storage,
            selectedRange: twoStorageRange
        ))
        let insertedState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: insertAbove.range, with: insertAbove.replacement),
            mode: .wysiwyg
        )
        let insertedDisplaySelection = insertedState.displayRange(forStorageRange: insertAbove.selectedRange)
        let emptyRowDisplay = "\n\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\n\tB\t2"
        let emptyRowRange = (insertedState.display as NSString).range(of: emptyRowDisplay)

        #expect(insertedState.display.contains(emptyRowDisplay))
        #expect(insertedDisplaySelection == NSRange(location: emptyRowRange.location + 4, length: 0))

        let oneStorageRange = state.storageRange(forDisplayRange: display.range(of: "1"))
        let deleteRow = try #require(MarkdownTableEditingRules.deleteRowEdit(
            for: state.storage,
            selectedRange: oneStorageRange
        ))
        let deletedState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: deleteRow.range, with: deleteRow.replacement),
            mode: .wysiwyg
        )

        #expect(deletedState.display == "\tName\tCount\n\tB\t2")
        #expect(deletedState.displayRange(forStorageRange: deleteRow.selectedRange) == (deletedState.display as NSString).range(of: "2"))
    }

    @Test func tableColumnRulesProjectThroughWysiwygDisplayState() throws {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "| Name | Count |\n| --- | ---: |\n| A | 1 |",
            mode: .wysiwyg
        )
        let display = state.display as NSString
        let aStorageRange = state.storageRange(forDisplayRange: display.range(of: "A"))

        let edit = try #require(MarkdownTableEditingRules.insertColumnAfterEdit(
            for: state.storage,
            selectedRange: aStorageRange
        ))
        let insertedState = MarkdownDisplayService.makeDisplayState(
            from: (state.storage as NSString).replacingCharacters(in: edit.range, with: edit.replacement),
            mode: .wysiwyg
        )
        let insertedDisplaySelection = insertedState.displayRange(forStorageRange: edit.selectedRange)
        let insertedDisplay = insertedState.display as NSString

        #expect(insertedState.display == "\tName\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\tCount\n\tA\t\(MarkdownDisplayService.emptyTableCellPlaceholder)\t1")
        #expect(insertedDisplaySelection.length == 0)
        #expect(insertedDisplay.substring(with: NSRange(
            location: insertedDisplaySelection.location,
            length: 1
        )) == MarkdownDisplayService.emptyTableCellPlaceholder)

        let deleteEdit = try #require(MarkdownTableEditingRules.deleteColumnEdit(
            for: insertedState.storage,
            selectedRange: edit.selectedRange
        ))
        let deletedState = MarkdownDisplayService.makeDisplayState(
            from: (insertedState.storage as NSString).replacingCharacters(in: deleteEdit.range, with: deleteEdit.replacement),
            mode: .wysiwyg
        )

        #expect(deletedState.display == state.display)
    }

    @Test func stylePlannerStylesWikiLinkAliasAndIdentifiesItByTarget() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "[[Node|alias]]",
            mode: .wysiwyg
        )
        #expect(state.display == "alias")

        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        // The alias is what is rendered, and without a resolver a link is identified by
        // its target.
        #expect(plans.contains {
            $0.range == NSRange(location: 0, length: 5)
                && $0.styles.contains(.wikiLink(id: "Node", exists: false, active: false))
        })

        struct Resolver: WikiLinkResolver {
            func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
                WikiLinkResolution(id: "resolved-id", exists: true)
            }
        }
        let resolvedPlans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            wikiLinkResolver: Resolver()
        )
        // A resolver's id still identifies the link.
        #expect(resolvedPlans.contains {
            $0.range == NSRange(location: 0, length: 5)
                && $0.styles.contains(.wikiLink(id: "resolved-id", exists: true, active: false))
        })
    }

    @Test func wysiwygFormattingEditsProjectStorageSelectionBackToDisplay() throws {
        let initial = MarkdownDisplayService.makeDisplayState(
            from: "**bold**",
            mode: .wysiwyg
        )
        let storageSelection = initial.storageRange(forDisplayRange: NSRange(location: 0, length: 4))
        let edit = try #require(MarkdownFormattingRules.toggleBold(
            text: initial.storage,
            selectedRange: storageSelection
        ))
        let nextStorage = (initial.storage as NSString).replacingCharacters(
            in: edit.range,
            with: edit.replacement
        )
        let next = MarkdownDisplayService.makeDisplayState(from: nextStorage, mode: .wysiwyg)

        #expect(next.storage == "bold")
        #expect(next.display == "bold")
        #expect(next.displayRange(forStorageRange: edit.selectedRange) == NSRange(location: 0, length: 4))
    }

    @Test func wysiwygTypingEditsApplyInsideHiddenMarkdownMarkers() throws {
        let initial = MarkdownDisplayService.makeDisplayState(
            from: "**bold**",
            mode: .wysiwyg
        )
        let storageRange = initial.storageRange(forDisplayRange: NSRange(location: 4, length: 0))
        let edit = try #require(MarkdownTypingRules.edit(
            for: initial.storage,
            affectedRange: storageRange,
            replacement: "["
        ))
        let nextStorage = (initial.storage as NSString).replacingCharacters(
            in: edit.range,
            with: edit.replacement
        )
        let next = MarkdownDisplayService.makeDisplayState(from: nextStorage, mode: .wysiwyg)

        #expect(next.storage == "**bold[]**")
        #expect(next.display == "bold[]")
        #expect(next.displayRange(forStorageRange: edit.selectedRange) == NSRange(location: 5, length: 0))
    }

    @Test func listRulesComputeIndentAndContinuation() {
        #expect(MarkdownListRules.indentLevel(from: "\t  ") == 2)
        #expect(MarkdownListRules.listContinuationPrefix(for: "\t1. item") == "\t2. ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "  • item") == "  • ")
        // A continued bullet keeps its own marker and indentation, so the source stays a
        // CommonMark list and the new item is a sibling rather than a nested one.
        #expect(MarkdownListRules.listContinuationPrefix(for: "- item") == "- ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "+ item") == "+ ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "  * item") == "  * ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "  ◦ item") == "  - ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "    ▪ item") == "    - ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "57. foo") == "58. ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "- [x] item") == "- [ ] ")
        #expect(MarkdownListRules.listContinuationPrefix(for: "3. [ ] item") == "4. [ ] ")
    }

    @Test func listItemStartBackspaceOutdentsOrUnlists() {
        func edit(_ text: String, caret: Int) -> MarkdownTextEdit? {
            MarkdownTypingRules.listItemStartBackspaceEdit(
                for: text,
                selectedRange: NSRange(location: caret, length: 0)
            )
        }
        func applying(_ text: String, caret: Int) -> String? {
            edit(text, caret: caret).map { change in
                (text as NSString).replacingCharacters(in: change.range, with: change.replacement)
            }
        }

        // Top-level items drop the whole marker; it is never edited character by character.
        #expect(applying("- first\n- second", caret: 10) == "- first\nsecond")
        #expect(edit("- first\n- second", caret: 10)?.selectedRange == NSRange(location: 8, length: 0))
        #expect(applying("1. one\n2. two", caret: 10) == "1. one\ntwo")
        #expect(applying("- [ ] todo", caret: 6) == "todo")
        #expect(applying("* a\n* b", caret: 6) == "* a\nb")

        // Nested items outdent one level at a time.
        #expect(applying("- parent\n  - child", caret: 13) == "- parent\n- child")
        #expect(edit("- parent\n  - child", caret: 13)?.selectedRange == NSRange(location: 11, length: 0))
        #expect(applying("- parent\n    - child", caret: 15) == "- parent\n  - child")
        #expect(applying("- parent\n\t- child", caret: 12) == "- parent\n- child")

        // Anywhere else the caret keeps the plain Backspace behaviour.
        #expect(edit("- first\n- second", caret: 11) == nil)   // inside the text
        #expect(edit("- first\n- second", caret: 9) == nil)    // between marker and text
        #expect(edit("plain paragraph", caret: 6) == nil)
        #expect(edit("- first\n- second", caret: 0) == nil)
        #expect(edit("```\n- not a list inside code\n```\n", caret: 19) == nil)
        #expect(MarkdownTypingRules.listItemStartBackspaceEdit(
            for: "- first\n- second",
            selectedRange: NSRange(location: 10, length: 2)
        ) == nil)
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

        // A space after a lone marker at the line start is left as typed: "- " already is
        // the Markdown marker, and "\t• " would read as an indented code block elsewhere.
        for marker in ["-", "+", "*"] {
            #expect(MarkdownTypingRules.edit(
                for: marker,
                affectedRange: NSRange(location: 1, length: 0),
                replacement: " "
            ) == nil)
        }
        #expect(MarkdownTypingRules.edit(
            for: "1.",
            affectedRange: NSRange(location: 2, length: 0),
            replacement: " "
        ) == nil)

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
            replacement: "\n- [ ] ",
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "57. foo",
            affectedRange: NSRange(location: 7, length: 0),
            replacement: "\n"
        )) == MarkdownTextEdit(
            range: NSRange(location: 7, length: 0),
            replacement: "\n58. ",
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "> Quote",
            affectedRange: NSRange(location: 7, length: 0),
            replacement: "\n"
        )) == MarkdownTextEdit(
            range: NSRange(location: 7, length: 0),
            replacement: "\n> ",
            selectedRange: NSRange(location: 10, length: 0)
        ))

        #expect(try #require(MarkdownTypingRules.edit(
            for: "> ",
            affectedRange: NSRange(location: 2, length: 0),
            replacement: "\n"
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 2),
            replacement: "",
            selectedRange: NSRange(location: 0, length: 0)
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

        #expect(try #require(MarkdownTypingRules.backtabEdit(
            for: "    * item",
            selectedRange: NSRange(location: 6, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 2),
            replacement: "",
            selectedRange: NSRange(location: 4, length: 0)
        ))
    }

    @Test func typingRulesLeaveEscapedPunctuationAsTyped() {
        func edit(_ text: String, caret: Int, _ replacement: String) -> MarkdownTextEdit? {
            MarkdownTypingRules.edit(
                for: text,
                affectedRange: NSRange(location: caret, length: 0),
                replacement: replacement
            )
        }

        // `\>` after an escaped hyphen is a literal character, not an arrow.
        #expect(edit("-", caret: 1, ">")?.replacement == "→")
        #expect(edit(#"\-"#, caret: 2, ">") == nil)

        // An escaped opening bracket is literal: nothing is closed or completed for it.
        for opening in ["[", "(", "{"] {
            #expect(edit("\\", caret: 1, opening) == nil)
        }
        // A doubled backslash escapes the backslash, so the bracket after it opens a pair.
        #expect(edit(#"\\["#, caret: 2, "[") == MarkdownTextEdit(
            range: NSRange(location: 2, length: 0),
            replacement: "[]",
            selectedRange: NSRange(location: 3, length: 0)
        ))

        // An escaped marker starts no list or quote to continue.
        #expect(edit(#"\- item"#, caret: 7, "\n") == nil)
        #expect(edit(#"\> quote"#, caret: 8, "\n") == nil)
    }

    @Test func templateExpansionRulesExpandSlashCommands() throws {
        let tableEdit = try #require(MarkdownTemplateExpansionRules.edit(
            for: "/table",
            selectedRange: NSRange(location: 6, length: 0)
        ))
        let tableStorage = ("/table" as NSString).replacingCharacters(in: tableEdit.range, with: tableEdit.replacement)
        #expect(tableEdit.range == NSRange(location: 0, length: 6))
        #expect(tableStorage.contains("| Column 1 | Column 2 | Column 3 |"))
        #expect((tableStorage as NSString).substring(with: tableEdit.selectedRange) == "Column 1")

        let mermaidEdit = try #require(MarkdownTemplateExpansionRules.edit(
            for: "diagram /mermaid",
            selectedRange: NSRange(location: 16, length: 0)
        ))
        let mermaidStorage = ("diagram /mermaid" as NSString).replacingCharacters(
            in: mermaidEdit.range,
            with: mermaidEdit.replacement
        )
        #expect(mermaidEdit.range == NSRange(location: 8, length: 8))
        #expect(mermaidStorage.contains("```mermaid"))
        #expect((mermaidStorage as NSString).substring(with: mermaidEdit.selectedRange) == "Start")

        let taskEdit = try #require(MarkdownTemplateExpansionRules.edit(
            for: "/task",
            selectedRange: NSRange(location: 5, length: 0)
        ))
        let taskStorage = ("/task" as NSString).replacingCharacters(in: taskEdit.range, with: taskEdit.replacement)
        #expect(taskStorage.contains("- [ ] Task"))
        #expect((taskStorage as NSString).substring(with: taskEdit.selectedRange) == "Task")
    }

    @Test func typingRulesRouteTabToTemplateExpansion() throws {
        let edit = try #require(MarkdownTypingRules.edit(
            for: "/task",
            affectedRange: NSRange(location: 5, length: 0),
            replacement: "\t"
        ))
        #expect(edit.range == NSRange(location: 0, length: 5))
        #expect(edit.replacement.contains("- [ ] Task"))

        let codeText = """
        ```swift
        /table
        ```
        """
        let codeCaret = NSMaxRange((codeText as NSString).range(of: "/table"))
        #expect(MarkdownTypingRules.edit(
            for: codeText,
            affectedRange: NSRange(location: codeCaret, length: 0),
            replacement: "\t"
        ) == nil)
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
        #expect(try #require(MarkdownFormattingRules.toggleInlineCode(
            text: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 5),
            replacement: "`hello`",
            selectedRange: NSRange(location: 1, length: 5)
        ))
        #expect(try #require(MarkdownFormattingRules.toggleInlineCode(
            text: "`hello`",
            selectedRange: NSRange(location: 1, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 7),
            replacement: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        ))
        #expect(try #require(MarkdownFormattingRules.toggleInlineCode(
            text: "hello",
            selectedRange: NSRange(location: 3, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 3, length: 0),
            replacement: "``",
            selectedRange: NSRange(location: 4, length: 0)
        ))
        #expect(MarkdownFormattingRules.toggleInlineCode(
            text: "a\nb",
            selectedRange: NSRange(location: 0, length: 3)
        ) == nil)
        #expect(try #require(MarkdownFormattingRules.toggleCodeBlock(
            command: MarkdownCodeBlockEditCommand(language: "swift"),
            text: "let x = 1",
            selectedRange: NSRange(location: 0, length: 9)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 9),
            replacement: "```swift\nlet x = 1\n```",
            selectedRange: NSRange(location: 9, length: 9)
        ))
        #expect(try #require(MarkdownFormattingRules.toggleCodeBlock(
            text: "```swift\nlet x = 1\n```",
            selectedRange: NSRange(location: 9, length: 9)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 22),
            replacement: "let x = 1\n",
            selectedRange: NSRange(location: 0, length: 10)
        ))
        #expect(try #require(MarkdownFormattingRules.toggleCodeBlock(
            text: "abc",
            selectedRange: NSRange(location: 1, length: 0)
        )) == MarkdownTextEdit(
            range: NSRange(location: 1, length: 0),
            replacement: "```\n\n```",
            selectedRange: NSRange(location: 5, length: 0)
        ))
        #expect(MarkdownCodeBlockEditCommand(userInfoValue: " swift ") == MarkdownCodeBlockEditCommand(language: "swift"))
        #expect(MarkdownCodeBlockEditCommand(userInfo: [
            MarkdownCodeBlockEditCommand.languageUserInfoKey: "mermaid"
        ]) == MarkdownCodeBlockEditCommand(language: "mermaid"))
        #expect(try #require(MarkdownFormattingRules.applyLink(
            command: MarkdownLinkEditCommand(url: "https://example.com"),
            text: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 5),
            replacement: "[hello](https://example.com)",
            selectedRange: NSRange(location: 1, length: 5)
        ))
        #expect(try #require(MarkdownFormattingRules.applyLink(
            command: MarkdownLinkEditCommand(url: "c"),
            text: "[a](b)",
            selectedRange: NSRange(location: 1, length: 1)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 6),
            replacement: "[a](c)",
            selectedRange: NSRange(location: 1, length: 1)
        ))
        #expect(try #require(MarkdownFormattingRules.applyLink(
            command: .remove,
            text: "[a](b)",
            selectedRange: NSRange(location: 1, length: 1)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 6),
            replacement: "a",
            selectedRange: NSRange(location: 0, length: 1)
        ))
        #expect(MarkdownFormattingRules.applyLink(
            command: MarkdownLinkEditCommand(url: "https://example.com"),
            text: "a\nb",
            selectedRange: NSRange(location: 0, length: 3)
        ) == nil)
        #expect(MarkdownLinkEditCommand(userInfoValue: "https://example.com") == MarkdownLinkEditCommand(url: "https://example.com"))
        #expect(MarkdownLinkEditCommand(userInfoValue: MarkdownLinkEditCommand.removeRawValue) == .remove)
        #expect(MarkdownLinkEditCommand(userInfo: [
            MarkdownLinkEditCommand.urlUserInfoKey: " https://example.com "
        ]) == MarkdownLinkEditCommand(url: "https://example.com"))
        #expect(try #require(MarkdownFormattingRules.applyWikiLink(
            text: "Node",
            selectedRange: NSRange(location: 0, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 4),
            replacement: "[[Node]]",
            selectedRange: NSRange(location: 2, length: 4)
        ))
        // The text after `|` is an alias, so a link no longer stores an id.
        #expect(try #require(MarkdownFormattingRules.applyWikiLink(
            command: MarkdownWikiLinkEditCommand(displayName: "Renamed"),
            text: "[[Node]]",
            selectedRange: NSRange(location: 2, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 8),
            replacement: "[[Renamed]]",
            selectedRange: NSRange(location: 2, length: 7)
        ))
        // Retargeting a link keeps its alias.
        #expect(try #require(MarkdownFormattingRules.applyWikiLink(
            command: MarkdownWikiLinkEditCommand(displayName: "Renamed"),
            text: "[[Node|alias]]",
            selectedRange: NSRange(location: 2, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 14),
            replacement: "[[Renamed|alias]]",
            selectedRange: NSRange(location: 2, length: 7)
        ))
        // Unwrapping keeps the text the reader saw: the alias when there is one.
        #expect(try #require(MarkdownFormattingRules.applyWikiLink(
            command: .remove,
            text: "[[Node|alias]]",
            selectedRange: NSRange(location: 2, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 14),
            replacement: "alias",
            selectedRange: NSRange(location: 0, length: 5)
        ))
        #expect(try #require(MarkdownFormattingRules.applyWikiLink(
            command: .remove,
            text: "[[Node]]",
            selectedRange: NSRange(location: 2, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 8),
            replacement: "Node",
            selectedRange: NSRange(location: 0, length: 4)
        ))
        #expect(MarkdownFormattingRules.applyWikiLink(
            text: "a\nb",
            selectedRange: NSRange(location: 0, length: 3)
        ) == nil)
        #expect(MarkdownWikiLinkEditCommand(userInfoValue: "Node") == MarkdownWikiLinkEditCommand(displayName: "Node"))
        #expect(MarkdownWikiLinkEditCommand(userInfoValue: MarkdownWikiLinkEditCommand.removeRawValue) == .remove)
        #expect(MarkdownWikiLinkEditCommand(userInfo: [
            MarkdownWikiLinkEditCommand.displayNameUserInfoKey: " Node ",
            MarkdownWikiLinkEditCommand.idUserInfoKey: " id "
        ]) == MarkdownWikiLinkEditCommand(displayName: "Node", id: "id"))

        #expect(try #require(MarkdownFormattingRules.applyHeading(
            level: 2,
            text: "# Old\nnext",
            selectedRange: NSRange(location: 2, length: 3)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 6),
            replacement: "## Old\n",
            selectedRange: NSRange(location: 3, length: 3)
        ))
        #expect(try #require(MarkdownFormattingRules.applyHeading(
            command: .body,
            text: "## Old\nnext",
            selectedRange: NSRange(location: 3, length: 3)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 7),
            replacement: "Old\n",
            selectedRange: NSRange(location: 0, length: 3)
        ))
        #expect(MarkdownHeadingEditCommand(userInfoValue: MarkdownHeadingEditCommand.body) == .body)
        #expect(MarkdownHeadingEditCommand(userInfoValue: "body") == .body)
        #expect(MarkdownHeadingEditCommand(userInfoValue: "h3") == .heading(3))
        #expect(MarkdownHeadingEditCommand(userInfoValue: 2) == .heading(2))
        #expect(MarkdownHeadingEditCommand(userInfoValue: "missing") == nil)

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
        #expect(try #require(MarkdownFormattingRules.applyList(
            command: .task,
            text: "item",
            selectedRange: NSRange(location: 0, length: 4)
        )) == MarkdownTextEdit(
            range: NSRange(location: 0, length: 4),
            replacement: "- [ ] item",
            selectedRange: NSRange(location: 6, length: 4)
        ))
        #expect(MarkdownListEditCommand(userInfoValue: MarkdownListEditCommand.task) == .task)
        #expect(MarkdownListEditCommand(userInfoValue: "ordered") == .ordered)
        #expect(MarkdownListEditCommand(userInfoValue: "missing") == nil)

        #expect(MarkdownFormattingRules.isSelectionBold(
            text: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        ))
        #expect(MarkdownFormattingRules.boldSelectionState(
            text: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        ) == .active)
        #expect(MarkdownFormattingRules.boldSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .inactive)
        #expect(MarkdownFormattingRules.isSelectionItalic(
            text: "*hello*",
            selectedRange: NSRange(location: 1, length: 5)
        ))
        #expect(MarkdownFormattingRules.italicSelectionState(
            text: "*hello*",
            selectedRange: NSRange(location: 1, length: 5)
        ) == .active)
        #expect(MarkdownFormattingRules.italicSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .inactive)
        #expect(MarkdownFormattingRules.isSelectionInlineCode(
            text: "`hello`",
            selectedRange: NSRange(location: 1, length: 5)
        ))
        #expect(MarkdownFormattingRules.inlineCodeSelectionState(
            text: "`hello`",
            selectedRange: NSRange(location: 1, length: 5)
        ) == .active)
        #expect(MarkdownFormattingRules.inlineCodeSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .inactive)
        #expect(MarkdownFormattingRules.codeBlockSelectionState(
            text: "```swift\nlet x = 1\n```",
            selectedRange: NSRange(location: 9, length: 9)
        ) == MarkdownCodeBlockSelectionState(isCodeBlock: true, language: "swift"))
        #expect(MarkdownFormattingRules.codeBlockSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .none)
        #expect(MarkdownFormattingRules.linkSelectionState(
            text: "[hello](https://example.com)",
            selectedRange: NSRange(location: 1, length: 5)
        ) == MarkdownLinkSelectionState(isLink: true, url: "https://example.com", text: "hello"))
        #expect(MarkdownFormattingRules.linkSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .none)
        #expect(MarkdownFormattingRules.wikiLinkSelectionState(
            text: "[[Node|alias]]",
            selectedRange: NSRange(location: 2, length: 4)
        ) == MarkdownWikiLinkSelectionState(isWikiLink: true, displayName: "Node", id: nil))
        #expect(MarkdownFormattingRules.wikiLinkSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .none)
        #expect(MarkdownFormattingRules.isSelectionHeading(
            level: 2,
            text: "## Heading",
            selectedRange: NSRange(location: 4, length: 3)
        ))
        #expect(MarkdownFormattingRules.headingSelectionState(
            text: "## Heading",
            selectedRange: NSRange(location: 4, length: 3)
        ) == MarkdownHeadingSelectionState(level: 2))
        #expect(MarkdownFormattingRules.headingSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .body)
        #expect(MarkdownFormattingRules.isSelectionList(
            text: "\t• item",
            selectedRange: NSRange(location: 3, length: 4)
        ))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: "\t• item",
            selectedRange: NSRange(location: 3, length: 4)
        ) == MarkdownListSelectionState(kind: .unordered))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: "1. item",
            selectedRange: NSRange(location: 3, length: 4)
        ) == MarkdownListSelectionState(kind: .ordered))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: "- [x] task",
            selectedRange: NSRange(location: 6, length: 4)
        ) == MarkdownListSelectionState(kind: .task))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: "plain",
            selectedRange: NSRange(location: 0, length: 0)
        ) == .none)
    }

    @Test func pasteRulesSanitizeTextAndInsertBlockEmbeds() throws {
        #expect(MarkdownPasteRules.sanitizedText("  a\n\n\n\nb  ") == "  a\n\n\n\nb  ")
        #expect(MarkdownPasteRules.sanitizedText(" ABCD") == " ABCD")
        #expect(MarkdownPasteRules.sanitizedText("\nABCD") == "\nABCD")
        #expect(MarkdownPasteRules.sanitizedText("   ") == "   ")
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

    @Test func pasteRulesConvertHTMLClipboardToMarkdown() {
        let html = """
        <h1>Title</h1>
        <p>This is <strong>bold</strong>, <em>italic</em>, <code>x</code>, and <a href="https://example.com">site</a>.</p>
        <ul><li>one</li><li>two</li></ul>
        <pre><code class="language-swift">let x = 1</code></pre>
        <table><tr><th>Name</th><th>Count</th></tr><tr><td>A</td><td>1</td></tr></table>
        """

        #expect(MarkdownPasteRules.markdownText(fromHTML: html) == """
        # Title

        This is **bold**, *italic*, `x`, and [site](https://example.com).

        - one
        - two

        ```swift
        let x = 1
        ```

        | Name | Count |
        | --- | --- |
        | A | 1 |
        """)
    }

    @Test func pasteRulesRenderMarkdownClipboardHTML() {
        let html = MarkdownPasteRules.htmlFragment(fromMarkdown: """
        # Title

        **bold** and [site](https://example.com)

        - one
        - two
        """)

        #expect(html.contains("<h1>Title</h1>"))
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains(#"<a href="https://example.com">site</a>"#))
        #expect(html.contains("<ul><li>one</li><li>two</li></ul>"))
    }

    @Test func pasteRulesRenderVisiblePlainTextForClipboard() {
        let visible = MarkdownPasteRules.visiblePlainText(fromMarkdown: """
        ---
        title: Hidden
        ---

        # Title

        **bold** and [site](https://example.com)

        ![alt](image.png)
        """)

        #expect(visible == """
        Title

        bold and site

        alt
        """)
    }

    @Test func pasteRulesBuildClipboardPayloadForRichCopy() {
        let payload = MarkdownPasteRules.clipboardPayload(fromMarkdown: """
        # Title

        **bold** and [site](https://example.com)
        """)

        #expect(payload.markdown == """
        # Title

        **bold** and [site](https://example.com)
        """)
        #expect(payload.visibleText == """
        Title

        bold and site
        """)
        #expect(payload.html.contains("<h1>Title</h1>"))
        #expect(payload.html.contains("<strong>bold</strong>"))
        #expect(payload.html.contains(#"<a href="https://example.com">site</a>"#))
        #expect(payload.rtfData == nil)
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
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg),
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
        #expect(allStyles.contains { if case .imageAttachment(.latexInline(_)) = $0 { return true } else { return false } })
        #expect(allStyles.contains { if case .imageAttachment(.latexBlock(_)) = $0 { return true } else { return false } })
        #expect(allStyles.contains(.imageAttachment(.taskCheckbox(checked: true))))
        #expect(allStyles.contains(.codeBlockBackground))
        #expect(allStyles.contains(.syntaxToken(kind: "keyword")))
    }

    @Test func stylePlannerEmitsMermaidDiagramAttachmentWhenInactive() throws {
        let text = """
        ```mermaid
        graph TD
          A --> B
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let token = try #require(tokens.first { $0.kind == .mermaidBlock })
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let allStyles = plans.flatMap(\.styles)

        #expect(MarkdownTokenizer.extractLanguage(from: token, in: text) == "mermaid")
        #expect(allStyles.contains {
            if case .imageAttachment(.mermaidDiagram(let request)) = $0 {
                return request.source.contains("A --> B")
            }
            return false
        })
        #expect(!allStyles.contains(.codeBlockBackground))

        let activePlans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [try #require(tokens.firstIndex(of: token))],
            tokens: tokens,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let activeStyles = activePlans.flatMap(\.styles)
        #expect(activeStyles.contains(.codeBlockBackground))
        #expect(!activeStyles.contains {
            if case .imageAttachment(.mermaidDiagram) = $0 { return true }
            return false
        })
    }

    @Test func stylePlannerEmitsGFMTableTaskAndFootnoteSemantics() {
        let text = """
        | Name | Count |
        | :--- | ----: |
        | A    |     1 |

        - [x] Task item
        See note[^note].

        [^note]: Footnote body
        """
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let allStyles = plans.flatMap(\.styles)

        #expect(allStyles.contains(.table(.table)))
        #expect(allStyles.contains(.table(.headerRow)))
        #expect(allStyles.contains(.table(.delimiterRow)))
        #expect(allStyles.contains(.table(.bodyRow(row: 1))))
        #expect(allStyles.contains(.table(.headerCell(column: 0, alignment: .left))))
        #expect(allStyles.contains(.table(.headerCell(column: 1, alignment: .right))))
        #expect(allStyles.contains(.table(.bodyCell(row: 1, column: 0, alignment: .left))))
        #expect(allStyles.contains(.table(.bodyCell(row: 1, column: 1, alignment: .right))))
        #expect(allStyles.contains(.font(.code)))
        #expect(allStyles.contains(.imageAttachment(.taskCheckbox(checked: true))))
        #expect(allStyles.contains {
            if case .link(let url) = $0 {
                return url?.scheme == "markdownengine-footnote"
                    && url?.host == "note"
            }
            return false
        })
        #expect(allStyles.contains(.spellingSuppressed))
    }

    @Test func stylingPerformancePolicySkipsExpensiveSyntaxHighlighting() {
        var configuration = MarkdownCoreConfiguration.default
        // The default is source mode, which plans no styles at all.
        configuration.editingMode = .wysiwyg
        configuration.performance.maxHighlightedCodeBlockLength = 4
        let highlighter = CountingSyntaxHighlighter()
        let text = """
        ```swift
        let x = 1
        ```
        """
        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            configuration: configuration,
            syntaxHighlighter: highlighter
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(highlighter.callCount == 0)
        #expect(allStyles.contains(.codeBlockBackground))
        #expect(!allStyles.contains(.syntaxToken(kind: "keyword")))
    }

    @Test func stylingPerformanceRulesClassifyLargeDocuments() {
        let longText = Array(repeating: "line", count: 5_002).joined(separator: "\n")
        let decision = MarkdownStylingPerformanceRules.decision(for: longText, tokens: [])
        #expect(decision.usesSimplifiedStyling)
        #expect(decision.skipsSyntaxHighlighting)
        #expect(MarkdownStylingPerformanceRules.prefersScopedRestyling(for: longText, tokens: []))
    }

    @Test func parsedDocumentDrivesStylePlanningAndPerformanceRules() {
        let text = """
        # Title

        ```swift
        let x = 1
        ```
        """
        let document = MarkdownParsedDocument.parse(text)
        let codeNode = document.markup.firstDescendant {
            if case .codeBlock(let language) = $0.kind {
                return language == "swift"
            }
            return false
        }

        #expect(document.tokens.contains { $0.kind == .codeBlock })
        #expect(codeNode?.tokenIndex != nil)
        #expect(MarkdownStylePlanner.makePlan(document: document) == MarkdownStylePlanner.makePlan(
            text: text,
            tokens: document.tokens
        ))

        let codeHeavyText = Array(repeating: "```swift\nlet x = 1\n```", count: 22).joined(separator: "\n\n")
        let codeHeavyDocument = MarkdownParsedDocument.parse(codeHeavyText)
        let decision = MarkdownStylingPerformanceRules.decision(for: codeHeavyDocument)
        #expect(!decision.usesSimplifiedStyling)
        #expect(decision.skipsSyntaxHighlighting)
    }

    @Test func documentQueryDoesNotReusePrecomputedDocumentAcrossSyntaxConfigurations() {
        let text = "==highlight=="
        let defaultDocument = MarkdownParsedDocument.parse(text)
        let disabledConfiguration = MarkdownCoreConfiguration(syntaxExtensions: .disabled)

        let queried = MarkdownDocumentQuery.document(
            text: text,
            document: defaultDocument,
            configuration: disabledConfiguration
        )

        #expect(defaultDocument.syntaxExtensions == .default)
        #expect(defaultDocument.tokens.contains { $0.kind == .highlight })
        #expect(queried.syntaxExtensions == .disabled)
        #expect(!queried.tokens.contains { $0.kind == .highlight })
    }

    @Test func editorRenderPipelineMatchesSourceStylePlanner() {
        let text = "# Title\n\n**bold** and [link](https://example.com)"
        let document = MarkdownParsedDocument.parse(text)
        let plan = EditorRenderPipeline.makePlan(text: text, document: document)
        let expected = MarkdownStylePlanner.makePlan(document: document)

        #expect(plan.sourceText == text)
        #expect(plan.displayText == text)
        #expect(!plan.usesProjectedDisplay)
        #expect(plan.document == document)
        #expect(plan.styledRanges == expected)
    }

    @Test func editorRenderPipelineProjectsWysiwygPlansIntoDisplayCoordinates() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "# Title\n\n**bold** and [site](https://example.com)",
            mode: .wysiwyg
        )
        let plan = EditorRenderPipeline.makePlan(displayState: state, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let nsDisplay = state.display as NSString
        let boldRange = nsDisplay.range(of: "bold")
        let linkRange = nsDisplay.range(of: "site")

        #expect(plan.sourceText == state.storage)
        #expect(plan.displayText == state.display)
        #expect(plan.usesProjectedDisplay)
        #expect(boldRange.location != NSNotFound)
        #expect(linkRange.location != NSNotFound)
        #expect(plan.styledRanges.contains {
            $0.range == boldRange && $0.styles.contains(.font(.bold))
        })
        #expect(plan.styledRanges.contains {
            $0.range == linkRange && $0.styles.contains {
                if case .link(let url) = $0 {
                    return url?.absoluteString == "https://example.com"
                }
                return false
            }
        })
    }

    @Test func editorRenderPlanDerivesDisplayApplicationRanges() {
        let state = MarkdownDisplayService.makeDisplayState(
            from: "# Title\n\n**bold**",
            mode: .wysiwyg
        )
        let sourceRange = (state.storage as NSString).range(of: "bold")
        let displayRange = (state.display as NSString).range(of: "bold")
        let plan = EditorRenderPipeline.makePlan(
            displayState: state,
            scopedStorageRanges: [sourceRange]
        )

        #expect(sourceRange.location != NSNotFound)
        #expect(displayRange.location != NSNotFound)
        #expect(plan.displayApplicationRanges() == [displayRange])
    }

    @Test func editorRenderPipelineCollectsSemanticRenderExtensionLayers() throws {
        let text = "# Title\n\nBody"
        let sourceRange = (text as NSString).range(of: "Title")
        let extensionLayer = TestRenderExtension(storageRange: sourceRange)
        let plan = EditorRenderPipeline.makePlan(
            text: text,
            renderExtensions: [extensionLayer]
        )
        let layer = try #require(plan.renderLayers.first)

        #expect(plan.renderLayers.count == 1)
        #expect(layer.id == "test-layer")
        #expect(layer.kind == .overlay)
        #expect(layer.storageRange == sourceRange)
        #expect(layer.displayRange == sourceRange)
        #expect(layer.styles == [.font(.heading(level: 1))])
        #expect(layer.metadata["sourceLength"] == "\((text as NSString).length)")
    }

    @Test func editorSessionBuildsRenderPlanFromCurrentState() {
        var configuration = MarkdownCoreConfiguration.default
        configuration.editingMode = .wysiwyg
        var session = EditorSession(
            documentId: "note",
            text: "# Title\n\nBody",
            configuration: configuration,
            selectedRange: NSRange(location: 2, length: 5)
        )
        let result = session.dispatch(.setSelection(
            .display(NSRange(location: 0, length: 5), displayState: session.state.displayState),
            source: .selection
        ))
        let plan = session.makeRenderPlan(invalidation: result.renderPatch.invalidation)

        #expect(plan.sourceText == session.state.sourceText)
        #expect(plan.displayText == session.state.displayState.display)
        #expect(plan.displayState == session.state.displayState)
        #expect(plan.document == session.state.parsedDocument)
        #expect(plan.invalidation == result.renderPatch.invalidation)
    }

    @Test func stylePlannerScopedRangesSkipUnrelatedTokensAndHighlighting() {
        let text = """
        # Near

        body

        ```swift
        let far = 1
        ```

        [^far]: Far footnote
        """
        let nsText = text as NSString
        let scopedRange = nsText.paragraphRange(for: NSRange(location: 0, length: 0))
        let highlighter = CountingSyntaxHighlighter()

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            scopedRanges: [scopedRange],
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            syntaxHighlighter: highlighter
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(allStyles.contains(.font(.heading(level: 1))))
        #expect(!allStyles.contains(.codeBlockBackground))
        #expect(!allStyles.contains(.syntaxToken(kind: "keyword")))
        #expect(highlighter.callCount == 0)
    }

    @Test func stylePlannerKeepsActiveTokensInsideScopedPlans() throws {
        let text = """
        # Near

        ```swift
        let active = 1
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let scopedRange = (text as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        let highlighter = CountingSyntaxHighlighter()

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [codeIndex],
            tokens: tokens,
            scopedRanges: [scopedRange],
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            syntaxHighlighter: highlighter
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(allStyles.contains(.codeBlockBackground))
        #expect(allStyles.contains(.syntaxToken(kind: "keyword")))
        #expect(highlighter.callCount == 1)
    }

    @Test func stylePlannerActiveTokensDoNotScopeUnscopedPlans() throws {
        let text = "# Heading\n\n**bold** and [link](https://example.com)"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let linkIndex = try #require(tokens.firstIndex { $0.kind == .link })

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [linkIndex],
            tokens: tokens,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(allStyles.contains(.font(.heading(level: 1))))
        #expect(allStyles.contains(.font(.bold)))
    }

    @Test func markupTokenIndicesDriveActiveInlineLinkAndFootnoteStyling() throws {
        let text = "[link](example.com) [^n]\n\n[^n]: Note"
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let linkIndex = try #require(tokens.firstIndex { $0.kind == .link })
        let footnoteReferenceIndex = try #require(tokens.firstIndex { $0.kind == .footnoteReference })
        let linkToken = tokens[linkIndex]
        let footnoteToken = tokens[footnoteReferenceIndex]
        let document = MarkdownMarkupParser.parse(text, tokens: tokens)

        let linkNode = try #require(document.firstDescendant {
            $0.kind == .link && $0.range == linkToken.range
        })
        let footnoteNode = try #require(document.firstDescendant {
            $0.kind == .footnoteReference(id: "n") && $0.range == footnoteToken.range
        })
        #expect(linkNode.tokenIndex == linkIndex)
        #expect(footnoteNode.tokenIndex == footnoteReferenceIndex)

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [linkIndex, footnoteReferenceIndex],
            tokens: tokens,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )

        #expect(plans.contains {
            $0.range == linkToken.contentRange && $0.styles.contains(.mutedText)
        })
        #expect(!plans.contains {
            $0.range == linkToken.contentRange && $0.styles.contains {
                if case .link = $0 { return true }
                return false
            }
        })
        #expect(!plans.contains {
            $0.range == footnoteToken.range && $0.styles.contains {
                if case .link(let url) = $0 {
                    return url?.scheme == "markdownengine-footnote"
                }
                return false
            }
        })
    }

    @Test func markupTokenIndicesDriveActiveCodeStyling() throws {
        let text = """
        `code`

        ```mmd
        graph TD
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let inlineCodeIndex = try #require(tokens.firstIndex { $0.kind == .inlineCode })
        let mermaidIndex = try #require(tokens.firstIndex { $0.kind == .mermaidBlock })
        let inlineCodeToken = tokens[inlineCodeIndex]
        let mermaidToken = tokens[mermaidIndex]
        let document = MarkdownMarkupParser.parse(text, tokens: tokens)

        let inlineCodeNode = try #require(document.firstDescendant {
            $0.kind == .inlineCode && $0.range == inlineCodeToken.range
        })
        let mermaidNode = try #require(document.firstDescendant {
            $0.kind == .mermaidBlock && $0.range == mermaidToken.range
        })
        #expect(inlineCodeNode.tokenIndex == inlineCodeIndex)
        #expect(mermaidNode.tokenIndex == mermaidIndex)

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [inlineCodeIndex, mermaidIndex],
            tokens: tokens,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )

        #expect(plans.contains {
            $0.range == inlineCodeToken.contentRange
                && $0.styles.contains(.font(.code))
                && $0.styles.contains(.codeBlockBackground)
        })
        #expect(plans.contains {
            $0.range == inlineCodeToken.markerRanges[0]
                && $0.styles.contains(.mutedText)
                && $0.styles.contains(.font(.code))
        })
        #expect(plans.contains {
            $0.range == mermaidToken.range && $0.styles.contains(.codeBlockBackground)
        })
        #expect(!plans.contains {
            $0.range == mermaidToken.range && $0.styles.contains {
                if case .imageAttachment(.mermaidDiagram) = $0 { return true }
                return false
            }
        })
    }

    @Test func markupTokenIndicesDriveActiveImageAndLatexStyling() throws {
        let text = """
        ![Alt][id]
        ![[Diagram|11111111-2222-3333-4444-555555555555|120]]
        $x$
        $$ y $$

        [id]: https://example.com/a.png "Title"
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let imageIndex = try #require(tokens.firstIndex { $0.kind == .image })
        let embedIndex = try #require(tokens.firstIndex { $0.kind == .imageEmbed })
        let inlineLatexIndex = try #require(tokens.firstIndex { $0.kind == .inlineLatex })
        let blockLatexIndex = try #require(tokens.firstIndex { $0.kind == .blockLatex })
        let referenceIndex = try #require(tokens.firstIndex { $0.kind == .linkReferenceDefinition })
        let imageToken = tokens[imageIndex]
        let embedToken = tokens[embedIndex]
        let inlineLatexToken = tokens[inlineLatexIndex]
        let blockLatexToken = tokens[blockLatexIndex]
        let referenceToken = tokens[referenceIndex]
        let document = MarkdownMarkupParser.parse(text, tokens: tokens)

        let imageNode = try #require(document.firstDescendant {
            $0.kind == .image && $0.range == imageToken.range
        })
        let embedNode = try #require(document.firstDescendant {
            $0.kind == .imageEmbed && $0.range == embedToken.range
        })
        let inlineLatexNode = try #require(document.firstDescendant {
            $0.kind == .latexInline && $0.range == inlineLatexToken.range
        })
        let blockLatexNode = try #require(document.firstDescendant {
            $0.kind == .latexBlock && $0.range == blockLatexToken.range
        })
        let referenceNode = try #require(document.firstDescendant {
            $0.kind == .linkReferenceDefinition(id: "id") && $0.range == referenceToken.range
        })
        #expect(imageNode.tokenIndex == imageIndex)
        #expect(embedNode.tokenIndex == embedIndex)
        #expect(inlineLatexNode.tokenIndex == inlineLatexIndex)
        #expect(blockLatexNode.tokenIndex == blockLatexIndex)
        #expect(referenceNode.tokenIndex == referenceIndex)

        let plans = MarkdownStylePlanner.makePlan(
            text: text,
            activeTokenIndices: [imageIndex, embedIndex, inlineLatexIndex, blockLatexIndex],
            tokens: tokens,
        configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let allStyles = plans.flatMap(\.styles)

        #expect(!allStyles.contains {
            if case .imageAttachment(.markdownImage) = $0 { return true }
            return false
        })
        #expect(!allStyles.contains {
            if case .imageAttachment(.embeddedImage) = $0 { return true }
            return false
        })
        #expect(!allStyles.contains { if case .imageAttachment(.latexInline(_)) = $0 { return true } else { return false } })
        #expect(!allStyles.contains { if case .imageAttachment(.latexBlock(_)) = $0 { return true } else { return false } })
        #expect(plans.contains {
            $0.range == imageToken.markerRanges[0] && $0.styles.contains(.mutedText)
        })
        #expect(plans.contains {
            $0.range == embedToken.markerRanges[0] && $0.styles.contains(.mutedText)
        })
        #expect(plans.contains {
            $0.range == inlineLatexToken.markerRanges[0] && $0.styles.contains(.mutedText)
        })
        #expect(plans.contains {
            $0.range == blockLatexToken.markerRanges[0] && $0.styles.contains(.mutedText)
        })
        #expect(plans.contains {
            $0.range == referenceToken.markerRanges[0] && $0.styles.contains(.mutedText)
        })
    }

    @Test func markupParserCoversMarkdownItCompatibilitySample() throws {
        let text = Self.markdownItCompatibilitySample
        let document = MarkdownMarkupParser.parse(text)
        let nodes = document.descendants(includingSelf: true)

        #expect(document.children.first?.kind == .thematicBreak)
        for level in 1...6 {
            #expect(nodes.contains { $0.kind == .heading(level: level) })
        }
        #expect(nodes.filter { $0.kind == .thematicBreak }.count >= 5)
        #expect(nodes.contains { $0.kind == .blockQuote(level: 3) })
        #expect(nodes.contains { $0.kind == .strong })
        #expect(nodes.contains { $0.kind == .emphasis })
        #expect(nodes.contains { $0.kind == .strikethrough })
        #expect(nodes.contains { $0.kind == .inlineCode })
        #expect(nodes.filter {
            if case .codeBlock = $0.kind { return true }
            return false
        }.count >= 3)
        #expect(nodes.contains { $0.kind == .codeBlock(language: nil) })
        #expect(nodes.contains { $0.kind == .codeBlock(language: "js") })
        #expect(nodes.contains { node in
            guard case .orderedList(let startIndex, _) = node.kind else { return false }
            return startIndex == 57
        })
        #expect(nodes.contains { node in
            guard case .table(let columns) = node.kind else { return false }
            return columns.contains(MarkdownTableColumn(index: 0, alignment: .right))
                && columns.contains(MarkdownTableColumn(index: 1, alignment: .right))
        })
        #expect(nodes.contains { $0.kind == .link })
        #expect(nodes.contains { $0.kind == .image })
        #expect(nodes.contains { $0.kind == .footnoteReference(id: "first") })
        #expect(nodes.contains { $0.kind == .footnoteDefinition(id: "second") })
        #expect(nodes.contains { $0.kind == .linkReferenceDefinition(id: "id") })
    }

    @Test func parserRequiresStrictLineLevelCodeFenceClosing() throws {
        let invalid = """
        ```
        test
        ```test1
        """
        let invalidDocument = MarkdownParsedDocument.parse(invalid)

        #expect(!invalidDocument.tokens.contains { $0.kind == .codeBlock })
        #expect(!invalidDocument.markup.descendants(includingSelf: true).contains {
            if case .codeBlock = $0.kind { return true }
            return false
        })

        let valid = """
        ```
        test
        ```
        test1
        """
        let validDocument = MarkdownParsedDocument.parse(valid)
        let codeToken = try #require(validDocument.tokens.first { $0.kind == .codeBlock })
        let nsValid = valid as NSString

        #expect(nsValid.substring(with: codeToken.contentRange) == "test\n")
        #expect(validDocument.markup.children.contains { $0.kind == .paragraph })
    }

    @Test func parserRequiresStrictLineLevelTableStructure() throws {
        let invalidDelimiter = """
        | Name | Count |
        | --- | nope |
        | A | 1 |
        """
        let headerOnly = """
        | Name | Count |
        A plain line
        """
        let valid = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """

        #expect(!MarkdownParsedDocument.parse(invalidDelimiter).tokens.contains { $0.kind == .table })
        #expect(!MarkdownParsedDocument.parse(headerOnly).tokens.contains { $0.kind == .table })

        let validDocument = MarkdownParsedDocument.parse(valid)
        let tableToken = try #require(validDocument.tokens.first { $0.kind == .table })
        let nsValid = valid as NSString
        #expect(nsValid.substring(with: tableToken.range).contains("| --- | ---: |"))

        let tableThenWiki = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |
        [[Lifecycle Wiki|lifecycle-wiki]]
        """
        let tableThenWikiDocument = MarkdownParsedDocument.parse(tableThenWiki)
        let tableBeforeWiki = try #require(tableThenWikiDocument.tokens.first { $0.kind == .table })
        let wikiAfterTable = try #require(tableThenWikiDocument.tokens.first { $0.kind == .wikiLink })
        let nsTableThenWiki = tableThenWiki as NSString

        #expect(NSMaxRange(tableBeforeWiki.range) <= wikiAfterTable.range.location)
        #expect(!nsTableThenWiki.substring(with: tableBeforeWiki.range).contains("[[Lifecycle Wiki"))

        let joinedMalformedRow = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |[[Lifecycle Wiki|lifecycle-wiki]]
        """
        let joinedDocument = MarkdownParsedDocument.parse(joinedMalformedRow)
        let joinedTable = try #require(joinedDocument.tokens.first { $0.kind == .table })
        let nsJoined = joinedMalformedRow as NSString

        #expect(!nsJoined.substring(with: joinedTable.range).contains("[[Lifecycle Wiki"))
    }

    @Test func editingRulesUseMarkupTreeInMarkdownItCompatibilitySample() throws {
        let text = Self.markdownItCompatibilitySample
        let nsText = text as NSString

        #expect(MarkdownFormattingRules.boldSelectionState(
            text: text,
            selectedRange: nsText.range(of: "This is bold text")
        ) == .active)
        #expect(MarkdownFormattingRules.italicSelectionState(
            text: text,
            selectedRange: nsText.range(of: "This is italic text")
        ) == .active)
        #expect(MarkdownFormattingRules.inlineCodeSelectionState(
            text: text,
            selectedRange: nsText.range(of: "code")
        ) == .active)
        #expect(MarkdownFormattingRules.codeBlockSelectionState(
            text: text,
            selectedRange: nsText.range(of: "return bar++;")
        ) == MarkdownCodeBlockSelectionState(isCodeBlock: true, language: "js"))
        #expect(MarkdownFormattingRules.linkSelectionState(
            text: text,
            selectedRange: nsText.range(of: "link text")
        ) == MarkdownLinkSelectionState(isLink: true, url: "http://dev.nodeca.com", text: "link text"))
        #expect(MarkdownFormattingRules.headingSelectionState(
            text: text,
            selectedRange: nsText.range(of: "h3 Heading")
        ) == MarkdownHeadingSelectionState(level: 3))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: text,
            selectedRange: nsText.range(of: "Create a list")
        ) == MarkdownListSelectionState(kind: .unordered))
        #expect(MarkdownFormattingRules.listSelectionState(
            text: text,
            selectedRange: nsText.range(of: "Lorem ipsum")
        ) == MarkdownListSelectionState(kind: .ordered))

        let firstTableSelection = nsText.range(of: "Handlebars is the default.")
        #expect(MarkdownTableEditingRules.availability(
            for: text,
            selectedRange: firstTableSelection
        ).currentColumnAlignment == MarkdownTableAlignment.none)

        let secondTableSearchRange = NSRange(
            location: NSMaxRange(firstTableSelection),
            length: nsText.length - NSMaxRange(firstTableSelection)
        )
        let rightAlignedSelection = nsText.range(of: "Handlebars is the default.", options: [], range: secondTableSearchRange)
        #expect(MarkdownTableEditingRules.availability(
            for: text,
            selectedRange: rightAlignedSelection
        ).currentColumnAlignment == .right)

        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let markup = MarkdownMarkupParser.parse(text, tokens: tokens)
        let activeTokenIndices = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: nsText.range(of: "return bar++;"),
            markup: markup,
            in: nsText
        )
        let jsCodeIndex = try #require(tokens.firstIndex { token in
            token.kind == .codeBlock && NSLocationInRange(nsText.range(of: "return bar++;").location, token.range)
        })
        #expect(activeTokenIndices.contains(jsCodeIndex))
    }

    @Test func editorSessionAppliesTransactionsFromTextEdits() throws {
        var session = EditorSession(
            documentId: "note",
            text: "# Title\n\nBody",
            configuration: .default,
            selectedRange: NSRange(location: 0, length: 0)
        )

        let result = session.dispatch(.applyTextEdit(
            MarkdownTextEdit(
                range: NSRange(location: 9, length: 4),
                replacement: "Text",
                selectedRange: NSRange(location: 13, length: 0)
            ),
            source: .typing
        ))

        #expect(result.didChangeDocument)
        #expect(session.state.sourceText == "# Title\n\nText")
        #expect(session.state.selection.storageRange == NSRange(location: 13, length: 0))
        #expect(session.history.count == 1)
        #expect(result.transaction?.inverseOperations.first?.replacement == "Body")
        #expect(result.renderPatch.requiresTextReplacement)
    }

    @Test func editorSessionProjectsVirtualSelectionThroughDisplayState() {
        var configuration = MarkdownCoreConfiguration.default
        configuration.editingMode = .wysiwyg
        let source = "# Title\n\nBody"
        var session = EditorSession(
            documentId: "note",
            text: source,
            configuration: configuration,
            selectedRange: NSRange(location: 2, length: 5)
        )

        let displayRange = session.state.displayState.displayRange(forStorageRange: NSRange(location: 2, length: 5))
        #expect(session.state.selection.displayRange == displayRange)

        let displaySelection = EditorSelection.display(
            NSRange(location: 0, length: 5),
            displayState: session.state.displayState
        )
        let result = session.dispatch(.setSelection(displaySelection, source: .selection))

        #expect(!result.didChangeDocument)
        #expect(result.didChangeSelection)
        #expect(session.state.selection.displayRange == NSRange(location: 0, length: 5))
    }

    @Test func editorSessionPublishesCoreOwnedViewSnapshot() {
        var session = EditorSession(
            documentId: "note",
            text: "**hello**",
            selectedRange: NSRange(location: 2, length: 5)
        )
        _ = session.dispatch(.toggleBold(source: .formatting))
        let snapshot = session.viewSnapshot

        #expect(snapshot.documentId == "note")
        #expect(snapshot.sourceText == "hello")
        #expect(snapshot.displayText == "hello")
        #expect(snapshot.selection.storageRange == session.state.selection.storageRange)
        #expect(snapshot.selectionContext.canUndo)
        #expect(!snapshot.selectionContext.canRedo)
        #expect(snapshot.documentModel.source == snapshot.sourceText)
    }

    @Test func editorSessionDispatchesTypedFormattingCommands() throws {
        var session = EditorSession(text: "hello", selectedRange: NSRange(location: 0, length: 5))
        let result = session.dispatch(.toggleBold(source: .formatting))
        let transaction = try #require(result.transaction)

        #expect(result.didChangeDocument)
        #expect(session.state.sourceText == "**hello**")
        #expect(transaction.operations.count == 2)
        #expect(transaction.operations.map(\.replacement) == ["**", "**"])
        #expect(session.history.count == 1)
    }

    @Test func editorSessionPastePreservesLeadingInvisibleTextCharacters() throws {
        var session = EditorSession(text: "prefix", selectedRange: NSRange(location: 6, length: 0))
        let pasteText = " ABCD\n\n\nY\n"
        let result = session.dispatch(.pasteText(pasteText, source: .paste))
        let transaction = try #require(result.transaction)

        #expect(result.didChangeDocument)
        #expect(session.state.sourceText == "prefix\(pasteText)")
        #expect(transaction.operations.map(\.replacement) == [pasteText])
        #expect(session.state.selection.storageRange == NSRange(location: 6 + (pasteText as NSString).length, length: 0))

        var newlineSession = EditorSession(text: "prefix", selectedRange: NSRange(location: 6, length: 0))
        _ = newlineSession.dispatch(.pasteText("\nABCD", source: .paste))
        #expect(newlineSession.state.sourceText == "prefix\nABCD")
    }

    @Test func editorSessionKeepsCompositionOutsideTransactionHistory() {
        var session = EditorSession(text: "pin音")
        let selection = EditorSelection.storage(
            NSRange(location: 0, length: 3),
            displayState: session.state.displayState
        )
        let composition = EditorCompositionState(
            markedText: "pin",
            replacementSelection: selection,
            markedSelection: NSRange(location: 3, length: 0)
        )

        let update = session.dispatch(.updateComposition(composition))
        #expect(update.didChangeComposition)
        #expect(!update.didChangeDocument)
        #expect(session.history.isEmpty)

        let commit = session.dispatch(.applyTextEdit(
            MarkdownTextEdit(
                range: selection.storageRange,
                replacement: "拼",
                selectedRange: NSRange(location: 1, length: 0)
            ),
            source: .composition
        ))
        #expect(commit.didChangeDocument)
        #expect(session.history.isEmpty)
        #expect(session.state.composition == nil)
    }

    @Test func editorSessionModelsCompositionLifecycleCommands() {
        var session = EditorSession(text: "pin音")
        let selection = EditorSelection.storage(
            NSRange(location: 0, length: 3),
            displayState: session.state.displayState
        )
        let composition = EditorCompositionState(
            markedText: "pin",
            replacementSelection: selection,
            markedSelection: NSRange(location: 3, length: 0)
        )

        let begin = session.dispatch(.beginComposition(composition))
        #expect(begin.didChangeComposition)
        #expect(!begin.didChangeDocument)
        #expect(session.history.isEmpty)

        let update = session.dispatch(.updateComposition(EditorCompositionState(
            markedText: "pinyin",
            replacementSelection: selection,
            markedSelection: NSRange(location: 6, length: 0)
        )))
        #expect(update.didChangeComposition)
        #expect(!update.didChangeDocument)
        #expect(session.history.isEmpty)

        let commit = session.dispatch(.commitComposition(
            "拼",
            replacementSelection: nil,
            source: .typing
        ))
        #expect(commit.didChangeDocument)
        #expect(commit.didChangeComposition)
        #expect(session.state.sourceText == "拼音")
        #expect(session.state.selection.storageRange == NSRange(location: 1, length: 0))
        #expect(session.history.count == 1)
        #expect(session.state.composition == nil)

        _ = session.dispatch(.beginComposition(EditorCompositionState(
            markedText: "x",
            replacementSelection: EditorSelection.storage(
                NSRange(location: 1, length: 0),
                displayState: session.state.displayState
            ),
            markedSelection: NSRange(location: 1, length: 0)
        )))
        let cancel = session.dispatch(.cancelComposition)
        #expect(cancel.didChangeComposition)
        #expect(!cancel.didChangeDocument)
        #expect(session.history.count == 1)
        #expect(session.state.composition == nil)
    }

    @Test func editorSessionExternalReplacementIsolatesHistoryAndSelection() {
        var session = EditorSession(documentId: "A", text: "a", selectedRange: NSRange(location: 1, length: 0))
        session.dispatch(.insertText("b", replacing: nil, source: .typing))
        let revision = session.state.revision
        session.replaceExternalState(text: "ab", selectedStorageRange: NSRange(location: 1, length: 0))
        #expect(session.canUndo)
        #expect(session.state.revision == revision)

        session.replaceExternalState(documentId: "B", text: "ab")
        #expect(session.state.revision > revision)
        #expect(session.state.selection.storageRange == NSRange(location: 0, length: 0))
        #expect(!session.undo().didChangeDocument)
        #expect(session.state.sourceText == "ab")

        session.dispatch(.insertText("x", replacing: nil, source: .typing))
        _ = session.undo()
        #expect(session.canRedo)
        session.replaceExternalState(text: "cd")
        #expect(!session.redo().didChangeDocument)
        #expect(session.state.sourceText == "cd")
    }

    @Test func editorSessionRejectsStaleExternalProjection() {
        var session = EditorSession(documentId: "A", text: "a")
        session.dispatch(.insertText("b", replacing: nil, source: .typing))
        let old = session.state
        session.replacePrecomputedExternalState(
            documentId: "B", text: "# New", parsedDocument: old.parsedDocument, displayState: old.displayState
        )
        #expect(session.state.displayState.storage == "# New")
        #expect(session.state.parsedDocument.text == "# New")
        #expect(!session.canUndo)

        session.dispatch(.insertText("c", replacing: nil, source: .typing))
        session.replacePresentationState(displayState: old.displayState)
        #expect(!session.canUndo)
        #expect(NSMaxRange(session.state.selection.storageRange) <= old.sourceText.utf16.count)
    }

    @Test func editorSessionUndoRedoUsesCoreHistory() {
        var session = EditorSession(text: "abc", selectedRange: NSRange(location: 3, length: 0))
        let edit = MarkdownTextEdit(
            range: NSRange(location: 3, length: 0),
            replacement: "d",
            selectedRange: NSRange(location: 4, length: 0)
        )

        _ = session.dispatch(.applyTextEdit(edit, source: .typing))
        #expect(session.state.sourceText == "abcd")
        #expect(session.canUndo)
        #expect(!session.canRedo)

        let undo = session.undo()
        #expect(undo.didChangeDocument)
        #expect(session.state.sourceText == "abc")
        #expect(session.state.selection.storageRange == NSRange(location: 3, length: 0))
        #expect(!session.canUndo)
        #expect(session.canRedo)

        let redo = session.redo()
        #expect(redo.didChangeDocument)
        #expect(session.state.sourceText == "abcd")
        #expect(session.state.selection.storageRange == NSRange(location: 4, length: 0))
        #expect(session.canUndo)
        #expect(!session.canRedo)
    }

    @Test func editorSessionSplitsInsertionOnlyTextEditsIntoOperationBatches() throws {
        var session = EditorSession(text: "hello", selectedRange: NSRange(location: 0, length: 5))
        let edit = try #require(MarkdownFormattingRules.toggleBold(
            text: "hello",
            selectedRange: NSRange(location: 0, length: 5)
        ))

        let result = session.dispatch(.applyTextEdit(edit, source: .formatting))

        #expect(session.state.sourceText == "**hello**")
        let transaction = try #require(result.transaction)
        #expect(transaction.operations.map(\.range) == [
            NSRange(location: 0, length: 0),
            NSRange(location: 7, length: 0)
        ])
        #expect(transaction.operations.map(\.replacement) == ["**", "**"])
        #expect(transaction.inverseOperations.map(\.range) == [
            NSRange(location: 7, length: 2),
            NSRange(location: 0, length: 2)
        ])

        _ = session.undo()
        #expect(session.state.sourceText == "hello")
        _ = session.redo()
        #expect(session.state.sourceText == "**hello**")
    }

    @Test func editorSessionAppliesBatchOperationsAsOneTransaction() throws {
        var session = EditorSession(text: "abc", selectedRange: NSRange(location: 0, length: 0))
        let result = session.dispatch(.applyOperations([
            EditorOperation(
                range: NSRange(location: 0, length: 0),
                replacement: "[",
                selectedRange: NSRange(location: 1, length: 0)
            ),
            EditorOperation(
                range: NSRange(location: 4, length: 0),
                replacement: "]",
                selectedRange: NSRange(location: 5, length: 0)
            )
        ], source: .formatting))

        #expect(result.didChangeDocument)
        #expect(session.state.sourceText == "[abc]")
        #expect(session.state.selection.storageRange == NSRange(location: 5, length: 0))
        #expect(session.history.count == 1)
        let transaction = try #require(result.transaction)
        #expect(transaction.operations.count == 2)
        #expect(transaction.inverseOperations.count == 2)
        #expect(transaction.inverseOperations.map(\.range) == [
            NSRange(location: 4, length: 1),
            NSRange(location: 0, length: 1)
        ])
        #expect(result.renderPatch.invalidation == .storageRanges([
            NSRange(location: 0, length: 1),
            NSRange(location: 4, length: 1)
        ]))
    }

    @Test func editorSessionUndoRedoRestoresBatchTransactions() {
        var session = EditorSession(text: "abc", selectedRange: NSRange(location: 0, length: 0))
        _ = session.dispatch(.applyOperations([
            EditorOperation(
                range: NSRange(location: 0, length: 0),
                replacement: "[",
                selectedRange: NSRange(location: 1, length: 0)
            ),
            EditorOperation(
                range: NSRange(location: 4, length: 0),
                replacement: "]",
                selectedRange: NSRange(location: 5, length: 0)
            )
        ], source: .formatting))

        let undo = session.undo()
        #expect(undo.didChangeDocument)
        #expect(session.state.sourceText == "abc")
        #expect(session.state.selection.storageRange == NSRange(location: 0, length: 0))
        #expect(!session.canUndo)
        #expect(session.canRedo)

        let redo = session.redo()
        #expect(redo.didChangeDocument)
        #expect(session.state.sourceText == "[abc]")
        #expect(session.state.selection.storageRange == NSRange(location: 5, length: 0))
        #expect(session.canUndo)
        #expect(!session.canRedo)
    }

    @Test func editorSessionRejectsInvalidBatchWithoutPartialMutation() {
        var session = EditorSession(text: "abc", selectedRange: NSRange(location: 0, length: 0))
        let result = session.dispatch(.applyOperations([
            EditorOperation(
                range: NSRange(location: 0, length: 0),
                replacement: "[",
                selectedRange: NSRange(location: 1, length: 0)
            ),
            EditorOperation(
                range: NSRange(location: 99, length: 0),
                replacement: "]",
                selectedRange: NSRange(location: 100, length: 0)
            )
        ], source: .formatting))

        #expect(!result.didChangeDocument)
        #expect(result.transaction == nil)
        #expect(session.state.sourceText == "abc")
        #expect(session.state.selection.storageRange == NSRange(location: 0, length: 0))
        #expect(session.history.isEmpty)
    }

    @Test func editorSessionClearsRedoAfterNewTransaction() {
        var session = EditorSession(text: "abc", selectedRange: NSRange(location: 3, length: 0))
        _ = session.dispatch(.applyTextEdit(
            MarkdownTextEdit(
                range: NSRange(location: 3, length: 0),
                replacement: "d",
                selectedRange: NSRange(location: 4, length: 0)
            ),
            source: .typing
        ))
        _ = session.undo()
        #expect(session.canRedo)

        _ = session.dispatch(.applyTextEdit(
            MarkdownTextEdit(
                range: NSRange(location: 3, length: 0),
                replacement: "x",
                selectedRange: NSRange(location: 4, length: 0)
            ),
            source: .typing
        ))

        #expect(session.state.sourceText == "abcx")
        #expect(session.canUndo)
        #expect(!session.canRedo)
    }

    @Test func editorSessionBoundsUndoAndRedoHistory() {
        var session = EditorSession(
            text: "",
            selectedRange: NSRange(location: 0, length: 0),
            historyLimit: 3
        )

        for value in 0..<5 {
            let location = (session.state.sourceText as NSString).length
            _ = session.dispatch(.applyTextEdit(
                MarkdownTextEdit(
                    range: NSRange(location: location, length: 0),
                    replacement: "\(value)",
                    selectedRange: NSRange(location: location + 1, length: 0)
                ),
                source: .typing
            ))
        }

        #expect(session.state.sourceText == "01234")
        #expect(session.history.count == 3)

        _ = session.undo()
        _ = session.undo()
        _ = session.undo()

        #expect(session.state.sourceText == "01")
        #expect(session.history.isEmpty)
        #expect(session.redoHistory.count == 3)

        _ = session.redo()
        _ = session.redo()
        _ = session.redo()

        #expect(session.state.sourceText == "01234")
        #expect(session.history.count == 3)
        #expect(session.redoHistory.isEmpty)
    }

    private static func tableColumns(from kind: MarkdownMarkupKind) -> [MarkdownTableColumn]? {
        guard case .table(let columns) = kind else { return nil }
        return columns
    }

    private static func orderedListStart(from kind: MarkdownMarkupKind) -> Int? {
        guard case .orderedList(let startIndex, _) = kind else { return nil }
        return startIndex
    }

    private static let markdownItCompatibilitySample = #"""
---
__Advertisement :)__

- __[pica](https://nodeca.github.io/pica/demo/)__ - high quality and fast image
  resize in browser.
- __[babelfish](https://github.com/nodeca/babelfish/)__ - developer friendly
  i18n with plurals support and easy syntax.

You will like those projects!

---

# h1 Heading 8-)
## h2 Heading
### h3 Heading
#### h4 Heading
##### h5 Heading
###### h6 Heading


## Horizontal Rules

___

---

***


## Typographic replacements

Enable typographer option to see result.

(c) (C) (r) (R) (tm) (TM) (p) (P) +-

test.. test... test..... test?..... test!....

!!!!!! ???? ,,  -- ---

"Smartypants, double quotes" and 'single quotes'


## Emphasis

**This is bold text**

__This is bold text__

*This is italic text*

_This is italic text_

~~Strikethrough~~


## Blockquotes


> Blockquotes can also be nested...
>> ...by using additional greater-than signs right next to each other...
> > > ...or with spaces between arrows.


## Lists

Unordered

+ Create a list by starting a line with `+`, `-`, or `*`
+ Sub-lists are made by indenting 2 spaces:
  - Marker character change forces new list start:
    * Ac tristique libero volutpat at
    + Facilisis in pretium nisl aliquet
    - Nulla volutpat aliquam velit
+ Very easy!

Ordered

1. Lorem ipsum dolor sit amet
2. Consectetur adipiscing elit
3. Integer molestie lorem at massa


1. You can use sequential numbers...
1. ...or keep all the numbers as `1.`

Start numbering with offset:

57. foo
1. bar


## Code

Inline `code`

Indented code

    // Some comments
    line 1 of code
    line 2 of code
    line 3 of code


Block code "fences"

```
Sample text here...
```

Syntax highlighting

``` js
var foo = function (bar) {
  return bar++;
};

console.log(foo(5));
```

## Tables

| Option | Description |
| ------ | ----------- |
| data   | path to data files to supply the data that will be passed into templates. |
| engine | engine to be used for processing templates. Handlebars is the default. |
| ext    | extension to be used for dest files. |

Right aligned columns

| Option | Description |
| ------:| -----------:|
| data   | path to data files to supply the data that will be passed into templates. |
| engine | engine to be used for processing templates. Handlebars is the default. |
| ext    | extension to be used for dest files. |


## Links

[link text](http://dev.nodeca.com)

[link with title](http://nodeca.github.io/pica/demo/ "title text!")

Autoconverted link https://github.com/nodeca/pica (enable linkify to see)


## Images

![Minion](https://octodex.github.com/images/minion.png)
![Stormtroopocat](https://octodex.github.com/images/stormtroopocat.jpg "The Stormtroopocat")

Like links, Images also have a footnote style syntax

![Alt text][id]

With a reference later in the document defining the URL location:

[id]: https://octodex.github.com/images/dojocat.jpg  "The Dojocat"


## Plugins

The killer feature of `markdown-it` is very effective support of
[syntax plugins](https://www.npmjs.org/browse/keyword/markdown-it-plugin).


### [Emojies](https://github.com/markdown-it/markdown-it-emoji)

> Classic markup: :wink: :cry: :laughing: :yum:
>
> Shortcuts (emoticons): :-) :-( 8-) ;)

see [how to change output](https://github.com/markdown-it/markdown-it-emoji#change-output) with twemoji.


### [Subscript](https://github.com/markdown-it/markdown-it-sub) / [Superscript](https://github.com/markdown-it/markdown-it-sup)

- 19^th^
- H~2~O


### [\<ins>](https://github.com/markdown-it/markdown-it-ins)

++Inserted text++


### [\<mark>](https://github.com/markdown-it/markdown-it-mark)

==Marked text==


### [Footnotes](https://github.com/markdown-it/markdown-it-footnote)

Footnote 1 link[^first].

Footnote 2 link[^second].

Inline footnote^[Text of inline footnote] definition.

Duplicated footnote reference[^second].

[^first]: Footnote **can have markup**

    and multiple paragraphs.

[^second]: Footnote text.


### [Definition lists](https://github.com/markdown-it/markdown-it-deflist)

Term 1

:   Definition 1
with lazy continuation.

Term 2 with *inline markup*

:   Definition 2

        { some code, part of Definition 2 }

    Third paragraph of definition 2.

_Compact style:_

Term 1
  ~ Definition 1

Term 2
  ~ Definition 2a
  ~ Definition 2b


### [Abbreviations](https://github.com/markdown-it/markdown-it-abbr)

This is HTML abbreviation example.

It converts "HTML", but keep intact partial entries like "xxxHTMLyyy" and so on.

*[HTML]: Hyper Text Markup Language

### [Custom containers](https://github.com/markdown-it/markdown-it-container)

::: warning
*here be dragons*
:::
"""#
}

private struct MarkupKindCollector: MarkdownMarkupVisitor {
    var kinds: [MarkdownMarkupKind] = []

    mutating func defaultVisit(_ node: MarkdownMarkupNode) {
        kinds.append(node.kind)
        for child in node.children {
            visit(child)
        }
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

private struct TestRenderExtension: EditorRenderExtension {
    let storageRange: NSRange

    func renderLayers(for context: EditorRenderContext) -> [EditorRenderLayer] {
        [
            EditorRenderLayer(
                id: "test-layer",
                kind: .overlay,
                storageRange: storageRange,
                displayRange: context.displayState.displayRange(forStorageRange: storageRange),
                styles: [.font(.heading(level: 1))],
                metadata: ["sourceLength": "\((context.sourceText as NSString).length)"]
            )
        ]
    }
}

private final class CountingSyntaxHighlighter: SyntaxHighlightingService, @unchecked Sendable {
    var callCount = 0

    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        callCount += 1
        return [SyntaxHighlightSpan(range: NSRange(location: 0, length: min(3, (code as NSString).length)), tokenKind: "keyword")]
    }
}

private final class FixedLayoutBridge: MarkdownTextLayoutBridge {
    var documentLength: Int
    var viewportBounds: CGRect
    var caretRects: [Int: CGRect]
    var contentRects: [NSRange: CGRect]
    var lineFragmentRects: [NSRange: CGRect]
    var hitLocations: [(CGPoint, Int)]

    init(
        documentLength: Int,
        viewportBounds: CGRect = CGRect(x: 0, y: 0, width: 320, height: 480),
        caretRects: [Int: CGRect] = [:],
        contentRects: [NSRange: CGRect] = [:],
        lineFragmentRects: [NSRange: CGRect] = [:],
        hitLocations: [(CGPoint, Int)] = []
    ) {
        self.documentLength = documentLength
        self.viewportBounds = viewportBounds
        self.caretRects = caretRects
        self.contentRects = contentRects
        self.lineFragmentRects = lineFragmentRects
        self.hitLocations = hitLocations
    }

    func ensureLayout(for characterRange: NSRange) {}

    func visibleCharacterRange(in viewport: CGRect) -> NSRange? {
        NSRange(location: 0, length: documentLength)
    }

    func caretRect(for characterRange: NSRange) -> CGRect? {
        caretRects[characterRange.location]
    }

    func contentRect(for characterRange: NSRange) -> CGRect? {
        if let exact = contentRects[characterRange] {
            return exact
        }
        return contentRects.first { key, _ in
            NSIntersectionRange(key, characterRange).length > 0
        }?.value
    }

    func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment] {
        if let rect = lineFragmentRects[characterRange] {
            return [MarkdownLineFragment(characterRange: characterRange, usedRect: rect, typographicBounds: rect)]
        }
        if let match = lineFragmentRects.first(where: { key, _ in
            NSIntersectionRange(key, characterRange).length > 0
        }) {
            return [MarkdownLineFragment(characterRange: characterRange, usedRect: match.value, typographicBounds: match.value)]
        }
        guard let rect = contentRect(for: characterRange) else { return [] }
        return [MarkdownLineFragment(characterRange: characterRange, usedRect: rect, typographicBounds: rect)]
    }

    func characterIndex(at contentPoint: CGPoint) -> Int? {
        hitLocations.first { point, _ in
            point.x == contentPoint.x && point.y == contentPoint.y
        }?.1
    }
}
