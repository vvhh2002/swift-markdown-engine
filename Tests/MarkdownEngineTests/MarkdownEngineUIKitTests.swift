#if canImport(UIKit)
import Foundation
import Testing
import SwiftUI
import UIKit
import MarkdownEngineCore
import MarkdownEngineCodeBlocks
import MarkdownEngineDiagrams
import MarkdownEngineLatex
@testable import MarkdownEngineUIKit

@Suite("MarkdownEngineUIKit")
struct MarkdownEngineUIKitTests {
    @Test func uiKitStyleApplierMapsSemanticPlanToAttributes() {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let codeFont = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [
                .font(.code),
                .codeBlockBackground,
                .syntaxToken(kind: "keyword"),
                .paragraph(.blockQuote(level: 2))
            ],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: MarkdownEditorConfiguration(
                theme: UIKitTheme(syntaxTokenColors: ["keyword": .systemPurple])
            )
        )

        #expect(attrs[.font] as? UIFont == codeFont)
        #expect(attrs[.backgroundColor] is UIColor)
        #expect(attrs[.foregroundColor] is UIColor)
        let quoteParagraph = attrs[.paragraphStyle] as? NSParagraphStyle
        #expect(quoteParagraph?.headIndent == MarkdownCoreConfiguration.default.blockQuote.indentPerLevel * 2)
        #expect(attrs[.blockQuoteLevel] as? Int == 2)
        #expect(attrs[.blockQuoteBarColor] is UIColor)

        let ruleAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.horizontalRule],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect(ruleAttrs[.horizontalRule] as? Bool == true)
        #expect(ruleAttrs[.horizontalRuleColor] is UIColor)
        #expect(ruleAttrs[.paragraphStyle] is NSParagraphStyle)

        let strikeAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.strikethrough],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect(strikeAttrs[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(strikeAttrs[.strikethroughColor] is UIColor)

        let underlineAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.underline],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect(underlineAttrs[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)

        let highlightAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.highlight],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect(highlightAttrs[.backgroundColor] is UIColor)

        let subscriptAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.subscriptText],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect((subscriptAttrs[.baselineOffset] as? CGFloat ?? 0) < 0)
        #expect(((subscriptAttrs[.font] as? UIFont)?.pointSize ?? 0) < baseFont.pointSize)

        let superscriptAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.superscriptText],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect((superscriptAttrs[.baselineOffset] as? CGFloat ?? 0) > 0)
        #expect(((superscriptAttrs[.font] as? UIFont)?.pointSize ?? 0) < baseFont.pointSize)

        let abbreviationAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.abbreviation],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        #expect(abbreviationAttrs[.underlineStyle] as? Int == (
            NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
        ))
    }

    @Test func uiKitStyleApplierUsesSemanticListIndentLevel() throws {
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.list(indentLevel: 2, checked: nil))],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default
        )
        let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)

        #expect(paragraph.firstLineHeadIndent == MarkdownCoreConfiguration.default.lists.indentPerLevel * 2)
        #expect(paragraph.headIndent == MarkdownCoreConfiguration.default.lists.indentPerLevel * 3)
    }

    @Test func uiKitStyleApplierUsesConfiguredParagraphAlignment() throws {
        let configuration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(paragraph: ParagraphStyle(alignment: .right))
        )
        let bodyAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.body)],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: configuration
        )
        let headingAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.heading(level: 1))],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: configuration
        )
        let codeAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.codeBlock)],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: configuration
        )

        #expect((bodyAttrs[.paragraphStyle] as? NSParagraphStyle)?.alignment == .right)
        #expect((headingAttrs[.paragraphStyle] as? NSParagraphStyle)?.alignment == .right)
        #expect((codeAttrs[.paragraphStyle] as? NSParagraphStyle)?.alignment == .natural)
    }

    @Test func uiKitStyleApplierUsesThemeElementColors() throws {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let codeFont = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let theme = UIKitTheme(
            inlineCodeText: .black,
            inlineCodeBackground: .cyan,
            codeBlockBackground: .red,
            blockQuoteBackground: .brown,
            blockQuoteBar: .orange,
            tableBorder: .purple,
            tableHeaderBackground: .green,
            tableAlternateRowBackground: .yellow,
            horizontalRule: .blue,
            highlightBackground: .magenta,
            tableHeaderFontWeight: 0
        )
        let configuration = MarkdownEditorConfiguration(theme: theme)

        let inlineAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.font(.code), .codeBlockBackground],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let codeBlockAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.font(.code), .codeBlockBackground, .paragraph(.codeBlock)],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let quoteAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.blockQuote(level: 1))],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let rowAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.bodyRow(row: 1))],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let headerAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.headerCell(column: 0, alignment: .left))],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let ruleAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.horizontalRule],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )
        let highlightAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.highlight],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: configuration
        )

        #expect(inlineAttrs[.backgroundColor] as? UIColor == UIColor.cyan)
        #expect(inlineAttrs[.foregroundColor] as? UIColor == UIColor.black)
        #expect(codeBlockAttrs[.backgroundColor] == nil)
        #expect(quoteAttrs[.blockQuoteBarColor] as? UIColor == UIColor.orange)
        #expect(quoteAttrs[.blockQuoteBackgroundColor] as? UIColor == UIColor.brown)
        #expect(rowAttrs[.markdownTableBorderColor] as? UIColor == UIColor.purple)
        #expect(rowAttrs[.markdownTableAlternateRowBackgroundColor] as? UIColor == UIColor.yellow)
        #expect(rowAttrs[.markdownTableRowIndex] as? Int == 1)
        #expect(headerAttrs[.markdownTableHeaderBackgroundColor] as? UIColor == UIColor.green)
        #expect(headerAttrs[.backgroundColor] as? UIColor == UIColor.green)
        #expect(ruleAttrs[.horizontalRuleColor] as? UIColor == UIColor.blue)
        #expect(highlightAttrs[.backgroundColor] as? UIColor == UIColor.magenta)
    }

    @Test func uiKitStyleApplierMarksCodeBlockParagraphsForCustomDrawing() throws {
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.codeBlock), .codeBlockBackground],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default
        )

        #expect(attrs[.markdownCodeBlock] as? Bool == true)
        #expect(attrs[.backgroundColor] == nil)
        #expect(attrs[.paragraphStyle] is NSParagraphStyle)
    }

    @Test func uiKitStyleApplierUsesLineHeightMultiplier() throws {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let configuration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(
                paragraph: ParagraphStyle(lineHeightExtraSpacing: 2, lineHeightMultiplier: 1.5)
            )
        )
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.body)],
            baseFont: baseFont,
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: configuration
        )
        let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)

        #expect(paragraph.minimumLineHeight > ceil(baseFont.lineHeight) + 2)
    }

    @Test func uiKitStyleApplierCompensatesWYSIWYGListIndentWhitespace() throws {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let configuration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.paragraph(.list(indentLevel: 2, checked: nil))],
            baseFont: baseFont,
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: configuration
        )
        let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)
        let visibleIndentWidth = ("    " as NSString).size(withAttributes: [.font: baseFont]).width
        let expected = configuration.core.lists.indentPerLevel * 2 - visibleIndentWidth

        #expect(abs(paragraph.firstLineHeadIndent - expected) < 0.5)
        #expect(paragraph.headIndent == configuration.core.lists.indentPerLevel * 3)
    }

    @Test func uiKitStyleApplierDecodesHighlighterBridgeTokenColors() {
        let tokenKind = UIKitHighlighterSwiftBridge.tokenKind(for: .systemRed)
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.syntaxToken(kind: tokenKind)],
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default
        )

        #expect(attrs[.foregroundColor] is UIColor)
    }

    @Test func uiKitStyleApplierMapsTableSemanticsToVisualAttributes() {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let codeFont = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let tableAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.table)],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )
        let headerAttrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.headerCell(column: 0, alignment: .left))],
            baseFont: baseFont,
            codeFont: codeFont,
            configuration: .default
        )

        #expect(tableAttrs[.markdownTable] as? Bool == true)
        #expect(tableAttrs[.markdownTableBorderColor] is UIColor)
        #expect(tableAttrs[.paragraphStyle] is NSParagraphStyle)
        #expect(tableAttrs[.backgroundColor] == nil)
        #expect(tableAttrs[.font] == nil)
        #expect(headerAttrs[.markdownTableHeader] as? Bool == true)
        #expect(headerAttrs[.backgroundColor] is UIColor)
        #expect(headerAttrs[.font] is UIFont)
    }

    @Test func uiKitStyleApplierMapsTableColumnAlignmentToTabStops() throws {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.columnLayout(columns: [
                MarkdownTableColumn(index: 0, alignment: .left),
                MarkdownTableColumn(index: 1, alignment: .center),
                MarkdownTableColumn(index: 2, alignment: .right)
            ]))],
            baseFont: baseFont,
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default
        )
        let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)
        let tabStops = paragraph.tabStops
        let tabInterval = paragraph.defaultTabInterval

        #expect(tabStops.count >= 3)
        #expect(tabStops[0].alignment == .left)
        #expect(tabStops[1].alignment == .center)
        #expect(tabStops[2].alignment == .right)
        #expect(abs(tabStops[0].location - 6) < 0.5)
        #expect(abs(tabStops[1].location - (tabInterval * 1.5 - 6)) < 0.5)
        #expect(abs(tabStops[2].location - (tabInterval * 3 - 18)) < 0.5)
    }

    @Test func uiKitStyleApplierExpandsTrailingRightAlignedTableColumnToLayoutWidth() throws {
        let baseFont = UIFont.systemFont(ofSize: 16)
        let attrs = MarkdownStyleApplierUIKit.attributes(
            for: [.table(.columnLayout(columns: [
                MarkdownTableColumn(index: 0, alignment: .right),
                MarkdownTableColumn(index: 1, alignment: .right)
            ]))],
            baseFont: baseFont,
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: .default,
            tableLayoutWidth: 900
        )
        let paragraph = try #require(attrs[.paragraphStyle] as? NSParagraphStyle)
        let tabStops = paragraph.tabStops
        let tabInterval = paragraph.defaultTabInterval

        #expect(tabStops[0].alignment == .right)
        #expect(tabStops[1].alignment == .right)
        #expect(abs(tabStops[0].location - (tabInterval - 18)) < 0.5)
        #expect(abs(tabStops[1].location - (900 - 18)) < 0.5)
    }

    @Test func uiKitHighlighterBridgeAcceptsAppearanceUpdates() {
        let highlighter = UIKitHighlighterSwiftBridge(
            lightTheme: "atom-one-light",
            darkTheme: "atom-one-dark"
        )

        highlighter.updateUserInterfaceStyle(.dark)
        let spans = highlighter.highlight(code: "let value = 1", language: "swift")

        #expect(!spans.isEmpty)
    }

    @Test func uiKitSwiftMathBridgeRendersLatexImage() throws {
        let renderer = UIKitSwiftMathBridge()
        let result = try #require(renderer.render(
            latex: "x",
            fontSize: 16,
            theme: .default
        ))

        #expect(result.image.size.width > 0)
        #expect(result.size.height > 0)
        #expect(result.baselineOffset > 0)
    }

    @Test func uiKitSwiftMathBridgeRendersNestedLatexDelimiters() throws {
        let renderer = UIKitSwiftMathBridge()
        let result = try #require(renderer.render(
            latex: #"$$\(\sqrt{3x-1}+(1+x)^2\)$$"#,
            fontSize: 16,
            theme: .default
        ))

        #expect(result.image.size.width > 0)
        #expect(result.size.height > 0)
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
    @Test func uiKitWikiLinkInteractionCallsHandlerAndSuppressesSystemOpen() throws {
        var storageText = ""
        var isWikiLinkActive = true
        var openedTarget: String?
        var inlineSelectionCleared = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: { state in
                inlineSelectionCleared = state == nil
            }
        )
        let url = try #require(UIKitMarkdownLink.wikiLinkURL(id: "node 1"))
        let textView = NativeUITextView()
        textView.text = "Node"

        let shouldOpen = coordinator.textView(
            textView,
            shouldInteractWith: url,
            in: NSRange(location: 0, length: 4),
            interaction: .invokeDefaultAction
        )

        #expect(!shouldOpen)
        #expect(!isWikiLinkActive)
        #expect(inlineSelectionCleared)
        #expect(openedTarget == "node 1")
        #expect(textView.selectedRange == NSRange(location: 4, length: 0))
    }

    @MainActor
    @Test func uiKitInternalHeadingLinkInteractionCallsNavigationHandler() throws {
        let storageText = """
        # Details

        [Go](#details)
        """
        var bindingText = storageText
        var isWikiLinkActive = true
        var openedTarget: String?
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = storageText
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .source)
        let url = try #require(MarkdownInternalLinkTarget.url(for: "#details"))

        let shouldOpen = coordinator.textView(
            textView,
            shouldInteractWith: url,
            in: (storageText as NSString).range(of: "Go"),
            interaction: .invokeDefaultAction
        )

        #expect(!shouldOpen)
        #expect(isWikiLinkActive)
        #expect(openedTarget == "#details")
    }

    @Test func uiKitTocRenderUsesOutlineData() throws {
        let storageText = """
        [TOC]

        # Intro
        ## Details
        """
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        let tocRange = try #require(state.outline.tocMarkers.first?.displayRange)
        let tocRequest = try #require(state.segments.compactMap { segment -> MarkdownTOCRequest? in
            if case .atom(.tableOfContents(let request)) = segment.kind { return request }
            return nil
        }.first)

        #expect((state.display as NSString).substring(with: tocRange) == MarkdownDisplayService.objectReplacementCharacter)
        #expect(state.outline.items.map(\.title) == ["Intro", "Details"])
        #expect(tocRequest.items.map(\.title) == ["Intro", "Details"])
        #expect(state.outline.item(forInternalLinkDestination: "#details")?.level == 2)
    }

    @MainActor
    @Test func uiKitExternalLinkInteractionUsesDefaultSystemHandling() throws {
        var storageText = ""
        var isWikiLinkActive = true
        var openedTarget: String?
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let url = try #require(URL(string: "https://example.com"))

        let shouldOpen = coordinator.textView(
            NativeUITextView(),
            shouldInteractWith: url,
            in: NSRange(location: 0, length: 7),
            interaction: .invokeDefaultAction
        )

        #expect(shouldOpen)
        #expect(isWikiLinkActive)
        #expect(openedTarget == nil)
    }

    @Test func uiKitServicesExposeFindBusAndHighlightTheme() {
        let scrollName = Notification.Name("find.scroll")
        let clearName = Notification.Name("find.clear")
        let highlightName = Notification.Name("highlight.ranges")
        let clearHighlightName = Notification.Name("highlight.clear")
        let boldName = Notification.Name("format.bold")
        let italicName = Notification.Name("format.italic")
        let boldStateName = Notification.Name("format.bold.state")
        let italicStateName = Notification.Name("format.italic.state")
        let inlineCodeName = Notification.Name("format.inline-code")
        let inlineCodeStateName = Notification.Name("format.inline-code.state")
        let codeBlockName = Notification.Name("format.code-block")
        let codeBlockStateName = Notification.Name("format.code-block.state")
        let linkName = Notification.Name("format.link")
        let linkStateName = Notification.Name("format.link.state")
        let wikiLinkName = Notification.Name("format.wiki-link")
        let wikiLinkStateName = Notification.Name("format.wiki-link.state")
        let applyHeadingName = Notification.Name("format.heading.apply")
        let headingName = Notification.Name("format.heading.state")
        let applyListName = Notification.Name("format.list.apply")
        let listName = Notification.Name("format.list.state")
        let taskName = Notification.Name("format.task")
        let taskAvailabilityName = Notification.Name("format.task.availability")
        let tableName = Notification.Name("format.table")
        let tableAvailabilityName = Notification.Name("format.table.availability")
        let bus = MarkdownEditorBus(
            applyBoldRequest: boldName,
            applyItalicRequest: italicName,
            applyInlineCodeRequest: inlineCodeName,
            applyCodeBlockRequest: codeBlockName,
            applyLinkRequest: linkName,
            applyWikiLinkRequest: wikiLinkName,
            applyHeadingRequest: applyHeadingName,
            applyListRequest: applyListName,
            applyTaskCheckboxToggleRequest: taskName,
            applyTableEditRequest: tableName,
            selectionBoldDidChange: boldStateName,
            selectionItalicDidChange: italicStateName,
            selectionInlineCodeDidChange: inlineCodeStateName,
            selectionCodeBlockDidChange: codeBlockStateName,
            selectionLinkDidChange: linkStateName,
            selectionWikiLinkDidChange: wikiLinkStateName,
            selectionHeadingDidChange: headingName,
            selectionListDidChange: listName,
            selectionTaskCheckboxAvailabilityDidChange: taskAvailabilityName,
            selectionTableEditAvailabilityDidChange: tableAvailabilityName,
            findScrollToRange: scrollName,
            findClearHighlights: clearName,
            highlightRangesRequest: highlightName,
            clearRangeHighlightsRequest: clearHighlightName
        )
        let theme = UIKitTheme(
            findMatchHighlight: .systemGreen,
            findCurrentMatchHighlight: .systemOrange
        )
        let services = MarkdownEditorServices(bus: bus)

        #expect(services.bus.applyBoldRequest == boldName)
        #expect(services.bus.applyItalicRequest == italicName)
        #expect(services.bus.applyInlineCodeRequest == inlineCodeName)
        #expect(services.bus.applyCodeBlockRequest == codeBlockName)
        #expect(services.bus.applyLinkRequest == linkName)
        #expect(services.bus.applyWikiLinkRequest == wikiLinkName)
        #expect(services.bus.applyHeadingRequest == applyHeadingName)
        #expect(services.bus.applyListRequest == applyListName)
        #expect(services.bus.applyTaskCheckboxToggleRequest == taskName)
        #expect(services.bus.applyTableEditRequest == tableName)
        #expect(services.bus.selectionBoldDidChange == boldStateName)
        #expect(services.bus.selectionItalicDidChange == italicStateName)
        #expect(services.bus.selectionInlineCodeDidChange == inlineCodeStateName)
        #expect(services.bus.selectionCodeBlockDidChange == codeBlockStateName)
        #expect(services.bus.selectionLinkDidChange == linkStateName)
        #expect(services.bus.selectionWikiLinkDidChange == wikiLinkStateName)
        #expect(services.bus.selectionHeadingDidChange == headingName)
        #expect(services.bus.selectionListDidChange == listName)
        #expect(services.bus.selectionTaskCheckboxAvailabilityDidChange == taskAvailabilityName)
        #expect(services.bus.selectionTableEditAvailabilityDidChange == tableAvailabilityName)
        #expect(services.bus.findScrollToRange == scrollName)
        #expect(services.bus.findClearHighlights == clearName)
        #expect(services.bus.highlightRangesRequest == highlightName)
        #expect(services.bus.clearRangeHighlightsRequest == clearHighlightName)
        #expect(theme.findMatchHighlight.isEqual(UIColor.systemGreen))
        #expect(theme.findCurrentMatchHighlight.isEqual(UIColor.systemOrange))
    }

    @MainActor
    @Test func uiKitNativeTextViewUsesCompletionProvider() {
        let textView = NativeUITextView()
        textView.text = "alp"
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(completions: UIKitFixedCompletionProvider(values: ["alpha", "alpine"]))
        )

        let completions = textView.markdownCompletions(forPartialWordRange: NSRange(location: 0, length: 3))

        #expect(completions == ["alpha", "alpine"])
    }

    @MainActor
    @Test func uiKitNativeTextViewUsesEmojiCompletionProvider() {
        let resolver = StaticEmojiShortcodeResolver(mapping: ["smile": "\u{1F604}"])
        let textView = NativeUITextView()
        textView.text = ":smi"
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(
                completions: EmojiMarkdownCompletionProvider(resolver: resolver),
                emoji: resolver
            )
        )

        let completions = textView.markdownCompletions(forPartialWordRange: NSRange(location: 1, length: 3))

        #expect(completions == [":smile:"])
    }

    @MainActor
    @Test func uiKitNativeTextViewInstallsTableRowKeyboardShortcuts() throws {
        let textView = NativeUITextView()
        let commands = try #require(textView.keyCommands)

        let insertCommand = try #require(commands.first {
            $0.input == "\r" && $0.modifierFlags == [.command]
        })
        let deleteCommand = try #require(commands.first {
            $0.input == "\u{8}" && $0.modifierFlags == [.command, .shift]
        })
        let controlInsertCommand = try #require(commands.first {
            $0.input == "\r" && $0.modifierFlags == [.control]
        })
        let controlDeleteCommand = try #require(commands.first {
            $0.input == "\u{8}" && $0.modifierFlags == [.control, .shift]
        })

        #expect(insertCommand.wantsPriorityOverSystemBehavior)
        #expect(deleteCommand.wantsPriorityOverSystemBehavior)
        #expect(controlInsertCommand.wantsPriorityOverSystemBehavior)
        #expect(controlDeleteCommand.wantsPriorityOverSystemBehavior)
    }

    @MainActor
    @Test func uiKitNativeTextViewAppliesNoWrapAndLineNumberPolicy() throws {
        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 160))
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(
                textLayout: TextLayoutPolicy(lineWrapping: .noWrap, showsLineNumbers: true, lineNumberGutterWidth: 60)
            )
        )

        textView.applyMarkdownTextLayoutPolicy()

        #expect(textView.textContainer.widthTracksTextView == false)
        #expect(textView.textContainer.size.width > 1_000)
        #expect(textView.showsHorizontalScrollIndicator)

        let gutter = try #require(textView.subviews.compactMap { $0 as? MarkdownLineNumberGutterView }.first)
        #expect(gutter.frame.width == 60)

        textView.contentOffset = CGPoint(x: 12, y: 40)

        #expect(gutter.frame.origin == CGPoint(x: 12, y: 40))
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

    @MainActor
    @Test func uiKitLayoutBridgeReturnsTextViewContentCoordinates() throws {
        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 220))
        textView.textContainerInset = UIEdgeInsets(top: 31, left: 17, bottom: 11, right: 13)
        textView.textContainer.lineFragmentPadding = 5
        textView.font = .systemFont(ofSize: 16)
        textView.baseMarkdownFont = .systemFont(ofSize: 16)
        textView.text = "alpha\nbeta"
        textView.layoutIfNeeded()

        let range = NSRange(location: 0, length: 5)
        textView.markdownLayoutBridge.ensureLayout(for: range)

        let contentRect = try #require(textView.markdownLayoutBridge.contentRect(for: range))
        #expect(contentRect.minX >= textView.textContainerInset.left)
        #expect(contentRect.minY >= textView.textContainerInset.top)

        let fragment = try #require(textView.markdownLayoutBridge.lineFragments(for: range).first)
        #expect(fragment.usedRect.minX >= textView.textContainerInset.left)
        #expect(fragment.usedRect.minY >= textView.textContainerInset.top)
        #expect(fragment.typographicBounds.minX >= textView.textContainerInset.left)
        #expect(fragment.typographicBounds.minY >= textView.textContainerInset.top)

        let firstLineViewport = CGRect(
            x: 0,
            y: textView.textContainerInset.top,
            width: textView.bounds.width,
            height: max(contentRect.height, 1)
        )
        let visibleRange = try #require(textView.markdownLayoutBridge.visibleCharacterRange(in: firstLineViewport))
        #expect(visibleRange.location <= range.location)
        #expect(NSIntersectionRange(visibleRange, range).length > 0)
    }

    @MainActor
    @Test func nativeTextViewUsesImagePasteHook() {
        let textView = NativeUITextView()
        textView.text = "before after"
        textView.selectedRange = NSRange(location: 6, length: 0)
        textView.onPasteImage = { _ in "![[Pasted]]" }
        textView.applyCorePasteEdit = { edit in
            applyUIKitPasteEdit(edit, to: textView)
            return true
        }

        textView.paste(nil)

        #expect(textView.text == "before\n![[Pasted]]\n after")
        #expect(textView.selectedRange.location == 19)
    }

    @MainActor
    @Test func nativeTextViewPastesHTMLClipboardAsMarkdown() {
        let textView = NativeUITextView()
        textView.text = ""
        textView.selectedRange = NSRange(location: 0, length: 0)
        textView.applyCorePasteEdit = { edit in
            applyUIKitPasteEdit(edit, to: textView)
            return true
        }
        UIPasteboard.general.items = [[
            "public.html": "<h2>Imported</h2><p><strong>Bold</strong> <a href=\"https://example.com\">link</a></p>"
        ]]

        textView.paste(nil)

        #expect(textView.text == "## Imported\n\n**Bold** [link](https://example.com)")
    }

    @MainActor
    @Test func nativeTextViewCopyPublishesMarkdownAndHTMLClipboardFlavors() {
        let textView = NativeUITextView()
        textView.text = "# Title\n\n**Bold**"
        textView.selectedRange = NSRange(location: 0, length: (textView.text as NSString).length)

        textView.copy(nil)

        #expect(UIPasteboard.general.string == "# Title\n\n**Bold**")
        #expect(UIPasteboard.general.value(forPasteboardType: MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0]) as? String == "# Title\n\n**Bold**")
        #expect((UIPasteboard.general.value(forPasteboardType: "public.html") as? String)?.contains("<h1>Title</h1>") == true)
    }

    @MainActor
    @Test func uiKitCoordinatorReportsInlineSelectionAndAppliesReplacement() throws {
        var storageText = "[[Old|old-id]]"
        var isWikiLinkActive = false
        var reportedState: InlineSelectionState?
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: { reportedState = $0 }
        )
        let displayState = WikiLinkService.makeDisplayState(from: storageText)
        coordinator.wikiLinkMetadata = displayState.metadata
        coordinator.lastSyncedText = storageText

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = NSRange(location: 3, length: 0)

        coordinator.textViewDidChangeSelection(textView)

        let state = try #require(reportedState)
        #expect(isWikiLinkActive)
        #expect(state.kind == .wikiLink)
        #expect(state.selection.displayRange == NSRange(location: 0, length: 7))

        coordinator.applyInlineReplacement(
            InlineReplacementRequest(
                documentId: "default",
                selection: state.selection,
                storageFragment: "[[New|new-id]]",
                isImageEmbedMode: false
            ),
            to: textView
        )

        #expect(textView.text == "[[New]]")
        #expect(storageText == "[[New|new-id]]")
        #expect(textView.selectedRange == NSRange(location: 7, length: 0))
    }

    @MainActor
    @Test func uiKitCoordinatorReportsCodeBlockSelections() {
        var storageText = ""
        var isWikiLinkActive = false
        var selections: [CodeBlockSelection] = []
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.onCodeBlockSelectionChange = { selections = $0 }

        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 320))
        textView.text = "outside\n```swift\nlet value = 1\n```\n"
        textView.selectedRange = NSRange(location: 0, length: 0)

        coordinator.updateCodeBlockSelections(in: textView)

        #expect(selections.count == 1)
        #expect(selections.first?.language == "swift")
        #expect(selections.first?.code.contains("let value = 1") == true)
    }

    @MainActor
    @Test func uiKitCoordinatorReportsTableSelection() async throws {
        var storageText = ""
        var isWikiLinkActive = false
        var selection: TableSelection?
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.onTableSelectionChange = { selection = $0 }

        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 360, height: 320))
        textView.text = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        textView.selectedRange = (textView.text as NSString).range(of: "1")
        textView.layoutIfNeeded()

        coordinator.updateTableSelection(in: textView)
        try await Task.sleep(for: .milliseconds(20))

        let tableSelection = try #require(selection)
        #expect(tableSelection.columnCount == 2)
        #expect(tableSelection.bodyRowCount == 1)
        #expect(tableSelection.selectedColumnIndex == 1)
        #expect(tableSelection.currentColumnAlignment == .right)
        #expect(tableSelection.availability.canApply(.resizeTable))
    }

    @MainActor
    @Test func uiKitCoordinatorSuppressesTableToolbarForSourcePreviewTables() async throws {
        let storageText = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        var boundText = storageText
        var isWikiLinkActive = false
        var reports: [TableSelection?] = []
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.onTableSelectionChange = { reports.append($0) }

        let configuration = MarkdownCoreConfiguration(
            editingMode: .source,
            sourcePreviews: .all
        )
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration
        )
        coordinator.displayState = state

        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 360, height: 320))
        textView.text = state.display
        let storageSelection = (storageText as NSString).range(of: "1")
        let displaySelection = state.displayRange(forStorageRange: storageSelection)
        #expect(displaySelection.location != NSNotFound)
        textView.selectedRange = displaySelection
        textView.layoutIfNeeded()

        coordinator.updateTableSelection(in: textView)
        try await Task.sleep(for: .milliseconds(20))

        #expect(reports.count == 1)
        #expect(reports[0] == nil)
    }

    @MainActor
    @Test func uiKitCoordinatorCoalescesUnchangedTableSelectionReports() async throws {
        var storageText = ""
        var isWikiLinkActive = false
        var reports: [TableSelection?] = []
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.onTableSelectionChange = { reports.append($0) }

        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 360, height: 320))
        textView.text = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        textView.selectedRange = (textView.text as NSString).range(of: "1")
        textView.layoutIfNeeded()

        coordinator.updateTableSelection(in: textView)
        coordinator.updateTableSelection(in: textView)
        try await Task.sleep(for: .milliseconds(20))

        #expect(reports.count == 1)
        let latest = try #require(reports.last ?? nil)
        #expect(latest.selectedColumnIndex == 1)
    }

    @MainActor
    @Test func uiKitLayoutWidthChangeRestylesTableGeometry() throws {
        var storageText = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let configuration = uiKitWysiwygConfiguration()
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        let textView = NativeUITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 320))
        textView.markdownConfiguration = configuration
        textView.baseMarkdownFont = .systemFont(ofSize: 17)
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "1")
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText
        coordinator.configure(configuration: configuration, textView: textView)
        _ = textView.applyMarkdownTextLayoutPolicy()
        coordinator.restyle(textView)
        let narrowRightTab = try #require(tableTrailingTabLocation(in: textView, marker: "Count"))

        textView.frame = CGRect(x: 0, y: 0, width: 640, height: 320)
        #expect(textView.applyMarkdownTextLayoutPolicy())
        coordinator.handleRenderedViewportChange(reason: "layoutWidthChanged", in: textView)
        let wideRightTab = try #require(tableTrailingTabLocation(in: textView, marker: "Count"))

        #expect(wideRightTab > narrowRightTab + 200)
    }

    @MainActor
    @Test func uiKitSelectionPostsCodeBlockStateInWysiwyg() throws {
        let stateName = Notification.Name("code-block.state.\(UUID().uuidString)")
        let capture = UIKitNotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "```swift\nlet value = 1\n```"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "value")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(selectionCodeBlockDidChange: stateName)
            )
        )
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        let userInfo = try #require(capture.userInfo)
        let codeBlockState = try #require(
            userInfo[MarkdownCodeBlockSelectionState.notificationUserInfoKey] as? MarkdownCodeBlockSelectionState
        )
        #expect(codeBlockState == MarkdownCodeBlockSelectionState(isCodeBlock: true, language: "swift"))
        #expect(userInfo[MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownCodeBlockSelectionState.languageUserInfoKey] as? String == "swift")
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygFencedCodeBlockSourceForEditing() throws {
        var storageText = "Before\n\n``` js\nvar foo = function (bar) {\n  return bar++;\n};\n```\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "return bar++;")
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        #expect(textView.text.contains("``` js"))
        #expect(textView.text.contains("return bar++;"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        #expect((textView.text as NSString).range(of: "js").location != NSNotFound)

        textView.selectedRange = (textView.text as NSString).range(of: "After")
        coordinator.textViewDidChangeSelection(textView)

        #expect(!textView.text.contains("``` js"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygInlineSourceForEditing() throws {
        var storageText = "Before **bold** *italic* ~~gone~~ [site](https://example.com) [[Node|node-id]] `code` After"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        let cases = [
            (display: "bold", expectedSource: "**bold**"),
            (display: "italic", expectedSource: "*italic*"),
            (display: "gone", expectedSource: "~~gone~~"),
            (display: "site", expectedSource: "[site](https://example.com)"),
            (display: "Node", expectedSource: "[[Node]]"),
            (display: "code", expectedSource: "`code`")
        ]

        for item in cases {
            let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
            coordinator.displayState = displayState
            coordinator.lastSyncedText = storageText
            textView.text = displayState.display
            textView.selectedRange = (displayState.display as NSString).range(of: item.display)

            coordinator.textViewDidChangeSelection(textView)

            #expect(textView.text.contains(item.expectedSource))
            #expect(!textView.text.contains("node-id"))
            #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        }
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygImageSourceForEditing() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        let cases = [
            "![Alt](https://example.com/image.png)",
            "![[Diagram|11111111-2222-3333-4444-555555555555|120]]"
        ]

        for source in cases {
            storageText = "Before \(source) After"
            let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
            coordinator.displayState = displayState
            coordinator.lastSyncedText = storageText
            textView.text = displayState.display
            let imageRange = (displayState.display as NSString).range(of: MarkdownDisplayService.objectReplacementCharacter)
            try #require(imageRange.location != NSNotFound)
            textView.selectedRange = imageRange

            coordinator.textViewDidChangeSelection(textView)

            #expect(textView.text.contains(source))
            #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        }
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygHorizontalRuleSourceForEditing() throws {
        var storageText = "Before\n\n---\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeUITextView()
        textView.text = displayState.display
        let atomRange = try #require(displayState.mergedDisplayRange(
            intersectingStorageRange: NSRange(location: 8, length: 3)
        ))
        textView.selectedRange = NSRange(location: atomRange.location, length: 0)
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        #expect(textView.text.contains("---"))
        #expect(!textView.text.contains(MarkdownDisplayService.objectReplacementCharacter))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygTaskListSourceForEditing() throws {
        var storageText = "Before\n\n- [x] Done task\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "Done task")
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        #expect(textView.text.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(!textView.text.contains("- [x]"))

        coordinator.textViewDidChangeSelection(textView)

        #expect(textView.text.contains("- [x] Done task"))
        #expect(!textView.text.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func uiKitSelectionOpensWysiwygTableSourceForEditing() throws {
        var storageText = """
        Before

        | Name | Count |
        | :--- | ----: |
        | data | 1     |

        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "data")
        textView.markdownConfiguration = uiKitWysiwygConfiguration()
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        #expect(textView.text.contains("\tName\tCount"))
        #expect(!textView.text.contains("| :--- | ----: |"))

        coordinator.textViewDidChangeSelection(textView)

        #expect(textView.text.contains("| Name | Count |"))
        #expect(textView.text.contains("| :--- | ----: |"))
        #expect(textView.text.contains("| data | 1     |"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func uiKitSelectionPostsInlineCodeStateInWysiwyg() throws {
        let stateName = Notification.Name("inline-code.state.\(UUID().uuidString)")
        let capture = UIKitNotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "`code`"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "code")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(selectionInlineCodeDidChange: stateName)
            )
        )
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        let userInfo = try #require(capture.userInfo)
        let inlineCodeState = try #require(
            userInfo[MarkdownInlineCodeSelectionState.notificationUserInfoKey] as? MarkdownInlineCodeSelectionState
        )
        #expect(inlineCodeState == .active)
        #expect(userInfo[MarkdownInlineCodeSelectionState.isInlineCodeUserInfoKey] as? Bool == true)
    }

    @MainActor
    @Test func uiKitSelectionPostsEmphasisStateInWysiwyg() throws {
        let boldName = Notification.Name("bold.state.\(UUID().uuidString)")
        let italicName = Notification.Name("italic.state.\(UUID().uuidString)")
        let boldCapture = UIKitNotificationUserInfoCapture()
        let italicCapture = UIKitNotificationUserInfoCapture()
        let boldObserver = NotificationCenter.default.addObserver(
            forName: boldName,
            object: nil,
            queue: nil
        ) { notification in
            boldCapture.userInfo = notification.userInfo
        }
        let italicObserver = NotificationCenter.default.addObserver(
            forName: italicName,
            object: nil,
            queue: nil
        ) { notification in
            italicCapture.userInfo = notification.userInfo
        }
        defer {
            NotificationCenter.default.removeObserver(boldObserver)
            NotificationCenter.default.removeObserver(italicObserver)
        }

        var storageText = "***word***"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "word")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(
                    selectionBoldDidChange: boldName,
                    selectionItalicDidChange: italicName
                )
            )
        )
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        let boldUserInfo = try #require(boldCapture.userInfo)
        let boldState = try #require(
            boldUserInfo[MarkdownBoldSelectionState.notificationUserInfoKey] as? MarkdownBoldSelectionState
        )
        #expect(boldState == .active)
        #expect(boldUserInfo[MarkdownBoldSelectionState.isBoldUserInfoKey] as? Bool == true)

        let italicUserInfo = try #require(italicCapture.userInfo)
        let italicState = try #require(
            italicUserInfo[MarkdownItalicSelectionState.notificationUserInfoKey] as? MarkdownItalicSelectionState
        )
        #expect(italicState == .active)
        #expect(italicUserInfo[MarkdownItalicSelectionState.isItalicUserInfoKey] as? Bool == true)
    }

    @MainActor
    @Test func uiKitSelectionPostsLinkStateInWysiwyg() throws {
        let stateName = Notification.Name("link.state.\(UUID().uuidString)")
        let capture = UIKitNotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "[OpenAI](https://openai.com)"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "OpenAI")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(selectionLinkDidChange: stateName)
            )
        )
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        let userInfo = try #require(capture.userInfo)
        let linkState = try #require(
            userInfo[MarkdownLinkSelectionState.notificationUserInfoKey] as? MarkdownLinkSelectionState
        )
        #expect(linkState == MarkdownLinkSelectionState(isLink: true, url: "https://openai.com", text: "OpenAI"))
        #expect(userInfo[MarkdownLinkSelectionState.isLinkUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownLinkSelectionState.urlUserInfoKey] as? String == "https://openai.com")
        #expect(userInfo[MarkdownLinkSelectionState.textUserInfoKey] as? String == "OpenAI")
    }

    @MainActor
    @Test func uiKitSelectionPostsWikiLinkStateInWysiwyg() throws {
        let stateName = Notification.Name("wiki-link.state.\(UUID().uuidString)")
        let capture = UIKitNotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "[[Node|node-id]]"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = displayState

        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "Node")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(selectionWikiLinkDidChange: stateName)
            )
        )
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        coordinator.textViewDidChangeSelection(textView)

        let userInfo = try #require(capture.userInfo)
        let wikiLinkState = try #require(
            userInfo[MarkdownWikiLinkSelectionState.notificationUserInfoKey] as? MarkdownWikiLinkSelectionState
        )
        #expect(wikiLinkState == MarkdownWikiLinkSelectionState(isWikiLink: true, displayName: "Node", id: "node-id"))
        #expect(userInfo[MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownWikiLinkSelectionState.displayNameUserInfoKey] as? String == "Node")
        #expect(userInfo[MarkdownWikiLinkSelectionState.idUserInfoKey] as? String == "node-id")
    }

    @MainActor
    @Test func uiKitExposesCodeBlockButtonOverlay() {
        let selection = CodeBlockSelection(
            id: 1,
            rect: CGRect(x: 10, y: 20, width: 200, height: 80),
            language: "swift",
            code: "let value = 1"
        )
        _ = CodeBlockButton(selection: selection) {}
    }

    @MainActor
    @Test func uiKitExposesTableToolbarOverlay() {
        let context = MarkdownTableEditContext(
            tableRange: NSRange(location: 0, length: 42),
            headerRange: NSRange(location: 0, length: 16),
            delimiterRange: NSRange(location: 17, length: 16),
            columnCount: 2,
            bodyRowCount: 1,
            selectedRowIndex: 1,
            selectedColumnIndex: 0,
            currentColumnAlignment: .left,
            availability: MarkdownTableEditAvailability(
                availableCommands: [.insertRowBelow, .resizeTable, .alignColumnLeft],
                currentColumnAlignment: .left
            )
        )
        let selection = TableSelection(
            id: 1,
            rect: CGRect(x: 10, y: 20, width: 200, height: 80),
            context: context
        )
        _ = MarkdownTableToolbar(selection: selection, onCommand: { _ in }, onResize: { _, _ in })
    }

    @MainActor
    @Test func uiKitCoordinatorResetsTransientDocumentState() async throws {
        var storageText = ""
        var isWikiLinkActive = true
        var inlineReports: [InlineSelectionState?] = []
        var codeBlockReports: [[CodeBlockSelection]] = []
        var tableReports: [TableSelection?] = []
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: { inlineReports.append($0) }
        )
        coordinator.onCodeBlockSelectionChange = { codeBlockReports.append($0) }
        coordinator.onTableSelectionChange = { tableReports.append($0) }
        coordinator.lastAppliedInlineReplacementID = UUID()
        coordinator.wikiLinkMetadata = [
            WikiLinkService.RangeKey(NSRange(location: 0, length: 7)): WikiLinkService.LinkMetadata(
                id: "old-id",
                storageRange: NSRange(location: 0, length: 14)
            )
        ]

        coordinator.resetDocumentState()
        try await Task.sleep(for: .milliseconds(20))

        #expect(coordinator.lastAppliedInlineReplacementID == nil)
        #expect(coordinator.wikiLinkMetadata.isEmpty)
        #expect(!isWikiLinkActive)
        #expect(inlineReports.count == 1)
        #expect(inlineReports.last! == nil)
        #expect(tableReports.count == 1)
        #expect(tableReports.last! == nil)
        #expect(codeBlockReports.count == 1)
        #expect(codeBlockReports.last?.isEmpty == true)
    }

    @MainActor
    @Test func uiKitCoordinatorRestylesAfterHighlighterAppearanceChange() async throws {
        let notificationName = Notification.Name("syntax.appearance.changed")
        let highlighter = CountingUIKitSyntaxHighlighter(notificationName: notificationName)
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = "```swift\nlet value = 1\n```"
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(syntaxHighlighter: highlighter)
        )

        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)
        coordinator.restyle(textView)
        let callCountBeforeNotification = highlighter.highlightCallCount

        NotificationCenter.default.post(name: notificationName, object: nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(highlighter.highlightCallCount > callCountBeforeNotification)
        #expect(highlighter.userInterfaceStyles.last == textView.traitCollection.userInterfaceStyle)
    }

    @MainActor
    @Test func uiKitCoordinatorSuppressesAutocorrectionInsideTechnicalTokens() {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = "`code` plain [[Node]]"

        textView.selectedRange = NSRange(location: 2, length: 0)
        coordinator.restyle(textView)
        #expect(textView.autocorrectionType == .no)
        #expect(textView.spellCheckingType == .no)
        #expect(textView.smartQuotesType == .no)
        #expect(textView.smartDashesType == .no)

        textView.selectedRange = NSRange(location: 8, length: 0)
        coordinator.restyle(textView)
        #expect(textView.autocorrectionType == .yes)
        #expect(textView.spellCheckingType == .yes)
        #expect(textView.smartQuotesType == .yes)
        #expect(textView.smartDashesType == .no)

        textView.selectedRange = NSRange(location: 17, length: 0)
        coordinator.restyle(textView)
        #expect(textView.autocorrectionType == .no)
        #expect(textView.spellCheckingType == .no)
    }

    @MainActor
    @Test func uiKitCoordinatorAddsMarkdownEditMenuActions() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = "hello"
        textView.selectedRange = NSRange(location: 0, length: 5)

        let menu = try #require(coordinator.textView(
            textView,
            editMenuForTextIn: textView.selectedRange,
            suggestedActions: []
        ))
        let menuTitles = menu.children.compactMap { ($0 as? UIMenu)?.title }
        let formatMenu = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Format" })
        let formatActions = formatMenu.children.compactMap { ($0 as? UIAction)?.title }
        let headingMenu = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Heading" })
        let headingActions = headingMenu.children.compactMap { ($0 as? UIAction)?.title }
        let listMenu = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Lists" })
        let listActions = listMenu.children.compactMap { ($0 as? UIAction)?.title }
        let tableMenu = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Table" })
        let tableActions = tableMenu.children.compactMap { ($0 as? UIAction)?.title }

        #expect(menuTitles.contains("Format"))
        #expect(menuTitles.contains("Heading"))
        #expect(menuTitles.contains("Lists"))
        #expect(menuTitles.contains("Table"))
        #expect(formatActions.contains("Inline Code"))
        #expect(formatActions.contains("Code Block"))
        #expect(formatActions.contains("Link"))
        #expect(formatActions.contains("Remove Link"))
        #expect(formatActions.contains("Wiki Link"))
        #expect(formatActions.contains("Remove Wiki Link"))
        #expect(headingActions.contains("Body"))
        #expect(listActions.contains("Task List"))
        #expect(tableActions.contains("Insert Table"))
        #expect(tableActions.contains("Insert Row Above"))
        #expect(tableActions.contains("Insert Row Below"))
        #expect(tableActions.contains("Delete Row"))
        #expect(tableActions.contains("Move Row Up"))
        #expect(tableActions.contains("Move Row Down"))
        #expect(tableActions.contains("Insert Column Before"))
        #expect(tableActions.contains("Insert Column After"))
        #expect(tableActions.contains("Move Column Left"))
        #expect(tableActions.contains("Move Column Right"))
        #expect(tableActions.contains("Delete Column"))
    }

    @MainActor
    @Test func uiKitInlineCodeBusAppliesWysiwygStorageEdit() async throws {
        let notificationName = Notification.Name("inline-code.edit.\(UUID().uuidString)")
        var storageText = "code"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = storageText
        textView.selectedRange = NSRange(location: 0, length: 4)
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyInlineCodeRequest: notificationName)
            )
        )
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(name: notificationName, object: nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText == "`code`")
        #expect(textView.text == "code")
    }

    @MainActor
    @Test func uiKitCodeBlockBusAppliesWysiwygStorageEdit() async throws {
        let notificationName = Notification.Name("code-block.edit.\(UUID().uuidString)")
        var storageText = "let value = 1"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = storageText
        textView.selectedRange = NSRange(location: 0, length: (storageText as NSString).length)
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyCodeBlockRequest: notificationName)
            )
        )
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                MarkdownCodeBlockEditCommand.languageUserInfoKey: "swift"
            ]
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText == "```swift\nlet value = 1\n```")
        #expect(textView.text == MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg).display)
    }

    @MainActor
    @Test func uiKitTableEditBusAppliesResizeCommand() async throws {
        let notificationName = Notification.Name("table.edit.\(UUID().uuidString)")
        var storageText = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "A")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyTableEditRequest: notificationName)
            )
        )
        coordinator.displayState = displayState
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.resizeTable.rawValue,
                MarkdownTableEditingRules.columnCountUserInfoKey: 3,
                MarkdownTableEditingRules.bodyRowCountUserInfoKey: 2
            ]
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText.contains("| Name | Count |  |"))
        #expect(storageText.contains("| A | 1 |  |"))
        #expect(storageText.contains("|  |  |  |"))
    }

    @MainActor
    @Test func uiKitTableEditBusShowsTableSource() async throws {
        let notificationName = Notification.Name("table.edit.\(UUID().uuidString)")
        var storageText = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        let textView = NativeUITextView()
        textView.text = displayState.display
        textView.selectedRange = (displayState.display as NSString).range(of: "A")
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyTableEditRequest: notificationName)
            )
        )
        coordinator.displayState = displayState
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.showSource.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText.contains("| Name | Count |"))
        #expect(textView.text?.contains("| Name | Count |") == true)
        #expect(textView.text?.contains("| --- | --- |") == true)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func uiKitLinkBusAppliesWysiwygStorageEdit() async throws {
        let notificationName = Notification.Name("link.edit.\(UUID().uuidString)")
        var storageText = "OpenAI"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = storageText
        textView.selectedRange = NSRange(location: 0, length: (storageText as NSString).length)
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyLinkRequest: notificationName)
            )
        )
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                MarkdownLinkEditCommand.urlUserInfoKey: "https://openai.com"
            ]
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText == "[OpenAI](https://openai.com)")
        #expect(textView.text == "OpenAI")
    }

    @MainActor
    @Test func uiKitWikiLinkBusAppliesWysiwygStorageEdit() async throws {
        let notificationName = Notification.Name("wiki-link.edit.\(UUID().uuidString)")
        var storageText = "Node"
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NativeUITextView()
        textView.text = storageText
        textView.selectedRange = NSRange(location: 0, length: (storageText as NSString).length)
        textView.markdownConfiguration = MarkdownEditorConfiguration(
            core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
            services: MarkdownEditorServices(
                bus: MarkdownEditorBus(applyWikiLinkRequest: notificationName)
            )
        )
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.configure(configuration: textView.markdownConfiguration, textView: textView)

        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: [
                MarkdownWikiLinkEditCommand.idUserInfoKey: "node-id"
            ]
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(storageText == "[[Node|node-id]]")
        #expect(textView.text == "Node")
    }

    @MainActor
    @Test func uiKitTableAlignmentMenuReflectsCurrentColumnAlignment() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeUITextViewWrapper.Coordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let textView = NativeUITextView()
        textView.text = text
        textView.selectedRange = (text as NSString).range(of: "1")

        let menu = try #require(coordinator.textView(
            textView,
            editMenuForTextIn: textView.selectedRange,
            suggestedActions: []
        ))
        let tableMenu = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Table" })
        let alignmentMenu = try #require(tableMenu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Alignment" })
        let rightAction = try #require(alignmentMenu.children.compactMap { $0 as? UIAction }.first { $0.title == "Right" })
        let centerAction = try #require(alignmentMenu.children.compactMap { $0 as? UIAction }.first { $0.title == "Center" })

        #expect(rightAction.state == .on)
        #expect(centerAction.state == .off)
    }

    @Test func uiKitAppliesImageLatexAndMermaidAttachments() throws {
        let imageAttributed = NSMutableAttributedString(string: "![[Diagram]]")
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: imageAttributed.length),
                    styles: [.imageAttachment(.embeddedImage(reference: EmbeddedImageRequest(name: "Diagram", requestedWidth: 24)))]
                )
            ],
            to: imageAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(images: FixedUIKitImageProvider())
            )
        )
        #expect(imageAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)

        let markdownImageAttributed = NSMutableAttributedString(string: "![Minion](https://octodex.github.com/images/minion.png)")
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: markdownImageAttributed.length),
                    styles: [.imageAttachment(.markdownImage(MarkdownImageRequest(
                        altText: "Minion",
                        source: "https://octodex.github.com/images/minion.png"
                    )))]
                )
            ],
            to: markdownImageAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(images: FixedUIKitImageProvider())
            )
        )
        #expect(markdownImageAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)

        let expectedURL = try #require(URL(string: "https://octodex.github.com/images/dojocat.jpg"))
        let loader = RecordingUIKitDataLoader(data: try onePixelPNGData())
        let urlLoadedMarkdownImageAttributed = NSMutableAttributedString(string: "![Dojocat](\(expectedURL.absoluteString))")
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: urlLoadedMarkdownImageAttributed.length),
                    styles: [.imageAttachment(.markdownImage(MarkdownImageRequest(
                        altText: "Dojocat",
                        source: expectedURL.absoluteString
                    )))]
                )
            ],
            to: urlLoadedMarkdownImageAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(
                    images: URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
                        completion(loader.load(url))
                    })
                )
            )
        )
        #expect(loader.loadedURLs == [expectedURL])
        #expect(urlLoadedMarkdownImageAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)

        let rootURLExpectedURL = try #require(URL(string: "https://static.example.com/assets/blog/minion.png"))
        let rootURLLoader = RecordingUIKitDataLoader(data: try onePixelPNGData())
        let rootURLAttributed = NSMutableAttributedString(string: "![Minion](/blog/minion.png)")
        let rootURLRequest = MarkdownImageRequest(
            altText: "Minion",
            source: "/blog/minion.png",
            frontMatter: MarkdownFrontMatter(values: ["image-root-url": "https://static.example.com/assets"])
        )
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: rootURLAttributed.length),
                    styles: [.imageAttachment(.markdownImage(rootURLRequest))]
                )
            ],
            to: rootURLAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(
                    images: URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
                        completion(rootURLLoader.load(url))
                    })
                )
            )
        )
        #expect(rootURLRequest.preferredSource == rootURLExpectedURL.absoluteString)
        #expect(rootURLLoader.loadedURLs == [rootURLExpectedURL])
        #expect(rootURLAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)

        let documentRelativeExpectedURL = try #require(URL(string: "https://docs.example.com/notes/images/minion.png"))
        let documentRelativeDocumentURL = try #require(URL(string: "https://docs.example.com/notes/page.md"))
        let documentRelativeLoader = RecordingUIKitDataLoader(data: try onePixelPNGData())
        let documentRelativeRequest = MarkdownImageRequest(
            altText: "Minion",
            source: "images/minion.png",
            documentURL: documentRelativeDocumentURL
        )
        let documentRelativeProvider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            completion(documentRelativeLoader.load(url))
        })
        let documentRelativeImage = try #require(documentRelativeProvider.image(for: documentRelativeRequest))
        #expect(documentRelativeImage.size.width > 0)
        #expect(documentRelativeImage.size.height > 0)
        #expect(documentRelativeRequest.documentRelativeResolvedSource == documentRelativeExpectedURL.absoluteString)
        #expect(documentRelativeLoader.loadedURLs == [documentRelativeExpectedURL])

        let asyncExpectedURL = try #require(URL(string: "https://octodex.github.com/images/stormtroopocat.jpg"))
        let asyncLoader = RecordingAsyncUIKitDataLoader(data: try onePixelPNGData())
        let asyncProvider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            asyncLoader.load(url, completion: completion)
        })
        let asyncRequest = MarkdownImageRequest(altText: "Stormtroopocat", source: asyncExpectedURL.absoluteString)
        let initialFingerprint = asyncProvider.fingerprint()

        #expect(asyncProvider.image(for: asyncRequest) == nil)
        #expect(asyncProvider.image(for: asyncRequest) == nil)
        #expect(asyncLoader.loadedURLs == [asyncExpectedURL])
        #expect(asyncProvider.fingerprint() == initialFingerprint)

        asyncLoader.completeNext()

        let asyncImage = try #require(asyncProvider.image(for: asyncRequest))
        #expect(asyncImage.size.width > 0)
        #expect(asyncImage.size.height > 0)
        #expect(asyncProvider.fingerprint() != initialFingerprint)

        let latexAttributed = NSMutableAttributedString(string: "$x$")
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: latexAttributed.length),
                    styles: [.imageAttachment(.latexInline(source: "x"))]
                )
            ],
            to: latexAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(latex: FixedUIKitLatexRenderer())
            )
        )
        #expect(latexAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)

        let mermaidAttributed = NSMutableAttributedString(string: "```mermaid\ngraph TD\n```")
        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: mermaidAttributed.length),
                    styles: [.imageAttachment(.mermaidDiagram(MermaidDiagramRequest(source: "graph TD")))]
                )
            ],
            to: mermaidAttributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(diagrams: FixedUIKitMermaidRenderer())
            )
        )
        #expect(mermaidAttributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)
    }

    @Test func uiKitAppliesSourcePreviewAttachmentWithoutHidingTail() {
        let attributed = NSMutableAttributedString(string: "\(MarkdownDisplayService.objectReplacementCharacter)\n![Minion](url)")
        let imageRequest = MarkdownImageRequest(altText: "Minion", source: "url")
        let previewRequest = MarkdownSourcePreviewRequest(
            id: "preview",
            kind: .markdownImage(imageRequest),
            sourceRange: NSRange(location: 0, length: 14),
            accessibilityLabel: "Image source preview"
        )

        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 2),
                    styles: [.imageAttachment(.sourcePreview(previewRequest))]
                )
            ],
            to: attributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration(
                services: MarkdownEditorServices(images: FixedUIKitImageProvider())
            )
        )

        #expect(attributed.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)
        #expect((attributed.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? UIColor) != UIColor.clear)
    }

    @Test func uiKitMarksSourcePreviewLabelForTabDrawing() throws {
        let attributed = NSMutableAttributedString(string: "Preview")

        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: attributed.length),
                    styles: [.imageAttachment(.sourcePreviewLabel("Preview"))]
                )
            ],
            to: attributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration()
        )

        #expect(attributed.attribute(.markdownSourcePreviewLabel, at: 0, effectiveRange: nil) as? String == "Preview")
        #expect(attributed.attribute(.attachment, at: 0, effectiveRange: nil) == nil)
        #expect(attributed.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? UIColor == UIColor.clear)
        #expect(attributed.attribute(.backgroundColor, at: 1, effectiveRange: nil) as? UIColor == UIColor.clear)
        let font = try #require(attributed.attribute(.font, at: 1, effectiveRange: nil) as? UIFont)
        #expect(font.pointSize < 1)
        let paragraphStyle = try #require(attributed.attribute(.paragraphStyle, at: 1, effectiveRange: nil) as? NSParagraphStyle)
        #expect(paragraphStyle.minimumLineHeight >= 30)
    }

    @Test func uiKitIndentsSourcePreviewContentForContainerPadding() {
        let attributed = NSMutableAttributedString(string: "\u{fffc}")

        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: attributed.length),
                    styles: [.sourcePreviewContent]
                )
            ],
            to: attributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration()
        )

        let paragraph = attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(paragraph?.firstLineHeadIndent == 24)
        #expect(paragraph?.headIndent == 24)
    }

    @Test func uiKitMarksSourcePreviewContainerForTabDrawing() {
        let attributed = NSMutableAttributedString(string: "Preview\nbody\n")

        MarkdownStyleApplierUIKit.apply(
            plans: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: attributed.length),
                    styles: [.sourcePreviewContainer]
                )
            ],
            to: attributed,
            baseFont: .systemFont(ofSize: 16),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular),
            configuration: MarkdownEditorConfiguration()
        )

        #expect(attributed.attribute(.markdownSourcePreviewContainer, at: 0, effectiveRange: nil) as? Bool == true)
    }

    @Test func uiKitMermaidPlaceholderRendererProducesImage() throws {
        let renderer = UIKitMermaidPlaceholderRenderer()
        let result = try #require(renderer.render(
            diagram: MermaidDiagramRequest(source: "graph TD\nA --> B"),
            theme: .default
        ))

        #expect(result.size.width > 0)
        #expect(result.size.height > 0)
        #expect(result.image.size == result.size)
    }
}

private struct FixedUIKitImageProvider: EmbeddedImageProvider {
    func image(for reference: EmbeddedImageRequest) -> UIImage? {
        UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            UIColor.systemRed.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
    }

    func image(for reference: MarkdownImageRequest) -> UIImage? {
        UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            UIColor.systemRed.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
    }

    func fingerprint() -> AnyHashable { 1 }
}

private final class RecordingUIKitDataLoader: @unchecked Sendable {
    private let data: Data
    private let lock = NSLock()
    private var urls: [URL] = []

    init(data: Data) {
        self.data = data
    }

    func load(_ url: URL) -> Data? {
        lock.lock()
        urls.append(url)
        lock.unlock()
        return data
    }

    var loadedURLs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}

private final class RecordingAsyncUIKitDataLoader: @unchecked Sendable {
    private let data: Data
    private let lock = NSLock()
    private var urls: [URL] = []
    private var completions: [@Sendable (Data?) -> Void] = []

    init(data: Data) {
        self.data = data
    }

    func load(_ url: URL, completion: @escaping @Sendable (Data?) -> Void) {
        lock.lock()
        urls.append(url)
        completions.append(completion)
        lock.unlock()
    }

    func completeNext() {
        lock.lock()
        let completion = completions.isEmpty ? nil : completions.removeFirst()
        lock.unlock()
        completion?(data)
    }

    var loadedURLs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}

private struct FixedUIKitLatexRenderer: LatexRenderer {
    func render(latex: String, fontSize: CGFloat, theme: UIKitTheme) -> UIKitLatexRenderResult? {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 8)).image { context in
            UIColor.label.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 10, height: 8))
        }
        return UIKitLatexRenderResult(
            image: image,
            size: CGSize(width: 10, height: 8),
            baselineOffset: -2
        )
    }
}

private struct FixedUIKitMermaidRenderer: MermaidDiagramRenderer {
    func render(diagram: MermaidDiagramRequest, theme: UIKitTheme) -> UIKitMermaidRenderResult? {
        let size = CGSize(width: 24, height: 16)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemBlue.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: size))
        }
        return UIKitMermaidRenderResult(image: image, size: size)
    }
}

private final class UIKitNotificationUserInfoCapture: @unchecked Sendable {
    var userInfo: [AnyHashable: Any]?
}

private struct UIKitFixedCompletionProvider: MarkdownCompletionProvider {
    let values: [String]

    func completions(for context: MarkdownCompletionContext) -> [String] {
        values.filter { $0.hasPrefix(context.partialWord) }
    }
}

private final class CountingUIKitSyntaxHighlighter: SyntaxHighlightingService,
    SyntaxHighlightingAppearanceObservable,
    UIKitUserInterfaceStyleAwareSyntaxHighlighter,
    @unchecked Sendable {
    let appearanceDidChangeNotification: Notification.Name?
    private(set) var highlightCallCount = 0
    private(set) var userInterfaceStyles: [UIUserInterfaceStyle] = []

    init(notificationName: Notification.Name) {
        self.appearanceDidChangeNotification = notificationName
    }

    func updateUserInterfaceStyle(_ style: UIUserInterfaceStyle) {
        userInterfaceStyles.append(style)
    }

    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        highlightCallCount += 1
        return [SyntaxHighlightSpan(
            range: NSRange(location: 0, length: min(3, (code as NSString).length)),
            tokenKind: "keyword"
        )]
    }
}

private func uiKitWysiwygConfiguration(
    services: MarkdownEditorServices = .default
) -> MarkdownEditorConfiguration {
    MarkdownEditorConfiguration(
        core: MarkdownCoreConfiguration(editingMode: .wysiwyg),
        services: services
    )
}

private func tableTrailingTabLocation(in textView: NativeUITextView, marker: String) -> CGFloat? {
    let nsText = textView.textStorage.string as NSString
    let range = nsText.range(of: marker)
    guard range.location != NSNotFound,
          let style = textView.textStorage.attribute(
            .paragraphStyle,
            at: range.location,
            effectiveRange: nil
          ) as? NSParagraphStyle,
          style.tabStops.count > 1 else {
        return nil
    }
    return style.tabStops[1].location
}

private func applyUIKitPasteEdit(_ edit: MarkdownTextEdit, to textView: NativeUITextView) {
    let current = (textView.text ?? "") as NSString
    textView.text = current.replacingCharacters(in: edit.range, with: edit.replacement)
    textView.selectedRange = edit.selectedRange
}

private func onePixelPNGData() throws -> Data {
    try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII="))
}
#endif
