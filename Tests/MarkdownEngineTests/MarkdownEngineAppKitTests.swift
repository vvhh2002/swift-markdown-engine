#if canImport(AppKit)
import AppKit
import Foundation
import Testing
import SwiftUI
import MarkdownEngineCore
import MarkdownEngineDiagrams
import MarkdownEngineLatex
@testable import MarkdownEngineAppKit

@MainActor
// Keep TextKit2 windows alive across direct-pointer tests; releasing synthetic
// event windows mid-run can crash the Swift Testing helper on macOS.
private var retainedDirectPointerTestWindows: [NSWindow] = []

@Suite("MarkdownEngineAppKit", .serialized)
struct MarkdownEngineAppKitTests {
    @Test func appKitStyleApplierMapsSemanticPlanToAttributes() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let plans = [
            StyledRangePlan(range: NSRange(location: 0, length: 5), styles: [
                .font(.heading(level: 1)),
                .headingMarker
            ]),
            StyledRangePlan(range: NSRange(location: 7, length: 4), styles: [
                .font(.code),
                .codeBlockBackground
            ]),
            StyledRangePlan(range: NSRange(location: 12, length: 5), styles: [
                .paragraph(.blockQuote(level: 2))
            ]),
            StyledRangePlan(range: NSRange(location: 18, length: 3), styles: [
                .horizontalRule
            ]),
            StyledRangePlan(range: NSRange(location: 22, length: 6), styles: [
                .strikethrough
            ]),
            StyledRangePlan(range: NSRange(location: 29, length: 9), styles: [
                .underline
            ]),
            StyledRangePlan(range: NSRange(location: 39, length: 9), styles: [
                .highlight
            ]),
            StyledRangePlan(range: NSRange(location: 49, length: 1), styles: [
                .subscriptText
            ]),
            StyledRangePlan(range: NSRange(location: 51, length: 1), styles: [
                .superscriptText
            ]),
            StyledRangePlan(range: NSRange(location: 53, length: 4), styles: [
                .abbreviation
            ])
        ]

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: plans,
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: .default
        )

        #expect(attrs.count == 10)
        #expect(attrs[0].attributes[.font] is NSFont)
        #expect(attrs[0].attributes[.foregroundColor] is NSColor)
        #expect(attrs[1].attributes[.font] as? NSFont == codeFont)
        #expect(attrs[1].attributes[.backgroundColor] is NSColor)
        let quoteParagraph = attrs[2].attributes[.paragraphStyle] as? NSParagraphStyle
        #expect(quoteParagraph?.headIndent == MarkdownEditorConfiguration.default.blockQuote.indentPerLevel * 2)
        #expect(attrs[2].attributes[.blockQuoteLevel] as? Int == 2)
        #expect(attrs[2].attributes[.blockQuoteBarColor] is NSColor)
        #expect(attrs[3].attributes[.horizontalRule] as? Bool == true)
        #expect(attrs[3].attributes[.horizontalRuleColor] is NSColor)
        #expect(attrs[3].attributes[.paragraphStyle] is NSParagraphStyle)
        #expect(attrs[4].attributes[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attrs[4].attributes[.strikethroughColor] is NSColor)
        #expect(attrs[5].attributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attrs[6].attributes[.backgroundColor] is NSColor)
        #expect((attrs[7].attributes[.baselineOffset] as? CGFloat ?? 0) < 0)
        #expect(((attrs[7].attributes[.font] as? NSFont)?.pointSize ?? 0) < baseFont.pointSize)
        #expect((attrs[8].attributes[.baselineOffset] as? CGFloat ?? 0) > 0)
        #expect(((attrs[8].attributes[.font] as? NSFont)?.pointSize ?? 0) < baseFont.pointSize)
        #expect(attrs[9].attributes[.underlineStyle] as? Int == (
            NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
        ))
    }

    @Test func appKitStyleApplierHidesWysiwygTaskCheckboxAnchor() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let plans = [
            StyledRangePlan(range: NSRange(location: 0, length: 1), styles: [
                .imageAttachment(.taskCheckbox(checked: true))
            ])
        ]

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: plans,
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: .default
        )

        #expect(attrs.count == 1)
        #expect(attrs[0].attributes[.taskCheckbox] as? Bool == true)
        #expect((attrs[0].attributes[.foregroundColor] as? NSColor)?.isEqual(NSColor.clear) == true)
        #expect(attrs[0].attributes[.spellingState] as? Int == 0)
    }

    @Test func appKitStyleApplierUsesThemeElementColors() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let theme = MarkdownEditorTheme(
            inlineCodeText: .black,
            inlineCodeBackground: .cyan,
            blockQuoteBackground: .brown,
            blockQuoteBar: .orange,
            tableBorder: .purple,
            tableHeaderBackground: .green,
            tableAlternateRowBackground: .yellow,
            horizontalRule: .blue,
            highlightBackground: .magenta,
            tableHeaderFontWeight: 0
        )
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 4), styles: [.font(.code), .codeBlockBackground]),
                StyledRangePlan(range: NSRange(location: 5, length: 4), styles: [.font(.code), .codeBlockBackground, .paragraph(.codeBlock)]),
                StyledRangePlan(range: NSRange(location: 10, length: 4), styles: [.paragraph(.blockQuote(level: 1))]),
                StyledRangePlan(range: NSRange(location: 15, length: 4), styles: [.table(.bodyRow(row: 1))]),
                StyledRangePlan(range: NSRange(location: 20, length: 4), styles: [.table(.headerCell(column: 0, alignment: .left))]),
                StyledRangePlan(range: NSRange(location: 25, length: 4), styles: [.horizontalRule]),
                StyledRangePlan(range: NSRange(location: 30, length: 4), styles: [.highlight])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: MarkdownEditorConfiguration(theme: theme)
        )

        #expect((attrs[0].attributes[.backgroundColor] as? NSColor)?.isEqual(NSColor.cyan) == true)
        #expect((attrs[0].attributes[.foregroundColor] as? NSColor)?.isEqual(NSColor.black) == true)
        #expect(attrs[1].attributes[.backgroundColor] == nil)
        #expect((attrs[2].attributes[.blockQuoteBarColor] as? NSColor)?.isEqual(NSColor.orange) == true)
        #expect((attrs[2].attributes[.blockQuoteBackgroundColor] as? NSColor)?.isEqual(NSColor.brown) == true)
        #expect((attrs[3].attributes[.markdownTableBorderColor] as? NSColor)?.isEqual(NSColor.purple) == true)
        #expect((attrs[3].attributes[.markdownTableAlternateRowBackgroundColor] as? NSColor)?.isEqual(NSColor.yellow) == true)
        #expect(attrs[3].attributes[.markdownTableRowIndex] as? Int == 1)
        #expect(attrs[3].attributes[.markdownTableRowKey] as? Int == 15)
        #expect((attrs[4].attributes[.markdownTableHeaderBackgroundColor] as? NSColor)?.isEqual(NSColor.green) == true)
        #expect((attrs[4].attributes[.backgroundColor] as? NSColor)?.isEqual(NSColor.green) == true)
        #expect(attrs[4].attributes[.markdownTableCellColumn] as? Int == 0)
        #expect(attrs[4].attributes[.markdownTableCellAlignment] as? String == MarkdownTableAlignment.left.rawValue)
        #expect((attrs[5].attributes[.horizontalRuleColor] as? NSColor)?.isEqual(NSColor.blue) == true)
        #expect((attrs[6].attributes[.backgroundColor] as? NSColor)?.isEqual(NSColor.magenta) == true)
    }

    @Test func appKitStylerKeepsHeadingStyleWhenWysiwygHeadingShowsSource() throws {
        let source = "# Title"
        var configuration = MarkdownEditorConfiguration.default
        configuration.editingMode = .wysiwyg
        let document = MarkdownParsedDocument.parse(source)
        let headingIndex = try #require(document.tokens.firstIndex { $0.kind == .heading })
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [headingIndex],
            configuration: configuration.coreConfiguration
        )
        let baseFont = NSFont.systemFont(ofSize: 14)
        let headingRange = NSRange(location: 0, length: (displayState.display as NSString).length)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: baseFont.fontName,
            fontSize: baseFont.pointSize,
            caretLocation: 2,
            activeTokenIndices: [headingIndex],
            precomputedDocument: document,
            displayState: displayState,
            configuration: configuration
        )

        #expect(displayState.display == source)
        let headingFont = try #require(attrs.first {
            NSIntersectionRange($0.range, headingRange).length > 0
                && $0.attributes[.font] is NSFont
        }?.attributes[.font] as? NSFont)
        #expect(headingFont.pointSize > baseFont.pointSize)
        #expect(attrs.contains {
            NSIntersectionRange($0.range, headingRange).length > 0
                && $0.attributes[.paragraphStyle] is NSParagraphStyle
        })
        #expect(!attrs.contains {
            NSIntersectionRange($0.range, headingRange).length > 0
                && $0.attributes[.backgroundColor] is NSColor
        })
    }

    @Test func appKitStylerKeepsCommonMarkListMarkersVisible() {
        let text = "+ First\n* Star\n57. Offset"
        var configuration = MarkdownEditorConfiguration.default
        configuration.editingMode = .wysiwyg
        let ranges = MarkdownStyler.styleAttributes(
            text: text,
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            configuration: configuration
        )
        let markerRanges = [
            NSRange(location: 0, length: 1),
            NSRange(location: 8, length: 1),
            NSRange(location: 15, length: 3)
        ]

        for markerRange in markerRanges {
            #expect(ranges.contains {
                NSIntersectionRange($0.range, markerRange).length > 0
                    && $0.attributes[.foregroundColor] is NSColor
            })
            #expect(!ranges.contains {
                NSIntersectionRange($0.range, markerRange).length > 0
                    && $0.attributes[.kern] != nil
            })
        }
    }

    @Test func appKitStyleApplierUsesSemanticListIndentLevel() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 16),
                    styles: [.paragraph(.list(indentLevel: 2, checked: nil))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: .default
        )
        let paragraph = try #require(attrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)

        #expect(paragraph.firstLineHeadIndent == MarkdownEditorConfiguration.default.lists.indentPerLevel * 2)
        #expect(paragraph.headIndent == MarkdownEditorConfiguration.default.lists.indentPerLevel * 3)
    }

    @Test func appKitStyleApplierUsesConfiguredParagraphAlignment() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let configuration = MarkdownEditorConfiguration(
            paragraph: ParagraphStyle(alignment: .center)
        )
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 8), styles: [.paragraph(.body)]),
                StyledRangePlan(range: NSRange(location: 10, length: 8), styles: [.paragraph(.heading(level: 1))]),
                StyledRangePlan(range: NSRange(location: 20, length: 8), styles: [.paragraph(.codeBlock)])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: configuration
        )

        let bodyParagraph = try #require(attrs[0].attributes[.paragraphStyle] as? NSParagraphStyle)
        let headingParagraph = try #require(attrs[1].attributes[.paragraphStyle] as? NSParagraphStyle)
        let codeParagraph = try #require(attrs[2].attributes[.paragraphStyle] as? NSParagraphStyle)
        #expect(bodyParagraph.alignment == .center)
        #expect(headingParagraph.alignment == .center)
        #expect(codeParagraph.alignment == .natural)
    }

    @Test func appKitStyleApplierMarksCodeBlockParagraphsForCustomDrawing() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 16),
                    styles: [.paragraph(.codeBlock), .codeBlockBackground]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: .default
        )
        let firstAttrs = try #require(attrs.first?.attributes)

        #expect(firstAttrs[.markdownCodeBlock] as? Bool == true)
        #expect(firstAttrs[.backgroundColor] == nil)
        #expect(firstAttrs[.paragraphStyle] is NSParagraphStyle)
    }

    @Test func appKitStyleApplierCompensatesWYSIWYGListIndentWhitespace() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 16),
                    styles: [.paragraph(.list(indentLevel: 2, checked: nil))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: configuration
        )
        let paragraph = try #require(attrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let visibleIndentWidth = ("    " as NSString).size(withAttributes: [.font: baseFont]).width
        let expected = configuration.lists.indentPerLevel * 2 - visibleIndentWidth

        #expect(abs(paragraph.firstLineHeadIndent - expected) < 0.5)
        #expect(paragraph.headIndent == configuration.lists.indentPerLevel * 3)
    }

    @Test func appKitListParagraphAttributesRecognizeWYSIWYGNestedMarkers() throws {
        let text = """
        • Parent
          ◦ Child
            ▪ Grandchild
        """
        let baseFont = NSFont.systemFont(ofSize: 14)
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let nsText = text as NSString
        let attrs = MarkdownLists.paragraphAttributes(
            for: text,
            baseFont: baseFont,
            nsText: nsText,
            fullRange: NSRange(location: 0, length: nsText.length),
            listsEnabled: true,
            defaultLineHeight: 18,
            defaultParagraphSpacing: 2,
            configuration: configuration
        )

        #expect(attrs.count == 3)
        let childRange = nsText.range(of: "  ◦ Child")
        let grandchildRange = nsText.range(of: "    ▪ Grandchild")
        let childParagraph = try #require(attrs.first { $0.range == childRange }?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let grandchildParagraph = try #require(attrs.first { $0.range == grandchildRange }?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let childVisibleIndentWidth = ("  " as NSString).size(withAttributes: [.font: baseFont]).width
        let grandchildVisibleIndentWidth = ("    " as NSString).size(withAttributes: [.font: baseFont]).width

        #expect(abs(childParagraph.firstLineHeadIndent - (configuration.lists.indentPerLevel - childVisibleIndentWidth)) < 0.5)
        #expect(abs(grandchildParagraph.firstLineHeadIndent - (configuration.lists.indentPerLevel * 2 - grandchildVisibleIndentWidth)) < 0.5)
        #expect(grandchildParagraph.headIndent > childParagraph.headIndent)
    }

    @Test func appKitStyleApplierMapsTableSemanticsToVisualAttributes() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 10), styles: [
                    .table(.table)
                ]),
                StyledRangePlan(range: NSRange(location: 0, length: 4), styles: [
                    .table(.headerCell(column: 0, alignment: .left))
                ])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: .default
        )

        #expect(attrs.count == 2)
        #expect(attrs[0].attributes[.markdownTable] as? Bool == true)
        #expect(attrs[0].attributes[.markdownTableBorderColor] is NSColor)
        #expect(attrs[0].attributes[.paragraphStyle] is NSParagraphStyle)
        #expect(attrs[0].attributes[.backgroundColor] == nil)
        #expect(attrs[0].attributes[.font] == nil)
        #expect(attrs[1].attributes[.markdownTableHeader] as? Bool == true)
        #expect(attrs[1].attributes[.backgroundColor] is NSColor)
        #expect(attrs[1].attributes[.font] is NSFont)
    }

    @Test func appKitStyleApplierMapsTableColumnAlignmentToTabStops() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 20), styles: [
                    .table(.columnLayout(columns: [
                        MarkdownTableColumn(index: 0, alignment: .left),
                        MarkdownTableColumn(index: 1, alignment: .center),
                        MarkdownTableColumn(index: 2, alignment: .right)
                    ]))
                ])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: .default
        )
        let paragraph = try #require(attrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let tabStops = paragraph.tabStops
        let tabInterval = paragraph.defaultTabInterval

        #expect(tabStops.count >= 3)
        #expect(paragraph.lineBreakMode == .byCharWrapping)
        #expect(tabStops[0].alignment == .left)
        #expect(tabStops[1].alignment == .center)
        #expect(tabStops[2].alignment == .right)
        #expect(abs(tabStops[0].location - 6) < 0.5)
        #expect(abs(tabStops[1].location - (tabInterval * 1.5 - 6)) < 0.5)
        #expect(abs(tabStops[2].location - (tabInterval * 3 - 18)) < 0.5)
    }

    @MainActor
    @Test func appKitStyleApplierExpandsTrailingRightAlignedTableColumnToContainerWidth() throws {
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 300)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: 900, height: CGFloat.greatestFiniteMagnitude)
        let layoutManager = try #require(textView.textLayoutManager)
        let baseFont = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 20), styles: [
                    .table(.columnLayout(columns: [
                        MarkdownTableColumn(index: 0, alignment: .right),
                        MarkdownTableColumn(index: 1, alignment: .right)
                    ]))
                ])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            layoutBridge: LayoutBridge(layoutManager),
            configuration: .default
        )
        let paragraph = try #require(attrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let tabStops = paragraph.tabStops
        let tabInterval = paragraph.defaultTabInterval

        #expect(tabStops[0].alignment == .right)
        #expect(tabStops[1].alignment == .right)
        #expect(abs(tabStops[0].location - (tabInterval - 18)) < 0.5)
        #expect(abs(tabStops[1].location - (900 - 18)) < 0.5)
    }

    @Test func appKitStylerExpandsRenderedTableRowHeightForLongCellWithoutPrewrappingDisplay() throws {
        let longCell = String(repeating: "abcdef", count: 20)
        let source = """
        | Name | Value |
        | --- | --- |
        | \(longCell) | ok |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let nsDisplay = displayState.display as NSString
        let longRange = nsDisplay.range(of: longCell)
        try #require(longRange.location != NSNotFound)
        #expect(displayState.display.components(separatedBy: "\n").count == 2)

        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )
        let rowParagraphStyles = attrs.compactMap { styledRange -> NSParagraphStyle? in
            guard NSIntersectionRange(styledRange.range, longRange).length > 0 else { return nil }
            return styledRange.attributes[.paragraphStyle] as? NSParagraphStyle
        }

        #expect(rowParagraphStyles.contains { $0.minimumLineHeight > 60 })
    }

    @Test func appKitStylerDoesNotUseTabRowHeightFallbackForWysiwygRenderedTables() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | \(String(repeating: "abcdef", count: 20)) | ok |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.renderedTableRowHeightAttributes(
            text: displayState.display as NSString,
            plans: [],
            displayState: displayState,
            baseFont: font,
            layoutBridge: nil,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        #expect(attrs.isEmpty)
    }

    @Test func appKitStylerMarksHTMLBreakTableCellContinuationAsSameRenderedRow() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let nsDisplay = displayState.display as NSString
        let headerRange = nsDisplay.range(of: "Left")
        let firstBodyRange = nsDisplay.range(of: "col 2 is")
        let testRange = nsDisplay.range(of: "test")
        try #require(headerRange.location != NSNotFound)
        try #require(firstBodyRange.location != NSNotFound)
        try #require(testRange.location != NSNotFound)

        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        #expect(attrs.contains { styledRange in
            NSIntersectionRange(styledRange.range, testRange).length > 0
                && styledRange.attributes[.markdownTableRowKey] != nil
                && styledRange.attributes[.markdownTableCellColumn] as? Int == 1
        })
        #expect(attrs.contains { styledRange in
            NSIntersectionRange(styledRange.range, testRange).length > 0
                && (styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString)?.string == "centered\ntest"
        })
        #expect(attrs.contains { styledRange in
            NSIntersectionRange(styledRange.range, testRange).length > 0
                && (styledRange.attributes[.foregroundColor] as? NSColor)?.isEqual(NSColor.clear) == true
        })
        #expect(attrs.contains { styledRange in
            NSIntersectionRange(styledRange.range, headerRange).length > 0
                && (styledRange.attributes[.foregroundColor] as? NSColor)?.isEqual(NSColor.clear) == true
        })
        #expect(attrs.contains { styledRange in
            NSIntersectionRange(styledRange.range, firstBodyRange).length > 0
                && (styledRange.attributes[.foregroundColor] as? NSColor)?.isEqual(NSColor.clear) == true
        })
    }

    @Test func appKitStylerBuildsRenderedTableCellLayoutForInlineContent() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | **data**<br>`code` | [[Page]] |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let nsDisplay = displayState.display as NSString
        let dataRange = nsDisplay.range(of: "datacode")
        let pageRange = nsDisplay.range(of: "Page")
        try #require(dataRange.location != NSNotFound)
        try #require(pageRange.location != NSNotFound)

        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        let dataContent = try #require(attrs.compactMap { styledRange -> NSAttributedString? in
            guard NSIntersectionRange(styledRange.range, dataRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString
        }.first)
        let pageContent = try #require(attrs.compactMap { styledRange -> NSAttributedString? in
            guard NSIntersectionRange(styledRange.range, pageRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString
        }.first)

        #expect(dataContent.string == "data\ncode")
        #expect(pageContent.string == "Page")
    }

    @Test func appKitStylerBuildsRenderedTableCellLayoutForInlineLatexAtom() throws {
        let source = """
        | Formula | Value |
        | --- | --- |
        | $x^2$ | ok |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let latexDisplayRange = (displayState.display as NSString).range(
            of: MarkdownDisplayService.objectReplacementCharacter
        )
        try #require(latexDisplayRange.location != NSNotFound)

        let font = NSFont.systemFont(ofSize: 14)
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(latex: SwiftMathBridge()),
            editingMode: .wysiwyg
        )
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: configuration
        )

        let latexContent = try #require(attrs.compactMap { styledRange -> NSAttributedString? in
            guard NSIntersectionRange(styledRange.range, latexDisplayRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString
        }.first)

        #expect(latexContent.string == MarkdownDisplayService.objectReplacementCharacter)
        #expect(latexContent.attribute(.attachment, at: 0, effectiveRange: nil) != nil)
    }

    @Test func appKitRenderedTableBackingTextStaysInvisibleUnderOneRowKey() throws {
        let source = """
        | `head` | **bold head** |
        | :--- | :---- |
        | both `a` and b | `b` ==hi== |
        | [link `c`](https://example.com) | plain |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let styledRanges = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )
        let storage = NSTextStorage(string: displayState.display)
        let fullRange = NSRange(location: 0, length: storage.length)
        AppKitRenderAdapter.apply(
            styledRanges: styledRanges,
            to: storage,
            targetRanges: [fullRange],
            baseAttributes: [.font: font]
        )

        // A rendered table draws its cells itself. Nothing of the backing text shows:
        // not an inline code span's colour or tint, and not a link.
        // Every piece of a row also answers to the same row key, where hidden
        // markers split the row or not.
        let nsDisplay = displayState.display as NSString
        var lineStart = 0
        while lineStart < nsDisplay.length {
            let lineRange = nsDisplay.lineRange(for: NSRange(location: lineStart, length: 0))
            let key = storage.attribute(.markdownTableRowKey, at: lineStart, effectiveRange: nil) as? Int
            #expect(key == lineStart)
            for location in lineStart..<NSMaxRange(lineRange) {
                let foreground = storage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
                #expect((foreground?.alphaComponent ?? 1) <= 0.01)
                #expect(storage.attribute(.backgroundColor, at: location, effectiveRange: nil) == nil)
                let pieceKey = storage.attribute(.markdownTableRowKey, at: location, effectiveRange: nil)
                #expect(pieceKey == nil || (pieceKey as? Int) == key)
            }
            lineStart = NSMaxRange(lineRange)
        }
    }

    @Test func appKitRenderedTableCellContentKeepsInlineBackgrounds() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | `code` and ==mark== | plain |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let nsDisplay = displayState.display as NSString
        let cellRange = nsDisplay.range(of: "code and mark")
        try #require(cellRange.location != NSNotFound)
        let font = NSFont.systemFont(ofSize: 14)
        let styledRanges = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )
        let content = try #require(styledRanges.compactMap { styledRange -> NSAttributedString? in
            guard NSIntersectionRange(styledRange.range, cellRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString
        }.first)

        // Inline code and highlights keep their tint inside a cell, as outside one.
        let nsContent = content.string as NSString
        let codeRange = nsContent.range(of: "code")
        let markRange = nsContent.range(of: "mark")
        let plainRange = nsContent.range(of: " and ")
        #expect(content.attribute(.backgroundColor, at: codeRange.location, effectiveRange: nil) != nil)
        #expect(content.attribute(.backgroundColor, at: markRange.location, effectiveRange: nil) != nil)
        #expect(content.attribute(.backgroundColor, at: plainRange.location, effectiveRange: nil) == nil)
    }

    /// A text view in a scroll view that shows `source` in WYSIWYG, with its table laid out.
    @MainActor
    private func renderedTableFixture(
        _ source: String,
        width: CGFloat = 360,
        height: CGFloat = 220
    ) throws -> (
        scrollView: ClampedScrollView,
        textView: NativeTextView,
        bridge: LayoutBridge,
        coordinator: NativeTextViewCoordinator,
        state: MarkdownDisplayState
    ) {
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        var bindingText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.displayState = displayState
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: displayState,
            coordinator: coordinator,
            width: width,
            height: height
        )
        return (fixture.scrollView, fixture.textView, fixture.bridge, coordinator, displayState)
    }

    @MainActor
    @Test func appKitRenderedTableRowsLieUnderTheirBackingLines() throws {
        let fixture = try renderedTableFixture("""
        | Name | Count |
        | --- | --- |
        | one | two |
        | three | four |
        """)
        let layouts = fixture.coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView)
        let rows = try #require(layouts.first?.rowFrames)
        #expect(rows.count == 3)

        // TextKit draws its selection highlight and caret on the backing lines. A row
        // covers its line only when the two are the same rect, so the highlight lands
        // on the row that is selected.
        for (index, row) in rows.enumerated() {
            let backing = try #require(
                fixture.textView.viewRect(forCharacterRange: row.row.displayRange, using: fixture.bridge)
            )
            #expect(abs(backing.minX - row.rowRect.minX) < 0.5, "row \(index)")
            #expect(abs(backing.minY - row.rowRect.minY) < 0.5, "row \(index): line \(backing), row \(row.rowRect)")
            #expect(abs(backing.height - row.rowRect.height) < 0.5, "row \(index)")

            // Nothing between two rows; the room after the table stays with the last one.
            let style = try #require(
                fixture.textView.textStorage?.attribute(.paragraphStyle, at: row.row.displayRange.location, effectiveRange: nil)
                    as? NSParagraphStyle
            )
            if index < rows.count - 1 {
                #expect(style.paragraphSpacing == 0, "row \(index)")
            } else {
                #expect(style.paragraphSpacing > 0, "row \(index)")
            }
        }
    }

    @MainActor
    @Test func appKitRenderedTableBackingTextSitsOnItsCells() throws {
        let fixture = try renderedTableFixture("""
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | alpha | beta | gamma |
        | a longer left cell | b | g |
        """)
        let layouts = fixture.coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView)
        let row = try #require(layouts.first?.rowFrames.dropFirst().first)
        let originX = fixture.textView.textContainerOrigin.x
        let textContentManager = try #require(fixture.textView.textLayoutManager?.textContentManager)

        // Each column's tab stop is at the content edge the column aligns to.
        let style = try #require(
            fixture.textView.textStorage?.attribute(.paragraphStyle, at: row.row.displayRange.location, effectiveRange: nil)
                as? NSParagraphStyle
        )
        #expect(style.tabStops.count == row.cellFrames.count)
        // The leading tab and the ones between the cells take each cell's text to its
        // stop, so the row's backing glyphs lie under the glyphs the cells are drawn with.
        for cell in row.cellFrames {
            let content = cell.contentRect
            let alignment = (cell.cell.content.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment
            let tab = try #require(style.tabStops.first { $0.location >= content.minX - originX - 0.5 })
            let expectedTabLocation: CGFloat
            var expectedTextMinX: CGFloat?
            var expectedTextMaxX: CGFloat?
            switch alignment {
            case .right:
                expectedTabLocation = content.maxX - originX
                expectedTextMaxX = content.maxX - originX
                #expect(tab.alignment == .right)
            case .center:
                expectedTabLocation = content.midX - originX
                #expect(tab.alignment == .center)
            default:
                expectedTabLocation = content.minX - originX
                expectedTextMinX = content.minX - originX
                #expect(tab.alignment == .left)
            }
            #expect(abs(tab.location - expectedTabLocation) < 0.5, "column \(cell.cell.column)")

            let start = try #require(textContentManager.location(textContentManager.documentRange.location, offsetBy: cell.cell.displayRange.location))
            let end = try #require(textContentManager.location(start, offsetBy: cell.cell.displayRange.length))
            var textRect: CGRect?
            let cellTextRange = try #require(NSTextRange(location: start, end: end))
            fixture.textView.textLayoutManager?.enumerateTextSegments(
                in: cellTextRange,
                type: .standard,
                options: []
            ) { _, frame, _, _ in
                textRect = textRect.map { $0.union(frame) } ?? frame
                return true
            }
            let text = try #require(textRect, "column \(cell.cell.column)")
            if let expectedTextMinX {
                #expect(abs(text.minX - expectedTextMinX) < 0.5, "column \(cell.cell.column): text \(text)")
            }
            if let expectedTextMaxX {
                #expect(abs(text.maxX - expectedTextMaxX) < 0.5, "column \(cell.cell.column): text \(text)")
            }
        }
    }

    @MainActor
    @Test func appKitRenderedTableClicksFindTheCellTheyLandOnWhenScrolled() throws {
        let filler = (1...30).map { "Filler paragraph \($0) with a line of its own." }.joined(separator: "\n\n")
        let fixture = try renderedTableFixture(
            filler + "\n\n| Name | Count |\n| --- | --- |\n| one | two |\n| three | four |\n",
            height: 200
        )
        let clip = fixture.scrollView.contentView
        let layoutsBeforeScroll = fixture.coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView)
        let firstRowY = try #require(layoutsBeforeScroll.first?.rowFrames.first?.rowRect.minY)
        try #require(firstRowY > 400, "the table starts below the first viewport")

        clip.setBoundsOrigin(NSPoint(x: 0, y: firstRowY - 100))
        fixture.scrollView.reflectScrolledClipView(clip)
        fixture.textView.textLayoutManager?.ensureLayout(for: fixture.textView.textLayoutManager!.documentRange)
        let scrollOffset = clip.bounds.origin
        #expect(scrollOffset.y > 0)

        // The layout measures its rects from the visible top. A click arrives as a point
        // in the text view, which is further down by the scroll offset.
        let layouts = fixture.coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView)
        let cells = layouts.flatMap(\.rowFrames).flatMap(\.cellFrames)
        #expect(cells.count == 6)
        for cell in cells {
            let visiblePoint = CGPoint(x: cell.contentRect.minX + 4, y: cell.contentRect.midY)
            let documentPoint = CGPoint(x: visiblePoint.x, y: visiblePoint.y + scrollOffset.y)
            let windowPoint = clip.convert(documentPoint, to: nil)
            let context = try #require(fixture.textView.makePointerTextHitContext(windowPoint: windowPoint))
            let hit = try #require(context.renderedTableHit?.cellHit, "cell «\(cell.cell.content.string)» at \(visiblePoint)")
            #expect(hit.displayRange == cell.cell.displayRange)
            // The click lands a few points into the cell's text, so the insertion
            // point is one of the cell's own positions.
            #expect((cell.cell.displayRange.location...NSMaxRange(cell.cell.displayRange)).contains(context.chosenDisplayIndex))
        }
        // Drawing moves the rects by the same distance the other way.
        let drawOffset = MarkdownTextLayoutFragment.tableDrawOffset(in: fixture.textView)
        #expect(abs(drawOffset.x - (scrollOffset.x - fixture.textView.textContainerOrigin.x)) < 0.001)
        #expect(abs(drawOffset.y - (scrollOffset.y - fixture.textView.textContainerOrigin.y)) < 0.001)
    }

    @MainActor
    @Test func appKitRenderedTableRowsAreStyledAgainWhenTheWidthChanges() throws {
        let fixture = try renderedTableFixture("| Name | Count |\n| --- | --- |\n| one | two |\n")
        let rowLocation = try #require(fixture.coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView).first?.rowFrames.dropFirst().first?.row.displayRange.location)
        let font = fixture.textView.baseFont
        let manager = RenderedTableLayoutManager(runtimeSettings: .appKitCurrent)

        func tabLocations() throws -> [CGFloat] {
            let style = try #require(
                fixture.textView.textStorage?.attribute(.paragraphStyle, at: rowLocation, effectiveRange: nil) as? NSParagraphStyle
            )
            return style.tabStops.map(\.location)
        }
        func secondColumnTab() throws -> CGFloat {
            let width = try #require(fixture.bridge.tableLayoutWidth)
            return manager.tableWidth(columnCount: 2, baseFont: font, layoutBridge: fixture.bridge) / 2
                + manager.runtimeSettings.padding.left
        }

        // The fixture styles its rows with the text view already sized.
        #expect(try abs(tabLocations().last! - secondColumnTab()) < 0.5)

        // A wider text view makes the table wider, and the rows are styled for it.
        let narrowTab = try tabLocations().last!
        fixture.scrollView.frame.size.width = 860
        fixture.scrollView.tile()
        fixture.textView.syncManagedWidth(to: fixture.scrollView)
        fixture.coordinator.restyleTablesStyledAtAnotherWidth(in: fixture.textView)
        let wideTab = try tabLocations().last!
        #expect(wideTab > narrowTab + 100)
        #expect(try abs(wideTab - secondColumnTab()) < 0.5)
        #expect(fixture.coordinator.tableStylingWidth == fixture.bridge.tableLayoutWidth)

        // Nothing changes at the same width.
        fixture.coordinator.restyleTablesStyledAtAnotherWidth(in: fixture.textView)
        #expect(try tabLocations().last! == wideTab)
    }

    @Test func appKitRenderedTableLayoutCollectsDrawableCellsFromAttributes() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let textStorage = NSTextStorage(string: displayState.display)
        let fullRange = NSRange(location: 0, length: textStorage.length)
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: fullRange)

        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )
        for styledRange in attrs {
            textStorage.addAttributes(styledRange.attributes, range: styledRange.range)
        }

        let testDisplayRange = (displayState.display as NSString).range(of: "test")
        try #require(testDisplayRange.location != NSNotFound)
        let rowRange = try #require(RenderedTableLayout.rowRanges(
            intersecting: testDisplayRange,
            in: textStorage
        ).first)
        let rows = RenderedTableLayout.rows(in: textStorage)
        let cells = RenderedTableLayout.cells(in: rowRange, textStorage: textStorage)

        #expect(rows.count == 2)
        #expect(rows.last?.displayRange == rowRange)
        #expect(rows.last?.cellCount == 3)
        #expect(rows.last?.hasSoftBreak == true)
        #expect(cells.map(\.column) == [0, 1, 2])
        #expect(cells.map { $0.content.string } == ["col 2 is", "centered\ntest", "$12"])
        #expect(cells[1].hasSoftBreak)
        #expect(cells[1].displayMode == .renderedCell)
        let centerSourceRange = (source as NSString).range(of: "centered<br>test")
        try #require(centerSourceRange.location != NSNotFound)
        #expect(RenderedTableLayout.sourceLocation(
            forContentOffset: 8,
            in: cells[1],
            sourceText: source
        ) == centerSourceRange.location + 8)
        #expect(RenderedTableLayout.sourceLocation(
            forContentOffset: 9,
            in: cells[1],
            sourceText: source
        ) == centerSourceRange.location + 12)
        #expect(RenderedTableLayout.contentOffset(
            forSourceLocation: centerSourceRange.location + 12,
            in: cells[1],
            sourceText: source
        ) == 9)
        #expect(RenderedTableLayout.sourceLocation(
            forContentOffset: cells[1].content.length,
            in: cells[1],
            sourceText: source
        ) == NSMaxRange(centerSourceRange))

        let rowRect = CGRect(x: 10, y: 20, width: 480, height: 96)
        let columnCount = RenderedTableLayout.columnCount(
            in: rowRange,
            textStorage: textStorage,
            fallback: cells.count
        )
        let cellRects = cells.map {
            RenderedTableLayout.cellRect(
                rowRect: rowRect,
                rowLocation: rowRange.location,
                column: $0.column,
                columnCount: columnCount,
                textStorage: textStorage
            )
        }
        let cellFrames = RenderedTableLayout.cellFrames(
            in: rowRange,
            rowRect: rowRect,
            textStorage: textStorage
        )
        let separators = RenderedTableLayout.separatorXPositions(
            in: rowRange,
            rowRect: rowRect,
            textStorage: textStorage
        )

        #expect(columnCount == 3)
        #expect(separators.count == 2)
        #expect(cellRects[0].maxX < cellRects[1].minX)
        #expect(cellRects[1].maxX < cellRects[2].minX)
        #expect(cellRects[2].maxX <= rowRect.maxX)
        #expect(cellFrames.map { $0.cell.column } == [0, 1, 2])
        #expect(cellFrames[0].frameRect.minX == rowRect.minX)
        #expect(cellFrames[2].frameRect.maxX == rowRect.maxX)
        #expect(cellFrames[1].contentRect == cellRects[1])
        #expect(RenderedTableLayout.displayOffset(forContentOffset: 8, in: cells[1]) == 8)
        #expect(RenderedTableLayout.displayOffset(forContentOffset: 9, in: cells[1]) == 8)
        #expect(RenderedTableLayout.displayOffset(forContentOffset: cells[1].content.length, in: cells[1]) == cells[1].displayRange.length)
        #expect(cellFrames[1].cell.lineFragments.count >= 2)
        let secondLineCaretRect = try #require(RenderedTableLayout.caretRect(
            forContentOffset: 9,
            in: cellFrames[1]
        ))
        #expect(secondLineCaretRect.minY > cellFrames[1].contentRect.minY)
        #expect(secondLineCaretRect.midY <= cellFrames[1].contentRect.maxY)
        #expect(RenderedTableLayout.characterOffset(
            in: cellFrames[1],
            at: CGPoint(x: secondLineCaretRect.minX + 1, y: secondLineCaretRect.midY)
        ) == 9)

        let secondCellPoint = CGPoint(
            x: cellFrames[1].frameRect.midX,
            y: cellFrames[1].frameRect.midY
        )
        #expect(RenderedTableLayout.cellFrame(
            at: secondCellPoint,
            in: rowRange,
            rowRect: rowRect,
            textStorage: textStorage
        )?.cell.column == 1)

        let row = try #require(rows.last)
        let layout = RenderedTableLayout(
            layoutID: "test-table",
            rowFrames: [
                RenderedTableLayout.RowFrame(
                    layoutID: "test-row",
                    row: row,
                    rowRect: rowRect,
                    columnRects: RenderedTableLayoutManager().columnRects(
                        rowRect: rowRect,
                        columnCount: columnCount
                    ),
                    cellFrames: cellFrames
                )
            ]
        )
        #expect(layout.summary.layoutID == "test-table")
        #expect(layout.summary.rowCount == 1)
        #expect(layout.summary.cellCount == 3)
        #expect(layout.summary.columnCount == 3)
        #expect(layout.summary.softBreakCount == 1)
        #expect(layout.summary.wrappedCellCount >= 1)
        #expect(layout.summary.cellLineFragmentCount >= 4)
        #expect(layout.summary.debugFields.contains("tableLayoutID=test-table"))
        #expect(layout.summary.debugFields.contains("cellLineFragmentCount="))
    }

    @Test func appKitRenderedTableLayoutManagerGroupsContiguousRowsIntoSingleTables() throws {
        func rowFrame(
            location: Int,
            length: Int,
            y: CGFloat
        ) -> RenderedTableLayout.RowFrame {
            let displayRange = NSRange(location: location, length: length)
            let rect = CGRect(x: 16, y: y, width: 240, height: 22)
            return RenderedTableLayout.RowFrame(
                layoutID: "row-\(location)",
                row: RenderedTableLayout.Row(
                    key: location,
                    displayRange: displayRange,
                    cellCount: 3,
                    hasSoftBreak: false,
                    hasWrappedCell: false
                ),
                rowRect: rect,
                columnRects: RenderedTableLayoutManager().columnRects(
                    rowRect: rect,
                    columnCount: 3
                ),
                cellFrames: []
            )
        }

        let firstHeader = rowFrame(location: 0, length: 12, y: 0)
        let firstBody = rowFrame(location: 12, length: 16, y: 22)
        let secondTable = rowFrame(location: 80, length: 14, y: 110)
        let allRows = [firstHeader, firstBody, secondTable]

        let manager = RenderedTableLayoutManager()
        let firstLayout = manager.layout(containing: firstHeader, among: allRows)
        #expect(firstLayout.rowFrames.map(\.row.displayRange.location) == [0, 12])
        #expect(firstLayout.tableRect?.height == 44)

        let secondLayout = manager.layout(containing: secondTable, among: allRows)
        #expect(secondLayout.rowFrames.map(\.row.displayRange.location) == [80])
        #expect(secondLayout.tableRect == secondTable.rowRect)
    }

    @MainActor
    @Test func appKitTableStylingOnlyMeasuresRowsInDisplayScope() throws {
        let fixture = try renderedTableFixture("""
        **Intro**

        | Name | Count |
        | --- | --- |
        | one | two |
        | three | four |
        """)
        let display = fixture.state.display as NSString
        func styledCells(_ scope: NSRange?) -> [String] {
            MarkdownStyler.styleAttributes(
                text: fixture.state.display, fontName: fixture.coordinator.fontName, fontSize: 14,
                layoutBridge: fixture.bridge, caretLocation: 0, activeTokenIndices: [],
                scopedRanges: scope.map { [$0] }, displayState: fixture.state,
                configuration: fixture.coordinator.configuration
            ).compactMap {
                ($0.attributes[.markdownRenderedTableCellContent] as? NSAttributedString)?.string
            }
        }
        #expect(styledCells(nil) == ["Name", "Count", "one", "two", "three", "four"])
        #expect(styledCells(display.range(of: "Intro")).isEmpty)
        #expect(styledCells(display.range(of: "two")) == ["one", "two"])
    }

    @MainActor
    @Test func appKitRenderedTableScrollReusesMeasurementsButUpdatesGeometry() throws {
        let source = """
        | Name | Count |
        | --- | ---: |
        | one | two<br>lines |
        | three | four |
        """ + String(repeating: "\n\nMore text", count: 30)
        let fixture = try renderedTableFixture(source, height: 150)
        let cache = RenderedTableLayoutCache()
        let view = fixture.textView
        let bridge = fixture.bridge
        let initial = RenderedTableLayoutRequest(textView: view, layoutBridge: bridge)
        let before = cache.layouts(for: initial, textView: view, layoutBridge: bridge)
        let first = try #require(before.first?.rowFrames.first?.cellFrames.first)
        let clip = fixture.scrollView.contentView
        clip.setBoundsOrigin(NSPoint(x: 0, y: 18))
        fixture.scrollView.reflectScrolledClipView(clip)
        let scrolled = RenderedTableLayoutRequest(textView: view, layoutBridge: bridge)
        try #require(scrolled.visibleRect.origin != initial.visibleRect.origin)
        let after = cache.layouts(for: scrolled, textView: view, layoutBridge: bridge)
        let fresh = RenderedTableLayoutManager.default.layouts(for: scrolled, textView: view, layoutBridge: bridge)
        let moved = try #require(after.first?.rowFrames.first?.cellFrames.first)
        #expect(moved.cell.content === first.cell.content)
        #expect(moved.frameRect.minY != first.frameRect.minY)
        let frames = after.flatMap(\.rowFrames).flatMap(\.cellFrames)
        let expected = fresh.flatMap(\.rowFrames).flatMap(\.cellFrames)
        #expect(frames.count == 6)
        #expect(frames.map(\.frameRect) == expected.map(\.frameRect))
        #expect(frames.map(\.contentRect) == expected.map(\.contentRect))
        #expect(frames.map(\.drawRect) == expected.map(\.drawRect))
        #expect(frames.map(\.usedContentRect) == expected.map(\.usedContentRect))
    }

    @MainActor
    @Test func appKitRenderedTableLayoutCacheReusesRequestAndInvalidatesOnTextChange() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        var bindingText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.displayState = displayState
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: displayState,
            coordinator: coordinator
        )
        let textView = fixture.textView
        let bridge = fixture.bridge
        let displayRange = (displayState.display as NSString).range(of: "centeredtest")
        try #require(displayRange.location != NSNotFound)

        let request = RenderedTableLayoutRequest(
            displayRange: displayRange,
            textView: textView,
            layoutBridge: bridge
        )
        let cache = RenderedTableLayoutCache()
        let first = cache.layouts(for: request, textView: textView, layoutBridge: bridge)
        let second = cache.layouts(for: request, textView: textView, layoutBridge: bridge)

        #expect(!first.isEmpty)
        #expect(second.map(\.layoutID) == first.map(\.layoutID))
        #expect(cache.missCount == 1)
        #expect(cache.hitCount == 1)

        textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: " ")
        let textLayoutManager = try #require(fixture.textView.textLayoutManager)
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
        let changedRequest = RenderedTableLayoutRequest(
            displayRange: NSRange(location: displayRange.location + 1, length: displayRange.length),
            textView: textView,
            layoutBridge: bridge
        )
        _ = cache.layouts(for: changedRequest, textView: textView, layoutBridge: bridge)
        #expect(cache.missCount == 2)
    }

    @MainActor
    @Test func appKitRenderedTableLayoutManagerBuildsFromParsedDisplayStateWithoutCellAttributes() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownParsedDocument.parse(source, configuration: configuration.coreConfiguration)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: parsed,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: 220))
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = configuration
        let font = NSFont.systemFont(ofSize: 14)
        textView.baseFont = font
        textView.font = font
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        let textLayoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(textLayoutManager)
        textView.layoutBridge = bridge
        textView.string = displayState.display
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)

        let fullRange = NSRange(location: 0, length: (displayState.display as NSString).length)
        textView.textStorage?.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: fullRange)
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
        #expect(textView.textStorage?.attribute(.markdownRenderedTableCellContent, at: 0, effectiveRange: nil) == nil)

        let displayRange = (displayState.display as NSString).range(of: "centeredtest")
        try #require(displayRange.location != NSNotFound)
        let request = RenderedTableLayoutRequest(
            displayRange: nil,
            textView: textView,
            layoutBridge: bridge,
            parsedDocument: parsed,
            displayState: displayState,
            configuration: configuration
        )
        let layouts = RenderedTableLayoutManager.default.layouts(
            for: request,
            textView: textView,
            layoutBridge: bridge
        )
        let allCells = layouts.flatMap(\.cells)
        let allRowFrames = layouts.flatMap(\.rowFrames)
        let centerCell = try #require(allCells.first { $0.column == 1 && $0.content.string.contains("centered") })

        #expect(allRowFrames.count == 2)
        #expect(allCells.count == 6)
        #expect(centerCell.content.string == "centered\ntest")
        #expect(centerCell.hasSoftBreak)
        #expect(centerCell.lineFragments.count >= 2)
        #expect(layouts.reduce(0) { $0 + $1.summary.softBreakCount } == 1)
        #expect(layouts.reduce(0) { $0 + $1.summary.cellCount } == 6)
    }

    @MainActor
    @Test func appKitRenderedTableLayoutManagerBuildsStandardPastedPipeTable() throws {
        let source = """
        | First Header  | Second Header |
        | ------------- | ------------- |
        | Content Cell  | Content Cell  |
        | Content Cell  | Content Cell  |
        """
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownParsedDocument.parse(source, configuration: configuration.coreConfiguration)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: parsed,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        var bindingText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.displayState = displayState
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: displayState,
            coordinator: coordinator
        )

        let request = RenderedTableLayoutRequest(
            displayRange: nil,
            textView: fixture.textView,
            layoutBridge: fixture.bridge,
            parsedDocument: parsed,
            displayState: displayState,
            configuration: configuration
        )
        let layouts = RenderedTableLayoutManager.default.layouts(
            for: request,
            textView: fixture.textView,
            layoutBridge: fixture.bridge
        )
        let layout = try #require(layouts.first)
        let cells = layout.cells

        #expect(displayState.display == "\tFirst Header\tSecond Header\n\tContent Cell\tContent Cell\n\tContent Cell\tContent Cell")
        #expect(layouts.count == 1)
        #expect(layout.rowFrames.count == 3)
        #expect(layout.summary.columnCount == 2)
        #expect(cells.count == 6)
        #expect(cells.filter { $0.content.string == "Content Cell" }.count == 4)
        #expect(cells.allSatisfy { !$0.content.string.isEmpty })
        #expect(layout.summary.debugFields.contains("layoutRowCount=3"))
        #expect(layout.summary.debugFields.contains("layoutCellCount=6"))
    }

    @MainActor
    @Test func appKitRenderedTableInsertedIntoExistingDocumentReservesParagraphHeight() throws {
        let source = """
        # inchNote Help

        inchNote is a focused Markdown editor for writing, organizing, and exporting notes.

        | First Header  | Second Header |
        | ------------- | ------------- |
        | Content Cell  | Content Cell  |
        | Content Cell  | Content Cell  |

        ## Start Writing

        - Use bold, italic, inline code, tables, task lists, math, diagrams, and images.
        - Switch between WYSIWYG and Source mode from the toolbar or View menu.
        """
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownParsedDocument.parse(source, configuration: configuration.coreConfiguration)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: parsed,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        var bindingText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.displayState = displayState
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: displayState,
            coordinator: coordinator,
            width: 900,
            height: 640
        )
        let request = RenderedTableLayoutRequest(
            displayRange: nil,
            textView: fixture.textView,
            layoutBridge: fixture.bridge,
            parsedDocument: parsed,
            displayState: displayState,
            configuration: configuration
        )
        let layout = try #require(RenderedTableLayoutManager.default.layouts(
            for: request,
            textView: fixture.textView,
            layoutBridge: fixture.bridge
        ).first)
        let tableRect = try #require(layout.tableRect)
        let startWritingRange = (displayState.display as NSString).range(of: "Start Writing")
        try #require(startWritingRange.location != NSNotFound)
        let startWritingRect = try #require(fixture.textView.viewRect(
            forCharacterRange: startWritingRange,
            using: fixture.bridge
        ))

        #expect(layout.rowFrames.count == 3)
        #expect(layout.cells.count == 6)
        #expect(startWritingRect.minY >= tableRect.maxY - 1)
    }

    @Test func appKitRenderedTableCellContentRestoresVisibleForegroundWhenNestedStylingHidesEverything() throws {
        let source = """
        | A | B |
        | --- | --- |
        | 1 | 2 |
        """
        let font = NSFont.systemFont(ofSize: 14)
        let content = RenderedTableLayoutManager.attributedCellContent(
            source: source,
            displayMode: .renderedCell,
            isHeader: false,
            baseFont: font,
            fontName: font.fontName,
            fontSize: font.pointSize,
            alignment: .left,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        var hasVisibleForeground = false
        content.enumerateAttributes(
            in: NSRange(location: 0, length: content.length),
            options: []
        ) { attrs, range, stop in
            let substring = (content.string as NSString).substring(with: range)
            guard substring.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else {
                return
            }
            if let color = attrs[.foregroundColor] as? NSColor {
                hasVisibleForeground = color.alphaComponent > 0.01
            } else {
                hasVisibleForeground = true
            }
            if hasVisibleForeground {
                stop.pointee = true
            }
        }

        #expect(content.string.contains("A"))
        #expect(hasVisibleForeground)
    }

    @MainActor
    @Test func appKitRenderedTableLayoutManagerDoesNotFallbackToStaleAttrsForWholeTableSourceReveal() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | **data** | 1 |
        """
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownParsedDocument.parse(source, configuration: configuration.coreConfiguration)
        let renderedState = MarkdownDisplayService.makeDisplayState(
            from: parsed,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        var bindingText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.displayState = renderedState
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: renderedState,
            coordinator: coordinator
        )
        let textStorage = try #require(fixture.textView.textStorage)
        #expect(!RenderedTableLayout.rows(in: textStorage).isEmpty)

        let wholeTableRange = NSRange(location: 0, length: (source as NSString).length)
        let sourceRevealState = MarkdownDisplayService.makeDisplayState(
            from: parsed,
            mode: .wysiwyg,
            sourceRevealRanges: [wholeTableRange],
            configuration: configuration.coreConfiguration
        )
        let request = RenderedTableLayoutRequest(
            displayRange: nil,
            textView: fixture.textView,
            layoutBridge: fixture.bridge,
            parsedDocument: parsed,
            displayState: sourceRevealState,
            configuration: configuration
        )
        let layouts = RenderedTableLayoutManager.default.layouts(
            for: request,
            textView: fixture.textView,
            layoutBridge: fixture.bridge
        )

        #expect(layouts.isEmpty)
        coordinator.displayState = sourceRevealState
        let debugFields = coordinator.wysiwygRenderedTableLayoutDebugFields()
        #expect(debugFields.contains("tableLayoutID=none"))
        #expect(debugFields.contains("tableLayoutGroupCount=0"))
        #expect(debugFields.contains("layoutRowCount=0"))
        #expect(debugFields.contains("layoutCellCount=0"))
        #expect(debugFields.contains("tableLayoutMissing=1"))
    }

    @Test func appKitRenderedTableLayoutManagerConstrainsColumnsAndOverflow() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | short | a very very very long centered value that must wrap inside the column | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let textStorage = NSTextStorage(string: displayState.display)
        let fullRange = NSRange(location: 0, length: textStorage.length)
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: fullRange)

        for styledRange in MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        ) {
            textStorage.addAttributes(styledRange.attributes, range: styledRange.range)
        }

        let longDisplayRange = (displayState.display as NSString).range(of: "very very")
        let rowRange = try #require(RenderedTableLayout.rowRanges(
            intersecting: longDisplayRange,
            in: textStorage
        ).first)
        var settings = RenderedTableRuntimeSettings.default
        settings.padding = RenderedTableCellPadding(top: 4, left: 6, bottom: 4, right: 6)
        settings.rowHeightMode = .locked(24)
        settings.defaultVerticalAlignment = .middle
        let manager = RenderedTableLayoutManager(runtimeSettings: settings)
        #expect(RenderedTableLayoutManager.default.contentWidth(columnCount: 3, tableWidth: 300) == 76)
        #expect(manager.rowHeight(forMeasuredCellHeights: [120], minimumLineHeight: 18) == 24)
        let rowRect = CGRect(x: 10, y: 20, width: 300, height: 72)
        let frames = manager.cellFrames(in: rowRange, rowRect: rowRect, textStorage: textStorage)

        #expect(frames.count == 3)
        #expect(frames[0].frameRect.width == 100)
        #expect(frames[1].frameRect.minX == 110)
        #expect(frames[2].frameRect.maxX == 310)
        #expect(frames.allSatisfy { $0.contentRect.minX >= $0.frameRect.minX })
        #expect(frames.allSatisfy { $0.contentRect.maxX <= $0.frameRect.maxX })
        #expect(frames[1].hasOverflow)
        #expect(frames[1].cell.hasOverflow)
        #expect(frames[1].cell.hasWrappedContent)
        #expect(frames[1].cell.verticalAlignment == .middle)
        #expect(frames[1].drawRect.minY >= frames[1].contentRect.minY)
        #expect(frames[1].drawRect.maxY <= frames[1].contentRect.maxY)
        #expect(manager.separatorXPositions(in: rowRange, rowRect: rowRect, textStorage: textStorage) == [110, 210])

        let row = try #require(RenderedTableLayout.row(forKey: rowRange.location, in: textStorage))
        let layout = RenderedTableLayout(
            layoutID: "overflow-table",
            rowFrames: [
                RenderedTableLayout.RowFrame(
                    layoutID: "overflow-row",
                    row: row,
                    rowRect: rowRect,
                    columnRects: manager.columnRects(rowRect: rowRect, columnCount: 3),
                    cellFrames: frames
                )
            ]
        )
        #expect(layout.summary.overflowCellCount == 1)
        #expect(layout.summary.wrappedCellCount >= 1)
        #expect(layout.summary.debugFields.contains("overflowCellCount=1"))
    }

    @Test func appKitRenderedTableLayoutManagerAppliesVerticalAlignmentForShortCell() throws {
        let source = """
        | Left | Center |
        | --- | --- |
        | short | value |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let textStorage = NSTextStorage(string: displayState.display)
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: NSRange(location: 0, length: textStorage.length))
        for styledRange in MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        ) {
            textStorage.addAttributes(styledRange.attributes, range: styledRange.range)
        }

        let valueRange = (displayState.display as NSString).range(of: "value")
        let rowRange = try #require(RenderedTableLayout.rowRanges(
            intersecting: valueRange,
            in: textStorage
        ).first)
        var middleSettings = RenderedTableRuntimeSettings.default
        middleSettings.defaultVerticalAlignment = .middle
        let middleFrame = try #require(RenderedTableLayoutManager(runtimeSettings: middleSettings)
            .cellFrames(in: rowRange, rowRect: CGRect(x: 0, y: 0, width: 240, height: 96), textStorage: textStorage)
            .first { $0.cell.column == 1 })

        var bottomSettings = RenderedTableRuntimeSettings.default
        bottomSettings.defaultVerticalAlignment = .bottom
        let bottomFrame = try #require(RenderedTableLayoutManager(runtimeSettings: bottomSettings)
            .cellFrames(in: rowRange, rowRect: CGRect(x: 0, y: 0, width: 240, height: 96), textStorage: textStorage)
            .first { $0.cell.column == 1 })

        #expect(middleFrame.drawRect.minY > middleFrame.contentRect.minY)
        #expect(middleFrame.drawRect.maxY < middleFrame.contentRect.maxY)
        #expect(bottomFrame.drawRect.maxY == bottomFrame.contentRect.maxY)
        #expect(bottomFrame.drawRect.minY > middleFrame.drawRect.minY)
        let middleCaret = try #require(RenderedTableLayout.caretRect(forContentOffset: 0, in: middleFrame))
        let bottomCaret = try #require(RenderedTableLayout.caretRect(forContentOffset: 0, in: bottomFrame))
        #expect(middleCaret.minY >= middleFrame.drawRect.minY)
        #expect(bottomCaret.minY >= bottomFrame.drawRect.minY)
    }

    @Test func appKitRenderedTableCellLayoutKeepsHorizontalAlignmentForCaretAndHitTest() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | left | centered | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let textStorage = NSTextStorage(string: displayState.display)
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: NSRange(location: 0, length: textStorage.length))
        for styledRange in MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        ) {
            textStorage.addAttributes(styledRange.attributes, range: styledRange.range)
        }

        let rightRange = (displayState.display as NSString).range(of: "$12")
        let rowRange = try #require(RenderedTableLayout.rowRanges(
            intersecting: rightRange,
            in: textStorage
        ).first)
        let frames = RenderedTableLayout.cellFrames(
            in: rowRange,
            rowRect: CGRect(x: 0, y: 0, width: 360, height: 64),
            textStorage: textStorage
        )
        let centerFrame = try #require(frames.first { $0.cell.column == 1 })
        let rightFrame = try #require(frames.first { $0.cell.column == 2 })
        let centerStart = try #require(RenderedTableLayout.caretRect(forContentOffset: 0, in: centerFrame))
        let centerEnd = try #require(RenderedTableLayout.caretRect(forContentOffset: centerFrame.cell.content.length, in: centerFrame))
        let rightEnd = try #require(RenderedTableLayout.caretRect(forContentOffset: rightFrame.cell.content.length, in: rightFrame))

        #expect(centerStart.minX > centerFrame.contentRect.minX + 8)
        #expect(centerEnd.maxX < centerFrame.contentRect.maxX - 8)
        #expect(rightEnd.minX > rightFrame.contentRect.midX)
        #expect(RenderedTableLayout.characterOffset(
            in: rightFrame,
            at: CGPoint(x: rightFrame.contentRect.maxX - 1, y: rightEnd.midY)
        ) == rightFrame.cell.content.length)
        #expect(RenderedTableLayout.characterOffset(
            in: centerFrame,
            at: CGPoint(x: centerFrame.contentRect.midX, y: centerStart.midY)
        ) > 0)
    }

    @Test func appKitRenderedTableCellLayoutScalesImageAtomToCellWidth() throws {
        let image = NSImage(size: NSSize(width: 200, height: 100))
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let content = NSMutableAttributedString(attachment: attachment)
        content.addAttribute(
            .font,
            value: NSFont.systemFont(ofSize: 14),
            range: NSRange(location: 0, length: content.length)
        )

        let result = RenderedTableCellLayoutEngine.layout(
            content: content,
            constrainedTo: 80
        )
        let scaledAttachment = try #require(result.content.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)

        #expect(scaledAttachment.bounds.width == 80)
        #expect(scaledAttachment.bounds.height == 40)
        #expect(abs(result.imageScale - 0.4) < 0.001)
        #expect(result.runs.contains { run in
            if case .atom(let size) = run {
                return size.width <= 80
            }
            return false
        })
    }

    @MainActor
    @Test func appKitRenderedTablePointerHitUsesLayoutCellFrame() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 220))
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = configuration
        textView.baseFont = font
        textView.font = font
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        var storageText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: font.fontName,
            fontSize: font.pointSize,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.textView = textView
        coordinator.displayState = displayState
        textView.delegate = coordinator
        let textLayoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(textLayoutManager)
        textView.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        textView.string = displayState.display
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)

        let fullRange = NSRange(location: 0, length: (displayState.display as NSString).length)
        textView.textStorage?.setAttributes([
            .font: font,
            .foregroundColor: NSColor.textColor
        ], range: fullRange)
        let styledRanges = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: font.pointSize,
            layoutBridge: bridge,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: configuration
        )
        for styledRange in styledRanges {
            textView.textStorage?.addAttributes(styledRange.attributes, range: styledRange.range)
        }
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)

        let centerDisplayRange = (displayState.display as NSString).range(of: "centeredtest")
        try #require(centerDisplayRange.location != NSNotFound)
        let parsed = MarkdownParsedDocument.parse(source, configuration: configuration.coreConfiguration)
        let request = RenderedTableLayoutRequest(
            displayRange: centerDisplayRange,
            textView: textView,
            layoutBridge: bridge,
            parsedDocument: parsed,
            displayState: displayState,
            configuration: configuration
        )
        let layouts = RenderedTableLayoutManager.default.layouts(
            for: request,
            textView: textView,
            layoutBridge: bridge
        )
        let layout = try #require(layouts.first)
        let cachedLayouts = coordinator.renderedTableLayouts(intersecting: centerDisplayRange, in: textView)
        let cachedLayout = try #require(cachedLayouts.first)
        let fullTableLayout = try #require(coordinator.renderedTableLayout(in: textView))
        let stateDebug = coordinator.wysiwygRenderedTableLayoutDebugFields()
        let rowFrames = layout.rowFrames
        let centerCellFrame = try #require(rowFrames.flatMap(\.cellFrames).first { $0.cell.column == 1 && $0.cell.content.string.contains("centered") })
        #expect(rowFrames.count == 2)
        #expect(rowFrames.allSatisfy { $0.cellFrames.count == 3 })
        #expect(layout.layoutID.hasPrefix("table-"))
        #expect(cachedLayout.layoutID == layout.layoutID)
        #expect(cachedLayout.tableRect == layout.tableRect)
        #expect(fullTableLayout.layoutID.hasPrefix("table-"))
        let fullTableRect = try #require(fullTableLayout.tableRect)
        let rowTableRect = try #require(layout.tableRect)
        #expect(fullTableRect == rowTableRect)
        #expect(stateDebug.contains("tableLayoutID=\(fullTableLayout.layoutID)"))
        #expect(stateDebug.contains("layoutCellCount="))
        #expect(layout.cells.count == 6)
        #expect(RenderedTableLayoutManager.default.tableRect(
            intersecting: centerDisplayRange,
            textView: textView,
            layoutBridge: bridge
        ) == layout.tableRect)

        let hit = try #require(textView.renderedTableHit(
            at: CGPoint(x: centerCellFrame.contentRect.maxX - 2, y: centerCellFrame.contentRect.minY + 4),
            visibleRange: nil
        )?.cellHit)

        #expect(hit.column == 1)
        #expect(hit.displayRange == centerCellFrame.cell.displayRange)
        #expect(hit.displayLocation > centerCellFrame.cell.displayRange.location)
        #expect(hit.displayLocation <= NSMaxRange(centerCellFrame.cell.displayRange))
        #expect(hit.sourceRange == centerCellFrame.cell.sourceRange)
        let hitSourceLocation = try #require(hit.sourceLocation)
        #expect(hit.contentCharacterOffset > 0)
        #expect(hit.frameRect == centerCellFrame.frameRect)
        #expect(hit.contentRect == centerCellFrame.contentRect)

        coordinator.pendingRenderedTablePointerSourceSelection = NativeTextViewCoordinator.RenderedTablePointerSourceSelection(
            displaySelection: NSRange(location: hit.displayLocation, length: 0),
            sourceSelection: NSRange(location: hitSourceLocation, length: 0),
            createdAt: Date()
        )
        let caretRect = try #require(textView.insertionPointRect(
            forCollapsedSelection: NSRange(location: hit.displayLocation, length: 0)
        ))
        #expect(caretRect.minX >= centerCellFrame.contentRect.minX)
        #expect(caretRect.midY >= centerCellFrame.contentRect.minY)
        #expect(caretRect.midY <= centerCellFrame.contentRect.maxY)

        coordinator.pendingRenderedTablePointerSourceSelection = nil
        let keyboardLikeSelection = NSRange(location: centerCellFrame.cell.displayRange.location + 3, length: 0)
        let keyboardCaretRect = try #require(textView.insertionPointRect(
            forCollapsedSelection: keyboardLikeSelection
        ))
        #expect(keyboardCaretRect.minX >= centerCellFrame.contentRect.minX)
        #expect(keyboardCaretRect.maxX <= centerCellFrame.contentRect.maxX + 1)
        #expect(keyboardCaretRect.midY >= centerCellFrame.contentRect.minY)
        #expect(keyboardCaretRect.midY <= centerCellFrame.contentRect.maxY)

        var reportedSelection: TableSelection?
        coordinator.onTableSelectionChange = { reportedSelection = $0 }
        textView.setSelectedRange(keyboardLikeSelection)
        coordinator.updateTableSelection(textView: textView)
        let tableSelection = try #require(reportedSelection)
        #expect(tableSelection.rect == fullTableRect)
        #expect(tableSelection.context.tableRange.location == 0)
    }

    @MainActor
    @Test func appKitPointerHitContextPrefersRenderedTableCellHitIndex() {
        let tableHit = RenderedTablePointerCellHit(
            column: 2,
            displayRange: NSRange(location: 42, length: 3),
            displayLocation: 44,
            sourceRange: NSRange(location: 120, length: 8),
            sourceLocation: 122,
            contentCharacterOffset: 2,
            frameRect: CGRect(x: 20, y: 30, width: 140, height: 44),
            contentRect: CGRect(x: 32, y: 37, width: 116, height: 30)
        )
        let context = PointerTextHitContext(
            windowPoint: .zero,
            localPoint: .zero,
            clipPoint: nil,
            viewportPoint: nil,
            visualPoint: .zero,
            containerPoint: .zero,
            viewportContentPoint: nil,
            scrollOffset: .zero,
            fractionHitIndex: 4,
            caretHitIndex: 5,
            nearestCaretIndex: 6,
            viewportFractionHitIndex: NSNotFound,
            viewportCaretHitIndex: NSNotFound,
            fraction: 0,
            viewportFraction: 0,
            hitIndices: [44, 6, 5, 4],
            visibleRange: nil,
            displayLength: 80,
            displayText: "placeholder" as NSString,
            renderedTableHit: nil,
            renderedTableCellHit: tableHit
        )
        let textView = NativeTextView()

        #expect(context.chosenDisplayIndex == 44)
        #expect(textView.pointerStaticClickInsertionIndex(in: context) == 44)
    }

    @MainActor
    @Test func appKitStorageSelectionUsesRenderedTablePointerSourceOverride() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | col 2 is | centered<br>test | $12 |
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: source, mode: .wysiwyg)
        let centerDisplayRange = (displayState.display as NSString).range(of: "centeredtest")
        let centerSourceRange = (source as NSString).range(of: "centered<br>test")
        try #require(centerDisplayRange.location != NSNotFound)
        try #require(centerSourceRange.location != NSNotFound)

        var storageText = source
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.displayState = displayState

        let displaySelection = NSRange(location: centerDisplayRange.location + 8, length: 0)
        let sourceSelection = NSRange(location: centerSourceRange.location + 12, length: 0)

        coordinator.pendingRenderedTablePointerSourceSelection = NativeTextViewCoordinator.RenderedTablePointerSourceSelection(
            displaySelection: displaySelection,
            sourceSelection: sourceSelection,
            createdAt: Date()
        )

        #expect(coordinator.storageSelectionRange(forDisplaySelection: displaySelection) == sourceSelection)
    }

    @Test func appKitStylerUsesSourceTextForTableCellSourceReveal() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | **data** | 1 |
        """
        let cellSourceRange = (source as NSString).range(of: "**data**")
        try #require(cellSourceRange.location != NSNotFound)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg,
            sourceRevealRanges: [cellSourceRange]
        )
        let cellDisplayRange = displayState.displayRange(forStorageRange: cellSourceRange)
        try #require(cellDisplayRange.location != NSNotFound)

        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        let cellContent = try #require(attrs.compactMap { styledRange -> NSAttributedString? in
            guard NSIntersectionRange(styledRange.range, cellDisplayRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellContent] as? NSAttributedString
        }.first)
        let cellMode = try #require(attrs.compactMap { styledRange -> String? in
            guard NSIntersectionRange(styledRange.range, cellDisplayRange).length > 0 else { return nil }
            return styledRange.attributes[.markdownRenderedTableCellDisplayMode] as? String
        }.first)

        #expect(cellContent.string == "**data**")
        #expect(cellMode == RenderedTableLayout.CellDisplayMode.cellSourceReveal.rawValue)
    }

    @Test func appKitStylerDoesNotBuildRenderedLayoutForWholeTableSourceReveal() throws {
        let source = """
        | Name | Value |
        | --- | --- |
        | **data** | 1 |
        """
        let wholeTableRange = NSRange(location: 0, length: (source as NSString).length)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg,
            sourceRevealRanges: [wholeTableRange]
        )

        let font = NSFont.systemFont(ofSize: 14)
        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: font.fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        )

        #expect(!attrs.contains { $0.attributes[.markdownRenderedTableCellContent] is NSAttributedString })
        #expect(!attrs.contains { $0.attributes[.markdownRenderedTableCellDisplayMode] != nil })
    }

    @Test func appKitSwiftMathBridgeRendersNestedLatexDelimiters() throws {
        let renderer = SwiftMathBridge()
        let result = try #require(renderer.render(
            latex: #"$$\(\sqrt{3x-1}+(1+x)^2\)$$"#,
            fontSize: 16,
            theme: .default
        ))

        #expect(result.image.size.width > 0)
        #expect(result.size.height > 0)
        #expect(result.baselineOffset >= 0)
    }

    @MainActor
    @Test func appKitTextViewRoutesTableRowKeyboardShortcuts() throws {
        let textView = NativeTextView(usingTextLayoutManager: true)
        var commands: [MarkdownTableEditCommand] = []
        textView.performTableEdit = { command in
            commands.append(command)
            return true
        }

        let insertEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        ))
        let deleteEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\u{7F}",
            charactersIgnoringModifiers: "\u{7F}",
            isARepeat: false,
            keyCode: 51
        ))

        #expect(textView.performKeyEquivalent(with: insertEvent))
        #expect(textView.performKeyEquivalent(with: deleteEvent))
        #expect(commands == [.insertRowBelow, .deleteRow])
    }

    @MainActor
    @Test func appKitLayoutBridgeUsesTextKit2ViewportForVisibleRange() throws {
        let lines = (0..<80).map { "Line \($0)" }.joined(separator: "\n")
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 320, height: 1_800)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: 320, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(NSAttributedString(
            string: lines,
            attributes: [.font: NSFont.systemFont(ofSize: 14)]
        ))

        let layoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(layoutManager)
        bridge.ensureLayout(for: NSRange(location: 0, length: (lines as NSString).length))

        let topRange = try #require(bridge.visibleCharacterRange(in: CGRect(x: 0, y: 0, width: 320, height: 40)))
        let lowerRange = try #require(bridge.visibleCharacterRange(in: CGRect(x: 0, y: 500, width: 320, height: 40)))

        #expect(topRange.length < (lines as NSString).length)
        #expect(lowerRange.length < (lines as NSString).length)
        #expect(lowerRange.location > topRange.location)
    }

    @MainActor
    @Test func appKitLayoutBridgeUsesTextKit2LineFragmentOriginsForWrappedParagraph() throws {
        let text = "This paragraph is intentionally long enough to wrap across several TextKit 2 line fragments in a narrow container."
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 120, height: 400)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: 120, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 14)]
        ))

        let layoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(layoutManager)
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        bridge.ensureLayout(for: fullRange)

        var expectedRects: [CGRect] = []
        layoutManager.enumerateTextLayoutFragments(
            from: layoutManager.documentRange.location,
            options: []
        ) { fragment in
            let rects = fragment.textLineFragments
                .map { $0.typographicBounds.offsetBy(
                    dx: fragment.layoutFragmentFrame.origin.x,
                    dy: fragment.layoutFragmentFrame.origin.y
                ) }
                .filter { $0.width > 0 && $0.height > 0 }
            if rects.count > 1 {
                expectedRects = rects
                return false
            }
            return true
        }

        let actualRects = bridge.lineFragments(for: fullRange).map(\.usedRect)
        #expect(expectedRects.count > 1)
        #expect(actualRects.count >= expectedRects.count)

        for index in expectedRects.indices {
            let expected = expectedRects[index]
            let actual = actualRects[index]
            #expect(abs(actual.minX - expected.minX) < 0.5)
            #expect(abs(actual.minY - expected.minY) < 0.5)
            #expect(abs(actual.height - expected.height) < 0.5)
        }
    }

    @MainActor
    @Test func appKitLayoutBridgeMapsExtraLineFragmentToDocumentEnd() throws {
        let text = "alpha\n"
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 200, height: 160)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 14)]
        ))

        let layoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(layoutManager)
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        bridge.ensureLayout(for: fullRange)

        var extraLinePoint: CGPoint?
        layoutManager.enumerateTextLayoutFragments(
            from: layoutManager.documentRange.location,
            options: []
        ) { fragment in
            guard let extraLine = fragment.textLineFragments.first(where: { $0.characterRange.length == 0 }) else {
                return true
            }
            let rect = extraLine.typographicBounds.offsetBy(
                dx: fragment.layoutFragmentFrame.origin.x,
                dy: fragment.layoutFragmentFrame.origin.y
            )
            extraLinePoint = CGPoint(
                x: fragment.layoutFragmentFrame.minX + 1,
                y: rect.midY
            )
            return false
        }

        let point = try #require(extraLinePoint)
        #expect(bridge.characterIndex(at: point) == (text as NSString).length)
    }

    @Test func appKitConfigurationExposesCoreConfiguration() {
        var config = MarkdownEditorConfiguration.default
        config.headings = HeadingStyle(fontMultipliers: [3, 2, 1.5, 1, 0.9, 0.8])
        config.textInsets = TextInsets(horizontal: 12, vertical: 8)
        config.blockQuote = BlockQuoteStyle(indentPerLevel: 24, extraLineHeight: 3)
        config.textLayout = TextLayoutPolicy(lineWrapping: .noWrap, showsLineNumbers: true, lineNumberGutterWidth: 56)
        config.syntaxExtensions = .disabled

        #expect(config.coreConfiguration.headings.fontMultiplier(for: 1) == 3)
        #expect(config.coreConfiguration.textInsets.horizontal == 12)
        #expect(config.coreConfiguration.textInsets.vertical == 8)
        #expect(config.coreConfiguration.blockQuote.indentPerLevel == 24)
        #expect(config.coreConfiguration.textLayout.lineWrapping == .noWrap)
        #expect(config.coreConfiguration.textLayout.showsLineNumbers)
        #expect(config.coreConfiguration.textLayout.lineNumberGutterWidth == 56)
        #expect(config.coreConfiguration.syntaxExtensions == .disabled)
    }

    @Test func appKitStylerHonorsSyntaxExtensionConfigurationInFallbackParse() {
        var configuration = MarkdownEditorConfiguration.default
        configuration.syntaxExtensions = .disabled

        let ranges = MarkdownStyler.styleAttributes(
            text: "==highlight==",
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            configuration: configuration
        )

        #expect(!ranges.contains { $0.attributes[.backgroundColor] != nil })
    }

    @Test func appKitStyleApplierUsesLineHeightMultiplierAcrossParagraphRoles() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let configuration = MarkdownEditorConfiguration(
            paragraph: ParagraphStyle(lineHeightExtraSpacing: 2, lineHeightMultiplier: 1.5)
        )
        let bodyAttrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 5), styles: [.paragraph(.body)])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: configuration
        )
        let codeAttrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(range: NSRange(location: 0, length: 5), styles: [.paragraph(.codeBlock)])
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: codeFont,
            codeBackgroundColor: .red,
            configuration: configuration
        )

        let bodyParagraph = try #require(bodyAttrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)
        let codeParagraph = try #require(codeAttrs.first?.attributes[.paragraphStyle] as? NSParagraphStyle)

        #expect(bodyParagraph.minimumLineHeight > ceil(baseFont.ascender - baseFont.descender + baseFont.leading) + 2)
        #expect(codeParagraph.minimumLineHeight > ceil(codeFont.ascender - codeFont.descender + codeFont.leading))
    }

    @MainActor
    @Test func appKitLineNumberRulerUsesConfiguredGutterWidth() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 160))
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = MarkdownEditorConfiguration(
            textLayout: TextLayoutPolicy(showsLineNumbers: true, lineNumberGutterWidth: 64)
        )
        scrollView.documentView = textView

        let ruler = MarkdownLineNumberRulerView(scrollView: scrollView, textView: textView)
        ruler.apply(configuration: textView.configuration)

        #expect(ruler.ruleThickness == 64)
        #expect(!ruler.isOpaque)
    }

    @Test func appKitLineNumberRulerDrawEntriesDeduplicateWrappedFragmentsAndApplyScrollOffset() {
        let text = "first visual line\nsecond visual line" as NSString
        let entries = MarkdownLineNumberRulerView.drawEntries(
            for: [
                MarkdownLineFragment(
                    characterRange: NSRange(location: 0, length: 5),
                    usedRect: CGRect(x: 0, y: 120, width: 160, height: 18),
                    typographicBounds: CGRect(x: 0, y: 120, width: 160, height: 18)
                ),
                MarkdownLineFragment(
                    characterRange: NSRange(location: 6, length: 5),
                    usedRect: CGRect(x: 0, y: 140, width: 160, height: 18),
                    typographicBounds: CGRect(x: 0, y: 140, width: 160, height: 18)
                ),
                MarkdownLineFragment(
                    characterRange: NSRange(location: 18, length: 6),
                    usedRect: CGRect(x: 0, y: 168, width: 160, height: 18),
                    typographicBounds: CGRect(x: 0, y: 168, width: 160, height: 18)
                )
            ],
            text: text,
            textContainerOrigin: NSPoint(x: 0, y: 8),
            visibleOriginY: 100,
            ruleThickness: 52
        )

        #expect(entries.map(\.lineNumber) == [1, 2])
        #expect(entries[0].rect.minY == 29)
        #expect(entries[1].rect.minY == 77)
    }

    @Test func appKitLineNumberRulerDrawEntriesIncludesBlankSourceLines() {
        let text = "first\n\nthird" as NSString
        let entries = MarkdownLineNumberRulerView.drawEntries(
            for: [
                MarkdownLineFragment(
                    characterRange: NSRange(location: 0, length: 5),
                    usedRect: CGRect(x: 0, y: 10, width: 120, height: 18),
                    typographicBounds: CGRect(x: 0, y: 10, width: 120, height: 18)
                ),
                MarkdownLineFragment(
                    characterRange: NSRange(location: 7, length: 5),
                    usedRect: CGRect(x: 0, y: 50, width: 120, height: 18),
                    typographicBounds: CGRect(x: 0, y: 50, width: 120, height: 18)
                )
            ],
            text: text,
            visibleRange: NSRange(location: 0, length: text.length),
            textContainerOrigin: .zero,
            visibleOriginY: 0,
            ruleThickness: 52
        )

        #expect(entries.map(\.lineNumber) == [1, 2, 3])
        #expect(entries[1].rect.minY == 31)
    }

    @MainActor
    @Test func appKitPointerContentPointKeepsDocumentYAfterScroll() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 320, height: 900)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.string = (1...80)
            .map { String(format: "Line %03d", $0) }
            .joined(separator: "\n")

        window.contentView = scrollView
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)
        textView.recalcOverscroll(for: scrollView)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 240))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let expectedContentPoint = NSPoint(x: 80, y: 320)
        let windowPoint = textView.convert(expectedContentPoint, to: nil)
        let resolvedPoint = textView.pointerContentPoint(forWindowPoint: windowPoint)

        #expect(abs(resolvedPoint.x - expectedContentPoint.x) < 0.5)
        #expect(abs(resolvedPoint.y - expectedContentPoint.y) < 0.5)

        let original = NSPoint(x: 0, y: 240)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 120))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        textView.restorePointerStaticClickScrollPosition(
            to: original,
            startScreenLocation: NSEvent.mouseLocation
        )

        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitTypingViewportAnchorRestoresDelayedTopReset() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 320, height: 1_400)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.string = (1...120)
            .map { String(format: "Line %03d", $0) }
            .joined(separator: "\n")

        window.contentView = scrollView
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)
        textView.recalcOverscroll(for: scrollView)

        let original = NSPoint(x: 0, y: 520)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        textView.setSelectedRange(NSRange(location: 100, length: 0))

        textView.preserveTypingScrollDuringMutation(reason: "plainTypingFastPath") {}
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let restored = textView.restoreTypingViewportAnchorBoundsChangeIfNeeded(
            previousOrigin: original,
            currentOrigin: .zero,
            currentEvent: nil
        )

        #expect(restored)
        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitPointerHitTestingReturnsClickedLineAfterScroll() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString

        let targetRange = text.range(of: "Line 040")
        #expect(targetRange.location != NSNotFound)
        let line = try #require(bridge.lineFragments(for: targetRange).first)
        let point = CGPoint(x: line.usedRect.minX + 24, y: line.usedRect.midY)

        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, point.y - 80)))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        var fraction: CGFloat = 0
        let index = bridge.characterIndex(
            for: point,
            in: try #require(textView.textContainer),
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        #expect(index >= targetRange.location)
        #expect(index <= NSMaxRange(targetRange))
    }

    @MainActor
    @Test func appKitPointerStaticClickInsertionIndexUsesDocumentCoordinatesAfterScroll() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = scrollView

        let targetRange = text.range(of: "Line 040")
        #expect(targetRange.location != NSNotFound)
        let line = try #require(bridge.lineFragments(for: targetRange).first)
        let contentPoint = CGPoint(x: line.usedRect.minX + 32, y: line.usedRect.midY)

        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, contentPoint.y - 80)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        textView.ensurePointerHitTestingLayout()

        let viewPoint = NSPoint(
            x: contentPoint.x + textView.textContainerOrigin.x,
            y: contentPoint.y + textView.textContainerOrigin.y
        )
        let windowPoint = textView.convert(viewPoint, to: nil)
        let index = try #require(textView.pointerStaticClickInsertionIndex(forWindowPoint: windowPoint))

        #expect(index >= targetRange.location)
        #expect(index <= NSMaxRange(targetRange))
    }

    @MainActor
    @Test func appKitPlainWysiwygMouseDownUsesDirectSelection() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        defer {
            textView.directPointerSelectionSession = nil
            window.makeFirstResponder(nil)
            retainedDirectPointerTestWindows.append(window)
        }
        window.contentView = scrollView
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let targetRange = text.range(of: "Line 020")
        #expect(targetRange.location != NSNotFound)
        let line = try #require(bridge.lineFragments(for: targetRange).first)
        let viewPoint = NSPoint(
            x: line.usedRect.minX + textView.textContainerOrigin.x + 24,
            y: line.usedRect.midY + textView.textContainerOrigin.y
        )
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(viewPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let context = try #require(textView.makePointerTextHitContext(event: event))
        let outcome = textView.performDirectPointerSelectionIfEligible(
            event: event,
            context: context,
            sourcePasteCooldownMS: nil,
            clickScrollOrigin: nil,
            clickStartScreenLocation: nil
        )

        #expect(outcome == "directSelection")
        #expect(textView.lastPointerMouseDownPathDecision == .directSelection)
        #expect(textView.selectedRange().location >= targetRange.location)
        #expect(textView.selectedRange().location <= NSMaxRange(targetRange))
        #expect(textView.directPointerSelectionSession != nil)

        let mouseUp = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: event.locationInWindow,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 0
        ))
        textView.mouseUp(with: mouseUp)
        #expect(textView.directPointerSelectionSession == nil)
    }

    @MainActor
    @Test func appKitPlainWysiwygDirectDragExtendsSelection() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        defer {
            textView.directPointerSelectionSession = nil
            window.makeFirstResponder(nil)
            retainedDirectPointerTestWindows.append(window)
        }
        window.contentView = scrollView
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let startRange = text.range(of: "Line 010")
        let endRange = text.range(of: "Line 014")
        #expect(startRange.location != NSNotFound)
        #expect(endRange.location != NSNotFound)
        let startLine = try #require(bridge.lineFragments(for: startRange).first)
        let endLine = try #require(bridge.lineFragments(for: endRange).first)
        let startPoint = NSPoint(
            x: startLine.usedRect.minX + textView.textContainerOrigin.x + 24,
            y: startLine.usedRect.midY + textView.textContainerOrigin.y
        )
        let endPoint = NSPoint(
            x: endLine.usedRect.minX + textView.textContainerOrigin.x + 24,
            y: endLine.usedRect.midY + textView.textContainerOrigin.y
        )
        let mouseDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(startPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        let startContext = try #require(textView.makePointerTextHitContext(event: mouseDown))
        let startIndex = try #require(textView.pointerStaticClickInsertionIndex(in: startContext))
        textView.directPointerSelectionSession = NativeTextView.DirectPointerSelectionSession(
            anchorLocation: startIndex,
            startWindowPoint: mouseDown.locationInWindow,
            startScreenLocation: NSPoint(x: 0, y: 0),
            scrollOrigin: nil,
            lastSelection: NSRange(location: startIndex, length: 0)
        )
        let mouseDragged = try #require(NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: textView.convert(endPoint, to: nil),
            modifierFlags: [],
            timestamp: 0.01,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))

        textView.mouseDragged(with: mouseDragged)

        #expect(textView.lastPointerMouseDownPathDecision == .directDragSelection)
        #expect(textView.selectedRange().length > 0)
        #expect(textView.selectedRange().location >= startRange.location)
        #expect(NSMaxRange(textView.selectedRange()) <= NSMaxRange(endRange) + 2)

        let mouseUp = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: mouseDragged.locationInWindow,
            modifierFlags: [],
            timestamp: 0.02,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0
        ))
        textView.mouseUp(with: mouseUp)
        #expect(textView.directPointerSelectionSession == nil)
    }

    @MainActor
    @Test func appKitPlainWysiwygMarkedTextFallsBackFromDirectSelection() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        defer {
            textView.directPointerSelectionSession = nil
            window.makeFirstResponder(nil)
            retainedDirectPointerTestWindows.append(window)
        }
        window.contentView = scrollView
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.installSyntheticMarkedTextRange(NSRange(location: 0, length: 1))
        defer { textView.clearSyntheticMarkedTextRange() }

        let targetRange = text.range(of: "Line 020")
        #expect(targetRange.location != NSNotFound)
        let line = try #require(bridge.lineFragments(for: targetRange).first)
        let viewPoint = NSPoint(
            x: line.usedRect.minX + textView.textContainerOrigin.x + 24,
            y: line.usedRect.midY + textView.textContainerOrigin.y
        )
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(viewPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        let context = try #require(textView.makePointerTextHitContext(event: event))

        let fallbackReason = textView.directPointerSelectionFallbackReason(
            event: event,
            context: context,
            sourcePasteCooldownMS: nil
        )

        #expect(fallbackReason == "hasMarkedText")
    }

    @MainActor
    @Test func appKitSourceBlockTrailingBlankDetectionUsesVisibleContentBottom() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let fullRange = NSRange(location: 0, length: text.length)
        let fragments = bridge.lineFragments(for: fullRange)
        let contentBottom = try #require(fragments.map(\.usedRect.maxY).max())

        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, contentBottom - 120)))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let visibleBottom = contentBottom
            + textView.textContainerOrigin.y
            - scrollView.contentView.bounds.origin.y
        let trailingInfo = textView.sourceBlockTrailingBlankInfo(
            visualPoint: CGPoint(x: 120, y: visibleBottom + 40),
            displayLength: text.length,
            bridge: bridge
        )
        let contentInfo = textView.sourceBlockTrailingBlankInfo(
            visualPoint: CGPoint(x: 120, y: visibleBottom - 2),
            displayLength: text.length,
            bridge: bridge
        )

        #expect(trailingInfo.isTrailingBlank)
        #expect(!contentInfo.isTrailingBlank)
        #expect(abs((trailingInfo.contentBottomY ?? 0) - visibleBottom) < 0.5)
    }

    @MainActor
    @Test func appKitTrailingBlankClickIsConsumedWithoutMovingSelection() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = scrollView
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let selectedRange = text.range(of: "Line 040")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: selectedRange.location, length: 0))

        let fullRange = NSRange(location: 0, length: text.length)
        let fragments = bridge.lineFragments(for: fullRange)
        let contentBottom = try #require(fragments.map(\.usedRect.maxY).max())
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, contentBottom - 120)))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let visibleBottom = contentBottom
            + textView.textContainerOrigin.y
            - scrollView.contentView.bounds.origin.y
        let trailingVisualPoint = NSPoint(x: 120, y: visibleBottom + 40)
        let trailingLocalPoint = NSPoint(
            x: trailingVisualPoint.x,
            y: trailingVisualPoint.y + scrollView.contentView.bounds.origin.y
        )
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(trailingLocalPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let consumed = textView.consumeWYSIWYGTrailingBlankClickIfHit(event: event)

        #expect(consumed)
        #expect(textView.selectedRange().location == selectedRange.location)
        #expect(textView.selectedRange().length == 0)
    }

    @MainActor
    @Test func appKitInvisibleWysiwygTextClickIsConsumedWithoutMovingSelection() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = scrollView
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let selectedRange = text.range(of: "Line 010")
        let hiddenRange = text.range(of: "Line 040")
        #expect(selectedRange.location != NSNotFound)
        #expect(hiddenRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: selectedRange.location, length: 0))
        let line = try #require(bridge.lineFragments(for: hiddenRange).first)
        let contentPoint = CGPoint(x: line.usedRect.minX + 10, y: line.usedRect.midY)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, contentPoint.y - 80)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let viewPoint = NSPoint(
            x: contentPoint.x + textView.textContainerOrigin.x,
            y: contentPoint.y + textView.textContainerOrigin.y
        )
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(viewPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        // The click consumer works on the glyph under the point (not on the
        // nearest insertion point) and then moves the caret to the closest visible
        // location next to the hidden glyph.
        let eventIndex = try #require(bridge.characterIndex(at: contentPoint))
        textView.textStorage?.addAttributes(
            [
                .foregroundColor: NSColor.clear,
                .font: NSFont.systemFont(ofSize: 0.1)
            ],
            range: NSRange(location: min(eventIndex, text.length - 1), length: 1)
        )
        let hiddenIndex = textView.invisibleWYSIWYGTextIndex(
            near: eventIndex,
            textStorageLength: text.length
        )
        let consumed = textView.consumeWYSIWYGInvisibleTextClickIfHit(event: event)

        #expect(hiddenIndex == eventIndex)
        #expect(consumed)
        #expect(textView.selectedRange().length == 0)
        #expect(abs(textView.selectedRange().location - eventIndex) <= 1)
    }

    @MainActor
    @Test func appKitPointerMutationPreservesScrollPosition() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let original = NSPoint(x: 0, y: 120)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        textView.isHandlingPointerMouseDown = true
        defer { textView.isHandlingPointerMouseDown = false }
        textView.preservePointerScrollDuringMutation(reason: "unit-test") {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: 40))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitPointerMutationPreservesAnchorVisualPositionAfterRestyle() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text as NSString
        let anchorRange = text.range(of: "Line 050")
        try #require(anchorRange.location != NSNotFound)

        let anchorRect = try #require(textView.viewRect(forCharacterRange: anchorRange, using: bridge))
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, anchorRect.minY - 80)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        textView.ensureVisibleLayout()
        let beforeRect = try #require(textView.viewRect(forCharacterRange: anchorRange, using: bridge))

        textView.isHandlingPointerMouseDown = true
        defer { textView.isHandlingPointerMouseDown = false }
        textView.preservePointerScrollDuringMutation(
            reason: "unit-test-anchor",
            anchorBeforeRange: anchorRange,
            anchorAfterRange: { anchorRange },
            maxAnchorDelta: 2_400
        ) {
            let enlargedRange = NSRange(location: 0, length: anchorRange.location)
            textView.textStorage?.addAttribute(
                .font,
                value: NSFont.systemFont(ofSize: 24),
                range: enlargedRange
            )
            if let textLayoutManager = textView.textLayoutManager {
                textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            }
            textView.layoutSubtreeIfNeeded()
        }

        let afterRect = try #require(textView.viewRect(forCharacterRange: anchorRange, using: bridge))
        #expect(abs(afterRect.minY - beforeRect.minY) < 2)
    }

    @MainActor
    @Test func appKitPointerScrollLockOverridesClampDuringClickMutation() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let original = NSPoint(x: 0, y: 120)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        textView.isHandlingPointerMouseDown = true
        defer { textView.isHandlingPointerMouseDown = false }
        textView.preservePointerScrollDuringMutation(reason: "unit-test") {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: 40))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            scrollView.clampToInsets()
        }

        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitTypingRevealSuppressionKeepsScrollPosition() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let text = fixture.text as NSString
        let original = NSPoint(x: 0, y: 120)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let selectedRange = text.range(of: "Line 001")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: selectedRange.location, length: 0))
        textView.suppressTypingRevealUntil = Date().addingTimeInterval(1)
        textView.typingRevealScrollOrigin = original

        let didReveal = textView.revealSelectionInVisibleRect(
            policy: .minimal(edgePaddingLines: 3),
            reason: "typing"
        )

        #expect(!didReveal)
        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitKeyboardDistantSelectionScrollLockRestoresOrigin() async throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView

        let original = NSPoint(x: 0, y: 900)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.preserveKeyboardScrollIfSelectionIsDistant(
            reason: "unit-test",
            selection: NSRange(location: 0, length: 0),
            duration: 0.18
        )
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 120))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        try await Task.sleep(for: .milliseconds(80))

        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitWysiwygStorageEditReassertRevealSuppressionKeepsScrollPosition() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let text = fixture.text as NSString
        let original = NSPoint(x: 0, y: 120)
        scrollView.contentView.scroll(to: original)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let selectedRange = text.range(of: "Line 001")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: selectedRange.location, length: 0))
        textView.suppressTypingRevealUntil = Date().addingTimeInterval(1)
        textView.typingRevealScrollOrigin = original

        let didReveal = textView.revealSelectionInVisibleRect(
            policy: .minimal(edgePaddingLines: 3),
            reason: "wysiwygStorageEdit-reassertSelection"
        )

        #expect(!didReveal)
        #expect(abs(scrollView.contentView.bounds.origin.y - original.y) < 0.5)
    }

    @MainActor
    @Test func appKitNoWrapPolicyPreservesWideManagedWidth() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 160))
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 20_000, height: 40))
        textView.configuration = MarkdownEditorConfiguration(textLayout: .noWrap)
        scrollView.documentView = textView
        textView.setFrameSize(NSSize(width: 20_000, height: 40))

        textView.syncManagedWidth(to: scrollView)

        #expect(textView.frame.width > scrollView.contentView.bounds.width * 10)
    }

    @MainActor
    @Test func appKitNativeTextViewUsesCompletionProvider() throws {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = "alp"
        textView.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(completions: FixedCompletionProvider(values: ["alpha", "alpine"]))
        )

        var selectedIndex = -1
        let completions = try #require(textView.completions(
            forPartialWordRange: NSRange(location: 0, length: 3),
            indexOfSelectedItem: &selectedIndex
        ))

        #expect(completions == ["alpha", "alpine"])
        #expect(selectedIndex == 0)
    }

    @MainActor
    @Test func appKitNativeTextViewUsesEmojiCompletionProvider() throws {
        let resolver = StaticEmojiShortcodeResolver(mapping: ["smile": "\u{1F604}"])
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = ":smi"
        textView.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(
                completions: EmojiMarkdownCompletionProvider(resolver: resolver),
                emoji: resolver
            )
        )

        var selectedIndex = -1
        let completions = try #require(textView.completions(
            forPartialWordRange: NSRange(location: 1, length: 3),
            indexOfSelectedItem: &selectedIndex
        ))

        #expect(completions == [":smile:"])
        #expect(selectedIndex == 0)
    }

    @MainActor
    @Test func appKitNativeTextViewInsertsFileDropSnippetAtProposedRange() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = "Alpha Omega"

        let inserted = textView.insertFileDropSnippet("[Doc](Doc.md)", at: NSRange(location: 6, length: 0))

        #expect(inserted)
        #expect(textView.string == "Alpha [Doc](Doc.md)Omega")
        #expect(textView.selectedRange().location == ("Alpha [Doc](Doc.md)" as NSString).length)
    }

    @MainActor
    @Test func appKitNativeTextViewFileDropSnippetReplacesSelectedRange() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.configuration.editingMode = .wysiwyg
        textView.string = "Before middle after"

        let inserted = textView.insertFileDropSnippet("![Image](image.png)", at: NSRange(location: 7, length: 6))

        #expect(inserted)
        #expect(textView.string == "Before ![Image](image.png) after")
    }

    @MainActor
    @Test func appKitCoordinatorDisplaysResolvedEmoji() throws {
        var storageText = "Hello :smile:"
        var isWikiLinkActive = true
        let resolver = StaticEmojiShortcodeResolver(mapping: ["smile": "\u{1F604}"])
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(emoji: resolver),
            editingMode: .wysiwyg
        )

        let state = coordinator.makeDisplayState(fromStorageText: storageText)

        #expect(state.display == "Hello \u{1F604}")
    }

    @MainActor
    @Test func appKitWikiLinkClickResolvesStoredIDAndCallsHandler() async throws {
        var storageText = ""
        var isWikiLinkActive = true
        var openedTarget: String?
        var inlineSelectionCleared = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: { state in
                inlineSelectionCleared = state == nil
            }
        )
        let textView = TrackingTextView()
        textView.string = "Node"
        textView.textStorage?.addAttributes(
            [.wikiLinkID: "node-id", .link: "Node"],
            range: NSRange(location: 0, length: 4)
        )

        let handled = coordinator.textView(textView, clickedOnLink: "Node", at: 1)
        try await Task.sleep(for: .milliseconds(50))

        #expect(handled)
        #expect(!isWikiLinkActive)
        #expect(inlineSelectionCleared)
        #expect(openedTarget == "node-id")
        #expect(textView.scrolledRange == NSRange(location: 0, length: 4))
        #expect(textView.selectedRange() == NSRange(location: 4, length: 0))
    }

    @MainActor
    @Test func appKitInternalHeadingLinkClickCallsNavigationHandler() async throws {
        let storageText = """
        # Details

        [Go](#details)
        """
        var bindingText = storageText
        var isWikiLinkActive = true
        var openedTarget: String?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { bindingText }, set: { bindingText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = storageText
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .source)
        let url = try #require(MarkdownInternalLinkTarget.url(for: "#details"))

        let handled = coordinator.textView(textView, clickedOnLink: url, at: (storageText as NSString).range(of: "Go").location)
        try await Task.sleep(for: .milliseconds(50))

        #expect(handled)
        #expect(isWikiLinkActive)
        #expect(openedTarget == "#details")
    }

    @Test func appKitTocRenderUsesOutlineData() throws {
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
    @Test func appKitNativeTextViewCorrectsStaleManagedWidthToViewport() {
        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 40, height: 24))
        textView.string = "A long enough line to need the editor viewport width for stable wrapping."
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        let viewportWidth = scrollView.contentView.bounds.width
        textView.setFrameSize(NSSize(width: 40, height: textView.frame.height))

        #expect(viewportWidth > 0)
        #expect(abs(textView.frame.width - viewportWidth) <= 0.5)

        textView.syncManagedWidth(to: scrollView)

        #expect(abs(textView.frame.width - viewportWidth) <= 0.5)
    }

    @MainActor
    @Test func appKitNativeTextViewWrapsInsideHorizontalTextInsets() {
        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 40, height: 24))
        textView.configuration = MarkdownEditorConfiguration(textInsets: TextInsets(horizontal: 24, vertical: 12))
        textView.textContainerInset = NSSize(width: 24, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        scrollView.documentView = textView

        let viewportWidth = scrollView.contentView.bounds.width
        textView.syncManagedWidth(to: scrollView)

        #expect(abs(textView.frame.width - viewportWidth) <= 0.5)
        #expect(abs((textView.textContainer?.size.width ?? 0) - (viewportWidth - 48)) <= 0.5)
    }

    @MainActor
    @Test func appKitNativeTextViewKeepsWrapFramePinnedToViewportAfterWideSizeProposal() {
        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.setFrameSize(NSSize(width: 320, height: 24))
        textView.configuration = MarkdownEditorConfiguration(textInsets: TextInsets(horizontal: 24, vertical: 12))
        textView.textContainerInset = NSSize(width: 24, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        scrollView.documentView = textView

        let viewportWidth = scrollView.contentView.bounds.width
        textView.syncManagedWidth(to: scrollView)
        textView.setFrameSize(NSSize(width: viewportWidth * 4, height: textView.frame.height))

        #expect(abs(textView.frame.width - viewportWidth) <= 0.5)
        #expect(abs((textView.textContainer?.size.width ?? 0) - (viewportWidth - 48)) <= 0.5)
    }

    @MainActor
    @Test func appKitNativeTextViewWrapsInsideVisibleDocumentWidthWithLineNumberGutter() throws {
        let gutterWidth: CGFloat = 52
        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let configuration = MarkdownEditorConfiguration(
            textInsets: TextInsets(horizontal: 24, vertical: 12),
            textLayout: TextLayoutPolicy(showsLineNumbers: true, lineNumberGutterWidth: gutterWidth)
        )
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.setFrameSize(NSSize(width: 320, height: 24))
        textView.configuration = configuration
        textView.textContainerInset = NSSize(width: 24, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        scrollView.documentView = textView

        let ruler = MarkdownLineNumberRulerView(scrollView: scrollView, textView: textView)
        ruler.apply(configuration: configuration)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        scrollView.tile()

        let rawClipWidth = scrollView.contentView.bounds.width
        let expectedEditorWidth = rawClipWidth
        let expectedTextContainerWidth = rawClipWidth - gutterWidth - 48
        textView.syncManagedWidth(to: scrollView)

        #expect(abs(rawClipWidth - 320) <= 0.5)
        #expect(abs(textView.frame.width - expectedEditorWidth) <= 0.5)
        #expect(abs((textView.textContainer?.size.width ?? 0) - expectedTextContainerWidth) <= 0.5)
        #expect(abs(textView.textContainerOrigin.x - (gutterWidth + 24)) <= 0.5)

        let text = String(repeating: "a b c d e f g h ", count: 20)
        textView.textStorage?.setAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 14)]
        ))
        let layoutManager = try #require(textView.textLayoutManager)
        layoutManager.ensureLayout(for: layoutManager.documentRange)

        var maxLineRight: CGFloat = 0
        layoutManager.enumerateTextLayoutFragments(
            from: layoutManager.documentRange.location,
            options: [.ensuresLayout]
        ) { fragment in
            for lineFragment in fragment.textLineFragments {
                let lineRight = textView.textContainerOrigin.x
                    + fragment.layoutFragmentFrame.minX
                    + lineFragment.typographicBounds.maxX
                maxLineRight = max(maxLineRight, lineRight)
            }
            return true
        }

        #expect(maxLineRight <= rawClipWidth - 24 + 0.5)
    }

    @MainActor
    @Test func appKitNativeTextViewClampsInvalidInputMethodRanges() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = "abcdef"
        textView.setSelectedRange(NSRange(location: 3, length: 0))

        var actualRange = NSRange(location: NSNotFound, length: 0)
        let substring = textView.attributedSubstring(
            forProposedRange: NSRange(location: 2, length: -3),
            actualRange: &actualRange
        )

        #expect(substring?.string == "")
        #expect(actualRange == NSRange(location: 2, length: 0))

        textView.insertText("X", replacementRange: NSRange(location: 2, length: -3))
        #expect(textView.string == "abXcdef")

        textView.setMarkedText(
            "Y",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 4, length: -2)
        )
        #expect((textView.string as NSString).length >= 7)
    }

    @MainActor
    @Test func appKitNativeTextViewCentersSelectionAfterInput() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text

        let selectedText = "Line 070"
        let selectedRange = (text as NSString).range(of: selectedText)
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(selectedRange), length: 0))

        #expect(textView.centerSelectionInVisibleRect(reason: "unit-test"))
        guard let viewportRect = textView.viewRect(forCharacterRange: selectedRange, using: bridge) else {
            Issue.record("Could not resolve centered text viewport rect")
            return
        }

        let viewportMidY = scrollView.contentView.bounds.height / 2
        #expect(abs(viewportRect.midY - viewportMidY) < 35)
    }

    @MainActor
    @Test func appKitNativeTextViewMinimalRevealDoesNotScrollVisibleCaret() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let text = fixture.text

        let selectedRange = (text as NSString).range(of: "Line 040")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(selectedRange), length: 0))
        #expect(textView.centerSelectionInVisibleRect(reason: "unit-test-center-first"))
        let centeredY = scrollView.contentView.bounds.origin.y

        let didScroll = textView.revealSelectionInVisibleRect(
            policy: .minimal(edgePaddingLines: 3),
            reason: "unit-test-minimal-visible"
        )

        #expect(!didScroll)
        #expect(abs(scrollView.contentView.bounds.origin.y - centeredY) < 0.5)
    }

    @MainActor
    @Test func appKitNativeTextViewMinimalTypingRevealSkipsVisibleCaretWorkItem() throws {
        let fixture = try makeCaretRevealFixture()
        let textView = fixture.textView
        let text = fixture.text

        let selectedRange = (text as NSString).range(of: "Line 040")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(selectedRange), length: 0))
        #expect(textView.centerSelectionInVisibleRect(reason: "unit-test-center-first"))

        let generationBefore = textView.pendingCaretRevealGeneration
        textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange")

        #expect(textView.pendingCaretRevealWorkItem == nil)
        #expect(textView.pendingCaretRevealGeneration == generationBefore)

        textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "unit-test-minimal-visible")
        #expect(textView.pendingCaretRevealWorkItem != nil)
        textView.pendingCaretRevealWorkItem?.cancel()
        textView.pendingCaretRevealWorkItem = nil
    }

    @MainActor
    @Test func appKitNativeTextViewMinimalRevealUsesEdgeBandInsteadOfCentering() throws {
        let fixture = try makeCaretRevealFixture()
        let scrollView = fixture.scrollView
        let textView = fixture.textView
        let bridge = fixture.bridge
        let text = fixture.text

        let selectedRange = (text as NSString).range(of: "Line 020")
        #expect(selectedRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(selectedRange), length: 0))

        #expect(textView.revealSelectionInVisibleRect(
            policy: .minimal(edgePaddingLines: 3),
            reason: "unit-test-minimal-edge"
        ))
        guard let viewportRect = textView.viewRect(forCharacterRange: selectedRange, using: bridge) else {
            Issue.record("Could not resolve minimally revealed text viewport rect")
            return
        }

        let viewportHeight = scrollView.contentView.bounds.height
        let viewportMidY = viewportHeight / 2
        #expect(viewportRect.minY >= 0)
        #expect(viewportRect.maxY <= viewportHeight)
        #expect(viewportRect.midY > viewportMidY + 20)
    }

    @MainActor
    @Test func appKitExternalLinkClickUsesDefaultHandling() {
        var storageText = ""
        var isWikiLinkActive = true
        var openedTarget: String?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = "Example"

        let handled = coordinator.textView(
            textView,
            clickedOnLink: URL(string: "https://example.com")!,
            at: 1
        )

        #expect(!handled)
        #expect(isWikiLinkActive)
        #expect(openedTarget == nil)
    }

    @MainActor
    @Test func appKitLocalMarkdownLinkClickCallsHostHandler() async throws {
        var storageText = ""
        var isWikiLinkActive = true
        var openedTarget: String?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = "Missing"

        let handled = coordinator.textView(
            textView,
            clickedOnLink: URL(string: "notes/Missing%20Note.md")!,
            at: 1
        )
        try await Task.sleep(for: .milliseconds(50))

        #expect(handled)
        #expect(isWikiLinkActive)
        #expect(openedTarget == "notes/Missing Note.md")
    }

    @MainActor
    @Test func appKitRelativeMarkdownLinkInDocumentReachesHostHandler() async throws {
        // The URL is the one the editor styles the link with, not a hand-written one.
        let state = MarkdownDisplayService.makeDisplayState(from: "[Missing](<notes/Missing Note.md>)", mode: .wysiwyg)
        let plans = MarkdownStylePlanner.makePlan(
            displayState: state,
            configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)
        )
        let destinations = plans.flatMap { plan in
            plan.styles.compactMap { style in
                if case .link(let url) = style { return url }
                return nil
            }
        }
        let link = try #require(destinations.first)

        var storageText = ""
        var openedTarget: String?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { false }, set: { _ in }),
            onLinkClick: { openedTarget = $0 },
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = "Missing"

        #expect(coordinator.textView(textView, clickedOnLink: link, at: 1))
        try await Task.sleep(for: .milliseconds(50))

        #expect(openedTarget == "notes/Missing Note.md")
    }

    @MainActor
    @Test func appKitContextMenuAddsTableEditingActions() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Cut", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Font", action: nil, keyEquivalent: ""))
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let customMenu = try #require(coordinator.textView(textView, menu: menu, for: event, at: 0))
        let formatMenu = try #require(customMenu.items.first { $0.title == "Format" }?.submenu)
        let formatActions = formatMenu.items.map(\.title)
        let headingMenu = try #require(customMenu.items.first { $0.title == "Heading" }?.submenu)
        let headingActions = headingMenu.items.map(\.title)
        let tableMenu = try #require(customMenu.items.first { $0.title == "Table" }?.submenu)
        let tableActions = tableMenu.items.map(\.title)
        let listMenu = try #require(customMenu.items.first { $0.title == "Lists" }?.submenu)
        let listActions = listMenu.items.map(\.title)

        #expect(formatActions.contains("Inline Code"))
        #expect(formatActions.contains("Code Block"))
        #expect(formatActions.contains("Link"))
        #expect(formatActions.contains("Remove Link"))
        #expect(formatActions.contains("Wiki Link"))
        #expect(formatActions.contains("Remove Wiki Link"))
        #expect(headingActions.contains("Body"))
        #expect(listActions.contains("Task List"))
        #expect(listActions.contains("Toggle Task"))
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
        #expect(tableActions.contains("Alignment"))
    }

    @MainActor
    @Test func appKitInsertTableMenuCommandCreatesTable() {
        var storageText = "Intro"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )

        let textView = NSTextView()
        textView.string = storageText
        textView.setSelectedRange(NSRange(location: (storageText as NSString).length, length: 0))
        coordinator.textView = textView

        coordinator.didMarkdownInsertTable(nil)

        #expect(textView.string.hasPrefix("Intro\n| Column 1 | Column 2 | Column 3 |"))
        #expect(textView.string.contains("\n| --- | --- | --- |"))
        #expect((textView.string as NSString).substring(with: textView.selectedRange()) == "Column 1")
    }

    @MainActor
    @Test func appKitTableMenuCommandAppliesWysiwygStorageEdit() throws {
        var storageText = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "A"))
        coordinator.textView = textView

        coordinator.didMarkdownInsertTableRowBelow(nil)

        #expect(storageText.contains("|  |  |"))
        #expect(textView.string == MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg).display)
        #expect(textView.selectedRange().length == 0)
    }

    @MainActor
    @Test func appKitTaskCheckboxToggleUsesCoreEditInWysiwyg() throws {
        var storageText = "- [ ] todo"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: MarkdownDisplayService.uncheckedTaskCharacter))
        coordinator.textView = textView

        #expect(coordinator.applyTaskCheckboxToggle(displayRange: textView.selectedRange(), in: textView))
        #expect(storageText == "- [x] todo")
        #expect(textView.string == storageText)
    }

    @MainActor
    @Test func appKitListEditNotificationAppliesCommandInWysiwyg() throws {
        var storageText = "todo"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "todo"))
        coordinator.textView = textView

        coordinator.handleListNotification(Notification(
            name: Notification.Name("list.edit"),
            object: nil,
            userInfo: [
                MarkdownListEditCommand.notificationUserInfoKey: MarkdownListEditCommand.task.rawValue
            ]
        ))

        #expect(storageText == "- [ ] todo")
        #expect(textView.string == storageText)
    }

    @MainActor
    @Test func appKitHeadingNotificationAppliesBodyCommandInWysiwyg() throws {
        var storageText = "## Title"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Title"))
        coordinator.textView = textView

        coordinator.handleHeadingNotification(Notification(
            name: Notification.Name("heading.edit"),
            object: nil,
            userInfo: [
                MarkdownHeadingEditCommand.notificationUserInfoKey: MarkdownHeadingEditCommand.bodyRawValue
            ]
        ))

        #expect(storageText == "Title")
        #expect(textView.string == "Title")
    }

    @MainActor
    @Test func appKitInlineCodeNotificationAppliesCommandInWysiwyg() throws {
        var storageText = "code"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "code"))
        coordinator.textView = textView

        coordinator.handleInlineCodeNotification(Notification(name: Notification.Name("inline-code.edit")))

        #expect(storageText == "`code`")
        #expect(textView.string == storageText)
    }

    @MainActor
    @Test func appKitCodeBlockNotificationAppliesCommandInWysiwyg() throws {
        var storageText = "let value = 1"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "let value = 1"))
        coordinator.textView = textView

        coordinator.handleCodeBlockNotification(Notification(
            name: Notification.Name("code-block.edit"),
            object: nil,
            userInfo: [
                MarkdownCodeBlockEditCommand.languageUserInfoKey: "swift"
            ]
        ))

        #expect(storageText == "```swift\nlet value = 1\n```")
        #expect(textView.string == storageText)
    }

    @MainActor
    @Test func appKitLinkNotificationAppliesCommandInWysiwyg() throws {
        var storageText = "OpenAI"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "OpenAI"))
        coordinator.textView = textView

        coordinator.handleLinkNotification(Notification(
            name: Notification.Name("link.edit"),
            object: nil,
            userInfo: [
                MarkdownLinkEditCommand.urlUserInfoKey: "https://openai.com"
            ]
        ))

        #expect(storageText == "[OpenAI](https://openai.com)")
        #expect(textView.string == storageText)

        coordinator.handleLinkNotification(Notification(
            name: Notification.Name("link.edit"),
            object: nil,
            userInfo: [
                MarkdownLinkEditCommand.notificationUserInfoKey: MarkdownLinkEditCommand.removeRawValue
            ]
        ))

        #expect(storageText == "OpenAI")
        #expect(textView.string == "OpenAI")
    }

    @MainActor
    @Test func appKitWikiLinkNotificationAppliesCommandInWysiwyg() throws {
        var storageText = "Node"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Node"))
        coordinator.textView = textView

        coordinator.handleWikiLinkNotification(Notification(
            name: Notification.Name("wiki-link.edit"),
            object: nil,
            userInfo: [
                MarkdownWikiLinkEditCommand.idUserInfoKey: "node-id"
            ]
        ))

        // The text after `|` is an alias, so an id sent with the command is not stored.
        #expect(storageText == "[[Node]]")
        #expect(textView.string == "[[Node]]")

        coordinator.handleWikiLinkNotification(Notification(
            name: Notification.Name("wiki-link.edit"),
            object: nil,
            userInfo: [
                MarkdownWikiLinkEditCommand.notificationUserInfoKey: MarkdownWikiLinkEditCommand.removeRawValue
            ]
        ))

        #expect(storageText == "Node")
        #expect(textView.string == "Node")
    }

    @MainActor
    @Test func appKitSourceTypingExpandsCoreTemplates() throws {
        var storageText = "/mermaid"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = storageText
        textView.setSelectedRange(NSRange(location: (storageText as NSString).length, length: 0))
        coordinator.textView = textView

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "\t"
        )

        #expect(!shouldProceed)
        #expect(textView.string.contains("```mermaid"))
        #expect(textView.string.contains("graph LR"))
        #expect(textView.selectedRange().length == ("Start" as NSString).length)
    }

    @MainActor
    @Test func appKitSourceTypingInsideRawWikiLinkPreservesIdentifier() throws {
        var storageText = "Open [[Old|node-id]] today"
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .source)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        coordinator.textView = textView

        let oldRange = (textView.string as NSString).range(of: "Old")
        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: oldRange,
            replacementString: "New"
        )

        #expect(!shouldProceed)
        #expect(storageText == "Open [[New|node-id]] today")
        #expect(textView.string == storageText)
    }

    @MainActor
    @Test(arguments: [MarkdownEditingMode.wysiwyg, .source])
    func appKitMarkedTextCommitsOnceAgainstOriginalSelection(mode: MarkdownEditingMode) throws {
        let automatic = NSRange(location: NSNotFound, length: 0)
        for old in ["", "old", "1234567"] {
            let prefix = "**Title**\n\nA"
            let original = prefix + old + "TAILMORE"
            var source = original
            var writes: [String] = []
            let binding = Binding(get: { source }, set: { source = $0; writes.append($0) })
            let (view, coordinator, window) = try makeInputMethodEditor(
                text: binding, mode: mode, selection: NSRange(location: prefix.utf16.count, length: old.utf16.count)
            )
            defer { window.close() }
            let selection = view.selectedRange()
            for marked in ["z", "zh", "zhong"] {
                view.setMarkedText(marked, selectedRange: NSRange(location: marked.utf16.count, length: 0),
                                   replacementRange: automatic)
                #expect(view.hasMarkedText())
                #expect(coordinator.editorSession.state.composition?.replacementSelection.displayRange == selection)
                #expect(coordinator.editorSession.state.sourceText == original)
                #expect(writes.isEmpty)
            }
            view.insertText("中", replacementRange: old.isEmpty ? automatic : view.markedRange())
            let expected = prefix + "中TAILMORE"
            #expect(writes == [expected])
            #expect(source == expected)
            #expect(view.string.hasSuffix("A中TAILMORE"))
            #expect(view.selectedRange() == NSRange(location: selection.location + 1, length: 0))
            #expect(!view.hasMarkedText())
            #expect(coordinator.editorSession.state.composition == nil)
            #expect(coordinator.editorSession.history.count == 1)
            #expect(coordinator.performCoreUndo(in: view))
            #expect(source == original)
            #expect(!coordinator.editorSession.canUndo)
            #expect(coordinator.performCoreRedo(in: view))
            #expect(source == expected)
        }
    }

    @MainActor
    @Test(arguments: [MarkdownEditingMode.wysiwyg, .source])
    func appKitMarkedTextEndsBeforeNextComposition(mode: MarkdownEditingMode) throws {
        let automatic = NSRange(location: NSNotFound, length: 0)
        for action in ["unmark", "clear", "emptyCommit", "commit"] {
            let original = "**Title**\n\nAtail"
            var source = original
            let (view, coordinator, window) = try makeInputMethodEditor(
                text: Binding(get: { source }, set: { source = $0 }), mode: mode,
                selection: NSRange(location: (source as NSString).range(of: "tail").location, length: 0)
            )
            defer { window.close() }
            view.setMarkedText("abc", selectedRange: NSRange(location: 3, length: 0), replacementRange: automatic)
            let first: String
            switch action {
            case "unmark":
                view.unmarkText()
                first = "abc"
            case "clear":
                view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: automatic)
                first = ""
            case "emptyCommit":
                view.insertText("", replacementRange: automatic)
                first = ""
            default:
                view.insertText("中", replacementRange: automatic)
                first = "中"
            }
            #expect(!view.hasMarkedText(), "\(action)")
            #expect(view.markedTextOriginalDisplayRange == nil, "\(action)")
            #expect(coordinator.editorSession.state.composition == nil, "\(action)")
            #expect(source == "**Title**\n\nA\(first)tail", "\(action)")
            #expect(view.string.hasSuffix("A\(first)tail"), "\(action)")
            #expect(coordinator.editorSession.history.count == (first.isEmpty ? 0 : 1), "\(action)")
            view.setMarkedText("wen", selectedRange: NSRange(location: 3, length: 0), replacementRange: automatic)
            view.insertText("文", replacementRange: automatic)
            #expect(source == "**Title**\n\nA\(first)文tail", "\(action)")
            #expect(view.string.hasSuffix("A\(first)文tail"), "\(action)")
        }
    }

    @MainActor
    @Test(arguments: [MarkdownEditingMode.wysiwyg, .source])
    func appKitMarkedTextCancelRestoresSelectionAtEnd(mode: MarkdownEditingMode) throws {
        let original = "**Title**\n\n## Select me"
        let selection = (original as NSString).range(of: "Select me")
        var source = original
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: mode, selection: selection
        )
        defer { window.close() }
        let originalDisplay = view.string
        let originalSelection = view.selectedRange()
        coordinator.restyleTextView(view, paragraphCandidates: [
            (originalDisplay as NSString).paragraphRange(for: originalSelection)
        ])
        func selectionFont() -> NSFont? {
            view.textStorage?.attribute(.font, at: originalSelection.location, effectiveRange: nil) as? NSFont
        }
        let originalFont = try #require(selectionFont())
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("z", selectedRange: NSRange(location: 1, length: 0), replacementRange: automatic)
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: automatic)
        #expect(view.string == originalDisplay)
        #expect(view.selectedRange() == originalSelection)
        #expect(selectionFont() == originalFont)
        #expect(source == original)
        #expect(coordinator.editorSession.state.selection.storageRange == selection)
        #expect(coordinator.editorSession.state.composition == nil)
        #expect(!coordinator.editorSession.canUndo)
    }

    @MainActor
    @Test func appKitMarkedTextAfterPlainTypingPreservesBothEdits() throws {
        var source = "**Title**\n\nA long tail"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: (source as NSString).range(of: "long").location, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        for letter in "abcde" {
            view.insertText(String(letter), replacementRange: automatic)
        }
        #expect(coordinator.pendingPlainTypingBatch != nil)
        let typed = "**Title**\n\nA abcdelong tail"
        #expect(source == typed)
        view.setMarkedText("zhongwen", selectedRange: NSRange(location: 8, length: 0), replacementRange: automatic)
        #expect(coordinator.pendingPlainTypingBatch == nil)
        #expect(coordinator.editorSession.state.sourceText == typed)
        view.insertText("中文", replacementRange: automatic)
        #expect(source == "**Title**\n\nA abcde中文long tail")
        #expect(view.string.hasSuffix("A abcde中文long tail"))
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == typed)
    }

    @MainActor
    @Test func appKitMarkedTextCommitRespectsImmediateCaretMove() async throws {
        var source = "ABCD"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 4, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: automatic)
        view.insertText("你", replacementRange: automatic)
        #expect(coordinator.editorSession.state.sourceText == "ABCD你")
        let moved = NSRange(location: 1, length: 0)
        view.setSelectedRange(moved)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(view.selectedRange() == moved)
        view.insertText("X", replacementRange: automatic)
        #expect(source == "AXBCD你")
    }

    @MainActor
    @Test(arguments: ["", "**Title**\n\nFocus ", "**Title**\n\n# Focus"])
    func appKitPlainTypingAtDocumentEndStaysInOneBatch(prefix: String) throws {
        var source = prefix
        var writes = 0
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0; writes += 1 }), mode: .wysiwyg,
            selection: NSRange(location: prefix.utf16.count, length: 0)
        )
        defer { window.close() }
        let letters = "abc文𠮷def"
        for letter in letters {
            view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        #expect(source == prefix + letters)
        #expect(view.string.hasSuffix(letters))
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == letters)
        #expect(coordinator.editorSession.state.sourceText == prefix)
        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: view))
        #expect(writes == letters.count)
        #expect(coordinator.editorSession.state.sourceText == prefix + letters)
        #expect(view.selectedRange() == NSRange(location: view.string.utf16.count, length: 0))
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == prefix)
        #expect(coordinator.performCoreRedo(in: view))
        #expect(source == prefix + letters)
    }

    @MainActor
    @Test func appKitPlainTypingInRevealedHeadingUsesCurrentDisplayOffsets() throws {
        var source = "**Title**\n\n# Heading"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: source.utf16.count, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.insertText("a", replacementRange: automatic)
        try #require(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: view))
        try #require(view.string.hasSuffix("# Headinga"))
        for letter in "bcdef" {
            view.insertText(String(letter), replacementRange: automatic)
        }
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == "bcdef")
        view.insertText("*", replacementRange: automatic)
        #expect(coordinator.pendingPlainTypingBatch == nil)
        #expect(source == "**Title**\n\n# Headingabcdef*")
        #expect(view.string.hasSuffix("# Headingabcdef*"))
    }

    @MainActor
    @Test(arguments: ["()", "{}"])
    func appKitPlainTypingBeforeHeadingRevealRemapsStructuralInsertion(pair: String) throws {
        var source = "**Title**\n\n# Heading"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: source.utf16.count, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.insertText("a", replacementRange: automatic)
        try #require(coordinator.pendingPlainTypingBatch != nil)
        view.insertText(String(pair.prefix(1)), replacementRange: automatic)
        #expect(source == "**Title**\n\n# Headinga" + pair)
        #expect(view.string.hasSuffix("# Headinga" + pair))
        #expect(view.selectedRange().location == view.string.utf16.count - 1)
    }

    @MainActor
    @Test(arguments: [NSRange(location: 1, length: 0), NSRange(location: 3, length: 3)])
    func appKitMarkedTextAfterMovingWithinPendingPlainTyping(selection: NSRange) throws {
        var source = "ABCD"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 4, length: 0)
        )
        defer { window.close() }
        coordinator.selectionEntryOrigin = .keyboard
        let automatic = NSRange(location: NSNotFound, length: 0)
        for letter in "xyz" {
            view.insertText(String(letter), replacementRange: automatic)
        }
        try #require(coordinator.pendingPlainTypingBatch != nil)
        view.setSelectedRange(selection)
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: automatic)
        view.insertText("你", replacementRange: automatic)
        let expected = ("ABCDxyz" as NSString).replacingCharacters(in: selection, with: "你")
        #expect(source == expected)
        #expect(view.string == expected)
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "ABCDxyz")
    }

    @MainActor
    @Test func appKitWrapperSwitchesEqualDocumentsAndRebinds() throws {
        _ = NSApplication.shared
        var first = "same"
        var second = "same"
        func editor(_ id: String, _ binding: Binding<String>) -> NativeTextViewWrapper {
            NativeTextViewWrapper(text: binding, configuration: .init(editingMode: .wysiwyg), documentId: id)
        }
        let host = NSHostingView(rootView: editor("first", Binding(get: { first }, set: { first = $0 })))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let view = try #require(findEditor(host))
        let coordinator = try #require(view.delegate as? NativeTextViewCoordinator)
        let secondBinding = Binding(get: { second }, set: { second = $0 })
        host.rootView = editor("second", secondBinding)
        host.layoutSubtreeIfNeeded()
        #expect(findEditor(host) === view)
        #expect(coordinator.documentId == "second")
        #expect(coordinator.editorSession.state.documentId == "second")
        view.clearInitialWYSIWYGTopLock(reason: "test", expectedDeadline: nil)
        view.setSelectedRange(NSRange(location: 4, length: 0))
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(first == "same")
        #expect(second == "samex")
        try #require(coordinator.pendingPlainTypingBatch != nil)
        host.rootView = editor("first", Binding(get: { first }, set: { first = $0 }))
        host.layoutSubtreeIfNeeded()
        #expect(view.string == "same")
        #expect(coordinator.pendingPlainTypingBatch == nil)
        #expect(!coordinator.editorSession.canUndo)

        view.clearInitialWYSIWYGTopLock(reason: "test", expectedDeadline: nil)
        view.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(view.hasMarkedText())
        host.rootView = editor("second", secondBinding)
        host.layoutSubtreeIfNeeded()
        #expect(!view.hasMarkedText())
        #expect(coordinator.editorSession.state.composition == nil)
        #expect(view.string == "samex")
        #expect(second == "samex")
        #expect(first == "same")
    }

    @MainActor
    @Test func appKitLargeSourcePastePublishesBeforeDeferredParse() throws {
        var source = "A"
        let selection = NSRange(location: 1, length: 0)
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .source, selection: selection
        )
        defer { window.close() }
        let scroll = NSScrollView(frame: view.frame)
        window.contentView = scroll
        scroll.documentView = view
        let pasted = String(repeating: "abc\n", count: 250)
        try #require(coordinator.applySourcePasteFastPathEdit(
            textView: view, affectedDisplayRange: selection, replacement: pasted,
            context: .init(replacementRange: selection, replacementLength: pasted.utf16.count, lineBreakCount: 250)
        ))
        #expect(source == "A" + pasted)
        #expect(view.string == source)
        #expect(coordinator.editorSession.state.sourceText == source)
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "A")
    }

    @MainActor
    @Test func appKitWrapperModeChangeMapsPendingCaretInSource() throws {
        _ = NSApplication.shared
        var source = "**Title**\n\nA"
        let binding = Binding(get: { source }, set: { source = $0 })
        let host = NSHostingView(rootView: NativeTextViewWrapper(text: binding, configuration: .init(editingMode: .wysiwyg)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let view = try #require(findEditor(host))
        let coordinator = try #require(view.delegate as? NativeTextViewCoordinator)
        view.clearInitialWYSIWYGTopLock(reason: "test", expectedDeadline: nil)
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(coordinator.pendingPlainTypingBatch != nil)
        host.rootView = NativeTextViewWrapper(text: binding, configuration: .init(editingMode: .source))
        host.layoutSubtreeIfNeeded()
        #expect(source == "**Title**\n\nAx")
        #expect(view.string == source)
        #expect(view.selectedRange().location == source.utf16.count)
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "**Title**\n\nA")
    }

    @MainActor
    @Test func appKitPendingTypingClipboardAndUndoUseLiveSource() throws {
        var source = "**Title**\n\nA"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: source.utf16.count, length: 0)
        )
        defer { window.close() }
        for letter in "xyz" {
            view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        let length = view.string.utf16.count
        #expect(coordinator.markdownSourceForClipboard(
            displayRange: NSRange(location: 0, length: length), displayText: view.string
        ) == "**Title**\n\nAxyz")
        #expect(coordinator.markdownSourceForClipboard(
            displayRange: NSRange(location: length - 3, length: 3), displayText: view.string
        ) == "xyz")
        try #require(coordinator.pendingPlainTypingBatch != nil)
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "**Title**\n\nA")
        #expect(coordinator.performCoreRedo(in: view))
        #expect(source == "**Title**\n\nAxyz")
    }

    @MainActor
    @Test(arguments: [true, false])
    func appKitPendingTypingBeforeCommand(bold: Bool) throws {
        var source = "A"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 1, length: 0)
        )
        defer { window.close() }
        coordinator.selectionEntryOrigin = .keyboard
        for letter in "xyz" {
            view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        try #require(coordinator.pendingPlainTypingBatch != nil)
        if bold {
            view.setSelectedRange(NSRange(location: 1, length: 3))
            coordinator.didMarkdownBold(nil)
            #expect(source == "A**xyz**")
        } else {
            coordinator.handleInsertTextNotification(Notification(name: .init("insert"), userInfo: ["text": "!"]))
            #expect(source == "Axyz!")
        }
        #expect(coordinator.editorSession.state.sourceText == source)
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "Axyz")
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "A")
    }

    @MainActor
    @Test func appKitPendingTypingBeforeTaskToggle() throws {
        var source = "A\n\n- [ ] todo"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 1, length: 0)
        )
        defer { window.close() }
        for letter in "longer text" {
            view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        try #require(coordinator.pendingPlainTypingBatch != nil)
        let checkbox = (view.string as NSString).range(of: MarkdownDisplayService.uncheckedTaskCharacter)
        try #require(checkbox.location != NSNotFound)
        #expect(coordinator.applyTaskCheckboxToggle(displayRange: checkbox, in: view))
        #expect(source == "Alonger text\n\n- [x] todo")
        #expect(coordinator.performCoreUndo(in: view))
        #expect(source == "Alonger text\n\n- [ ] todo")
    }

    @MainActor
    @Test func appKitVetoDoesNotCommitPreparedEdit() throws {
        final class RejectingView: NSTextView {
            override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool { false }
        }
        var source = "abc"
        let (_, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 0, length: 0)
        )
        defer { window.close() }
        let view = RejectingView(frame: .zero)
        view.string = source
        let edit = MarkdownTextEdit(range: NSRange(location: 0, length: 1), replacement: "x",
                                    selectedRange: NSRange(location: 1, length: 0))
        #expect(coordinator.applyWYSIWYGStorageEdit(edit, to: view))
        #expect(source == "abc")
        #expect(view.string == source)
        #expect(coordinator.editorSession.state.sourceText == source)
        #expect(!coordinator.editorSession.canUndo)
    }

    @MainActor
    @Test func appKitMarkedTextExplicitReplacementFollowsHeadingReveal() throws {
        var source = "**Title**\n\n# Heading"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: source.utf16.count, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.insertText("x", replacementRange: automatic)
        try #require(coordinator.pendingPlainTypingBatch != nil)
        let target = NSRange(location: view.string.utf16.count - 1, length: 1)
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: target)
        view.insertText("你", replacementRange: automatic)
        #expect(source == "**Title**\n\n# Heading你")
        #expect(view.string.hasSuffix("Heading你"))
    }

    @MainActor
    @Test func appKitPlainTypingInRevealedInlineCodeKeepsSurroundingMarkup() throws {
        var source = "**Title**\n\nUse `code`."
        let location = (source as NSString).range(of: "code").location + 2
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: location, length: 0)
        )
        defer { window.close() }
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.insertText("a", replacementRange: automatic)
        try #require(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: view))
        try #require(view.string.contains("`coade`"))
        for letter in "bcdef" {
            view.insertText(String(letter), replacementRange: automatic)
        }
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == "bcdef")
        #expect(source == "**Title**\n\nUse `coabcdefde`.")
        #expect(view.string.hasSuffix("Use `coabcdefde`."))
    }

    @MainActor
    @Test func appKitPlainTypingAtParagraphStartDoesNotCarryCodeStyle() throws {
        var source = "First\nNext"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: 6, length: 0)
        )
        defer { window.close() }
        let storage = try #require(view.textStorage)
        storage.addAttribute(.markdownCodeBlock, value: true, range: NSRange(location: 0, length: 6))
        view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(source == "First\nXNext")
        #expect(storage.attribute(.markdownCodeBlock, at: 5, effectiveRange: nil) as? Bool == true)
        #expect(storage.attribute(.markdownCodeBlock, at: 6, effectiveRange: nil) == nil)
    }

    @MainActor
    @Test(arguments: [2, 5, 9])
    func appKitPlainTypingInHeadingKeepsFontUntilFlush(position: Int) throws {
        var source = "# Heading"
        let (view, coordinator, window) = try makeInputMethodEditor(
            text: Binding(get: { source }, set: { source = $0 }), mode: .wysiwyg,
            selection: NSRange(location: position, length: 0)
        )
        defer { window.close() }
        let storage = try #require(view.textStorage)
        let font = NSFont.boldSystemFont(ofSize: 32)
        storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: storage.length))
        let insertion = view.selectedRange().location
        view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(source == ("# Heading" as NSString).replacingCharacters(in: NSRange(location: position, length: 0), with: "X"))
        #expect(coordinator.pendingPlainTypingBatch != nil)
        for index in [insertion - 1, insertion, insertion + 1] where (0..<storage.length).contains(index) {
            #expect(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont == font)
        }
    }

    @MainActor
    @Test func appKitMarkedTextCompositionBypassesMarkdownTypingInterceptor() throws {
        var storageText = "Hello "
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let textView = NativeTextView()
        textView.string = storageText
        textView.setSelectedRange(NSRange(location: (storageText as NSString).length, length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView

        textView.isApplyingMarkedText = true
        defer { textView.isApplyingMarkedText = false }
        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "ni"
        )

        #expect(shouldProceed)
        #expect(storageText == "Hello ")
    }

    @MainActor
    @Test func appKitMarkedTextCommitInSourceRevealDoesNotSyncPreeditText() throws {
        var storageText = "Before `code` After"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .inlineCode })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = activeState.display
        coordinator.textView = textView

        let insertion = (activeState.display as NSString).range(of: "code")
        #expect(insertion.location != NSNotFound)
        let pollutedDisplay = NSMutableString(string: activeState.display)
        pollutedDisplay.insert("ni", at: insertion.location)
        textView.string = pollutedDisplay as String
        textView.markedTextOriginalDisplayRange = NSRange(location: insertion.location, length: 0)
        textView.setSelectedRange(NSRange(location: insertion.location + 2, length: 0))

        textView.insertText("你", replacementRange: NSRange(location: insertion.location, length: 2))

        #expect(storageText.contains("你"))
        #expect(!storageText.contains("ni"))
        #expect(coordinator.displayState?.storage.contains("你") == true)
        #expect(coordinator.displayState?.storage.contains("ni") == false)
    }

    @MainActor
    @Test func appKitMarkedTextCommitInWysiwygReplacesPreeditText() throws {
        var storageText = "Hello "
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = displayState.display
        coordinator.textView = textView

        let insertion = (displayState.display as NSString).length
        textView.string = displayState.display + "zhon wen"
        textView.markedTextOriginalDisplayRange = NSRange(location: insertion, length: 0)
        textView.installSyntheticMarkedTextRange(NSRange(location: insertion, length: 8))
        textView.setSelectedRange(NSRange(location: insertion + 8, length: 0))

        textView.insertText("中文", replacementRange: NSRange(location: NSNotFound, length: 0))

        #expect(storageText == "Hello 中文")
        #expect(textView.string == "Hello 中文")
        #expect(coordinator.displayState?.storage == "Hello 中文")
        #expect(!storageText.contains("zhon wen"))
        #expect(!textView.string.contains("zhon wen"))
    }

    @MainActor
    @Test func appKitPlainWysiwygTypingDefersSemanticRefreshUntilIdle() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        let result = coordinator.editorSession.dispatch(.insertText("x", replacing: nil, source: .typing))
        #expect(coordinator.applyEditorSessionResult(result, to: textView, reason: "typing"))

        #expect(storageText == "Hello xworld")
        #expect(textView.string == "Hello xworld")
        #expect(coordinator.typingCodeBlockSelectionRefreshWorkItem != nil)
        #expect(coordinator.typingSemanticRefreshWorkItem != nil)
        #expect(coordinator.typingCodeBlockSelectionRefreshGeneration == 1)
        #expect(coordinator.typingSemanticRefreshGeneration == 1)
    }

    @MainActor
    @Test func appKitWysiwygTypingApplyReappliesStateMachineSourceRevealPlan() throws {
        var storageText = "Hello world\n\nNext paragraph"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        let result = coordinator.editorSession.dispatch(.insertText("x", replacing: nil, source: .typing))
        #expect(coordinator.applyEditorSessionResult(result, to: textView, reason: "typing"))

        let sourceRevealRanges = try #require(coordinator.displayState?.sourceRevealRanges)
        #expect(!sourceRevealRanges.isEmpty)
        #expect(sourceRevealRanges.first?.location == 0)
        #expect(coordinator.editorSession.state.displayState.sourceRevealRanges == sourceRevealRanges)
        #expect(coordinator.wysiwygInteractionState.editStateDescription.hasPrefix("nonTableEditing"))
    }

    @MainActor
    @Test func appKitStructuralWysiwygTypingCancelsDeferredSemanticRefresh() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        let plainResult = coordinator.editorSession.dispatch(.insertText("x", replacing: nil, source: .typing))
        #expect(coordinator.applyEditorSessionResult(plainResult, to: textView, reason: "typing"))
        #expect(coordinator.typingSemanticRefreshWorkItem != nil)

        let structuralResult = coordinator.editorSession.dispatch(.insertText("*", replacing: nil, source: .typing))
        #expect(coordinator.applyEditorSessionResult(structuralResult, to: textView, reason: "typing"))

        #expect(storageText == "Hello x*world")
        #expect(coordinator.typingCodeBlockSelectionRefreshWorkItem == nil)
        #expect(coordinator.typingSemanticRefreshWorkItem == nil)
        #expect(coordinator.typingCodeBlockSelectionRefreshGeneration == 2)
        #expect(coordinator.typingSemanticRefreshGeneration == 2)
    }

    @MainActor
    @Test func appKitPlainWysiwygShouldChangeUsesPlainTypingFastPath() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )
        let baseRevision = coordinator.editorSession.state.revision

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        )

        #expect(!shouldProceed)
        #expect(textView.string == "Hello xworld")
        #expect(storageText == "Hello xworld")
        #expect(coordinator.lastSyncedText == "Hello world")
        #expect(coordinator.editorSession.state.sourceText == "Hello world")
        #expect(coordinator.editorSession.state.revision == baseRevision)
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == "x")
        #expect(coordinator.pendingPlainTypingFlushWorkItem != nil)

        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: textView))
        #expect(coordinator.pendingPlainTypingBatch == nil)
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathFlushUpdatesEditorSession() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        ))
        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: textView))

        #expect(storageText == "Hello xworld")
        #expect(textView.string == "Hello xworld")
        #expect(coordinator.editorSession.state.sourceText == "Hello xworld")
        #expect(coordinator.displayState?.storage == "Hello xworld")
        #expect(coordinator.lastSyncedText == "Hello xworld")
        #expect(coordinator.editorSession.canUndo)
        #expect(coordinator.typingCodeBlockSelectionRefreshWorkItem != nil)
        #expect(coordinator.typingSemanticRefreshWorkItem != nil)
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathAllowsDistantSourcePreview() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let previewRequest = MarkdownSourcePreviewRequest(
            id: "preview",
            kind: .htmlBlock,
            sourceRange: NSRange(location: 11, length: 0),
            accessibilityLabel: "Preview"
        )
        let state = MarkdownDisplayState(
            mode: .wysiwyg,
            storage: storageText,
            display: "Hello worldP",
            segments: [
                MarkdownDisplaySegment(
                    displayRange: NSRange(location: 0, length: 11),
                    storageRange: NSRange(location: 0, length: 11),
                    kind: .text
                ),
                MarkdownDisplaySegment(
                    displayRange: NSRange(location: 11, length: 1),
                    storageRange: NSRange(location: 11, length: 0),
                    kind: .sourcePreview(previewRequest)
                )
            ]
        )
        #expect(state.containsSourcePreviews)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        ))
        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(storageText == "Hello xworld")
        #expect(textView.string == "Hello xworldP")
        #expect(coordinator.editorSession.state.sourceText == "Hello world")
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathAllowsActiveSourceRevealInsertion() throws {
        var storageText = "Hello `world`"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownDocumentQuery.snapshot(
            for: storageText,
            configuration: coordinator.configuration.coreConfiguration
        )
        let sourceRevealIndex = try #require(parsed.markup.descendants(includingSelf: true).first {
            if case .inlineCode = $0.kind { return true }
            return false
        }?.tokenIndex)
        let state = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: [sourceRevealIndex],
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let wordRange = (state.display as NSString).range(of: "world")
        let insertion = NSRange(location: wordRange.location + 2, length: 0)
        textView.setSelectedRange(insertion)
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )
        coordinator.activeTokenIndices = [sourceRevealIndex]

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        ))

        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(storageText == "Hello `woxrld`")
        #expect(textView.string == "Hello `woxrld`")
        #expect(coordinator.editorSession.state.sourceText == "Hello `world`")
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathAllowsActiveSourceRevealDeletion() throws {
        var storageText = "Hello `world`"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = MarkdownDocumentQuery.snapshot(
            for: storageText,
            configuration: coordinator.configuration.coreConfiguration
        )
        let sourceRevealIndex = try #require(parsed.markup.descendants(includingSelf: true).first {
            if case .inlineCode = $0.kind { return true }
            return false
        }?.tokenIndex)
        let state = MarkdownDisplayService.makeDisplayState(
            from: parsed.document,
            mode: .wysiwyg,
            activeTokenIndices: [sourceRevealIndex],
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let wordRange = (state.display as NSString).range(of: "world")
        let deleteRange = NSRange(location: wordRange.location + 1, length: 1)
        textView.setSelectedRange(NSRange(location: NSMaxRange(deleteRange), length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )
        coordinator.activeTokenIndices = [sourceRevealIndex]

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: deleteRange,
            replacementString: ""
        ))

        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(storageText == "Hello `wrld`")
        #expect(textView.string == "Hello `wrld`")
        #expect(coordinator.editorSession.state.sourceText == "Hello `world`")
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathDropsStaleFlushWithoutSessionMutation() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        ))
        #expect(coordinator.pendingPlainTypingBatch != nil)

        let externalText = "External update"
        let externalState = MarkdownDisplayService.makeDisplayState(
            from: externalText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.syncEditorSession(
            storageText: externalText,
            displayState: externalState,
            displaySelection: NSRange(location: 0, length: 0)
        )

        #expect(!coordinator.flushPendingPlainTypingBatch(reason: "testStale", textView: textView))
        #expect(coordinator.pendingPlainTypingBatch == nil)
        #expect(coordinator.editorSession.state.sourceText == externalText)
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathCoalescesContinuousInput() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        for character in ["a", "b", "c"] {
            #expect(!coordinator.textView(
                textView,
                shouldChangeTextIn: textView.selectedRange(),
                replacementString: character
            ))
        }

        #expect(textView.string == "Hello abcworld")
        #expect(storageText == "Hello abcworld")
        #expect(coordinator.editorSession.state.sourceText == "Hello world")
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == "abc")
        #expect(coordinator.pendingPlainTypingBatch?.coalescedEdit().replacement == "abc")

        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: textView))
        #expect(coordinator.editorSession.state.sourceText == "Hello abcworld")
        #expect(coordinator.pendingPlainTypingBatch == nil)
    }

    @MainActor
    @Test func appKitPlainWysiwygFastPathCoalescesReplacementInsidePendingBatch() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        for character in ["a", "b", "c"] {
            #expect(!coordinator.textView(
                textView,
                shouldChangeTextIn: textView.selectedRange(),
                replacementString: character
            ))
        }
        let batchID = try #require(coordinator.pendingPlainTypingBatch?.id)
        let replaceC = NSRange(location: textView.selectedRange().location - 1, length: 1)

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: replaceC,
            replacementString: "XY"
        ))

        #expect(coordinator.pendingPlainTypingBatch?.id == batchID)
        #expect(coordinator.pendingPlainTypingBatch?.replacementStorageText == "abXY")
        #expect(storageText == "Hello abXYworld")
        #expect(textView.string == "Hello abXYworld")
        #expect(coordinator.editorSession.state.sourceText == "Hello world")
        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: textView))
        #expect(coordinator.editorSession.state.sourceText == "Hello abXYworld")
    }

    @MainActor
    @Test func appKitStructuralWysiwygTypingFlushesPendingFastPathBeforeFallback() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "a"
        ))
        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "*"
        ))

        #expect(coordinator.pendingPlainTypingBatch == nil)
        #expect(storageText == "Hello a*world")
        #expect(textView.string == "Hello a*world")
        #expect(coordinator.editorSession.state.sourceText == "Hello a*world")
    }

    @MainActor
    @Test func appKitPendingPlainTypingStyleSourceTextUsesCurrentBatchSource() throws {
        var storageText = "Hello world"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView()
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        let insertion = (state.display as NSString).range(of: "world")
        textView.setSelectedRange(NSRange(location: insertion.location, length: 0))
        coordinator.textView = textView
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: textView.selectedRange()
        )

        #expect(!coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        ))

        #expect(coordinator.styleSourceText(for: textView.string) == "Hello xworld")
        #expect(coordinator.storageSelectionRange(forDisplaySelection: textView.selectedRange()).location == ("Hello x" as NSString).length)
        #expect(coordinator.flushPendingPlainTypingBatch(reason: "test", textView: textView))
    }

    @MainActor
    @Test func appKitTypingIdleCodeBlockOverlaySkipsWhenAlreadyEmpty() {
        var storageText = "No code blocks"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        var callbackCount = 0
        coordinator.onCodeBlockSelectionChange = { _ in callbackCount += 1 }
        coordinator.lastPublishedCodeBlockSelectionsEmpty = true

        let textView = NativeTextView()
        textView.string = storageText
        coordinator.updateCodeBlockSelection(textView: textView, reason: "typingIdle")

        #expect(callbackCount == 0)
        #expect(coordinator.lastPublishedCodeBlockSelectionsEmpty)
    }

    @MainActor
    @Test func appKitDeferredInitialWysiwygStyleChunksStayHardCapped() {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let longParagraph = String(repeating: "a", count: 1_000)

        let chunks = coordinator.deferredInitialWYSIWYGStyleChunks(
            displayText: longParagraph,
            excluding: []
        )

        #expect(!chunks.isEmpty)
        #expect(chunks.allSatisfy { $0.length <= 220 })
        #expect(chunks.reduce(0) { $0 + $1.length } == 1_000)
    }

    @MainActor
    @Test func appKitMarkedTextDidChangeDoesNotSyncPreeditText() throws {
        var storageText = "Hello "
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = displayState
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = displayState.display
        coordinator.textView = textView

        let insertion = (displayState.display as NSString).length
        textView.string = displayState.display + "wenzhong"
        textView.markedTextOriginalDisplayRange = NSRange(location: insertion, length: 0)
        textView.setSelectedRange(NSRange(location: insertion + 8, length: 0))

        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

        #expect(storageText == "Hello ")
        #expect(coordinator.displayState?.storage == "Hello ")

        textView.insertText("中文", replacementRange: NSRange(location: NSNotFound, length: 0))

        #expect(storageText == "Hello 中文")
        #expect(textView.string == "Hello 中文")
        #expect(!storageText.contains("wenzhong"))
        #expect(!textView.string.contains("wenzhong"))
    }

    @MainActor
    @Test func appKitSwitchingWysiwygToSourceRestoresRawMarkdownText() throws {
        let storageText = "# [[Node|alias]]"
        var boundText = storageText
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let wysiwygState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: coordinator.configuration.coreConfiguration
        )
        coordinator.displayState = wysiwygState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = wysiwygState.display
        coordinator.textView = textView
        // `[[Node|alias]]` is rendered as its alias.
        #expect(textView.string == "alias")

        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .source)
        coordinator.rebuildTextStorageAndStyle(textView, from: storageText)

        #expect(textView.string == storageText)
        #expect(coordinator.displayState?.display == storageText)
        #expect(boundText == storageText)
    }

    @Test func appKitSourceStylerKeepsMarkdownMarkersVisibleAndPlain() throws {
        let text = "# Title\n\n**Bold** and `code`"
        let nsText = text as NSString
        let configuration = MarkdownEditorConfiguration(editingMode: .source)
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .source,
            configuration: configuration.coreConfiguration
        )
        let ranges = MarkdownStyler.styleAttributes(
            text: text,
            fontName: NSFont.monospacedSystemFont(ofSize: 16, weight: .regular).fontName,
            fontSize: 16,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: state,
            configuration: configuration
        )
        let markerRanges = [
            nsText.range(of: "#"),
            nsText.range(of: "**"),
            nsText.range(of: "**", options: [], range: NSRange(location: 10, length: nsText.length - 10)),
            nsText.range(of: "`")
        ].filter { $0.location != NSNotFound }
        let titleRange = nsText.range(of: "Title")

        let hasCollapsedMarkerStyle = ranges.contains { styledRange in
            markerRanges.contains { markerRange in
                NSIntersectionRange(styledRange.range, markerRange).length > 0
            } && (
                styledRange.attributes[.kern] != nil
                    || (styledRange.attributes[.foregroundColor] as? NSColor)?.alphaComponent == 0
            )
        }
        let hasHeadingSizedTitle = ranges.contains { styledRange in
            NSIntersectionRange(styledRange.range, titleRange).length > 0
                && ((styledRange.attributes[.font] as? NSFont)?.pointSize ?? 0) > 16
        }

        #expect(!hasCollapsedMarkerStyle)
        #expect(!hasHeadingSizedTitle)
    }

    @MainActor
    @Test func appKitSourceInputNormalizesProjectedTextBeforeEditing() throws {
        var storageText = "# [[Node|alias]]"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .source)
        let staleWysiwygState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg
        )
        coordinator.displayState = staleWysiwygState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = staleWysiwygState.display
        textView.setSelectedRange((staleWysiwygState.display as NSString).range(of: "alias"))
        coordinator.textView = textView

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "Edited"
        )

        #expect(!shouldProceed)
        #expect(textView.string == storageText)
        #expect(storageText == "# [[Node|alias]]")
        #expect((textView.string as NSString).substring(with: textView.selectedRange()) == "alias")
    }

    @MainActor
    @Test func appKitSourcePasteDeleteUndoRedoKeepExactMarkdownSource() throws {
        var storageText = "Open [[Node|node-id]]"
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .source)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        coordinator.textView = textView

        let pasteText = "\n![Alt](https://example.com/image.png)"
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        let pasteShouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: pasteText
        )
        let afterPaste = "Open [[Node|node-id]]\(pasteText)"
        #expect(!pasteShouldProceed)
        #expect(storageText == afterPaste)
        #expect(textView.string == afterPaste)

        let idTailRange = (textView.string as NSString).range(of: "|node-id")
        let deleteShouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: idTailRange,
            replacementString: ""
        )
        let afterDelete = "Open [[Node]]\(pasteText)"
        #expect(!deleteShouldProceed)
        #expect(storageText == afterDelete)
        #expect(textView.string == afterDelete)

        #expect(coordinator.performCoreUndo(in: textView))
        #expect(storageText == afterPaste)
        #expect(textView.string == afterPaste)

        #expect(coordinator.performCoreRedo(in: textView))
        #expect(storageText == afterDelete)
        #expect(textView.string == afterDelete)
    }

    @MainActor
    @Test func appKitNativeTextViewPastesHTMLClipboardAsMarkdown() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownHTMLPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("""
        <h2>Imported</h2><p><strong>Bold</strong> <a href="https://example.com">link</a></p><ol><li>One</li><li>Two</li></ol>
        """, forType: .html)

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == """
        ## Imported

        **Bold** [link](https://example.com)

        1. One
        2. Two
        """)
    }

    @MainActor
    @Test func appKitNativeTextViewPrefersExplicitMarkdownClipboardOverHTML() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .source)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownExplicitPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("<h1>Rendered</h1>", forType: .html)
        pasteboard.setString(
            "# Source\n\n**Exact**",
            forType: NSPasteboard.PasteboardType(MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0])
        )

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "# Source\n\n**Exact**")
    }

    @MainActor
    @Test func appKitNativeTextViewSourcePastePrefersMarkdownLookingPlainStringOverHTML() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .source)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownSourceStringSourcePaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("<h1>Rendered HTML should not win</h1>", forType: .html)
        pasteboard.setString("""
        # Source

        **Exact**
        """, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == """
        # Source

        **Exact**
        """)
    }

    @MainActor
    @Test func appKitNativeTextViewSourcePasteConvertsRichHTMLWhenPlainStringIsVisibleText() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .source)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownTyporaRenderedSourcePaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("""
        <h1>现在没有正确显示</h1>
        <p>This is <strong>bold</strong> and <code>code</code>.</p>
        """, forType: .html)
        pasteboard.setString("""
        现在没有正确显示

        This is bold and code.
        """, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == """
        # 现在没有正确显示

        This is **bold** and `code`.
        """)
    }

    @MainActor
    @Test func appKitNativeTextViewSourceLargePasteUsesFastPathAndKeepsCoreUndo() throws {
        var storageText = "Before\n"
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .source)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        textView.configuration = configuration
        textView.delegate = coordinator
        textView.string = state.display
        textView.setSelectedRange(NSRange(location: (storageText as NSString).length, length: 0))
        coordinator.textView = textView

        let markdown = Array(repeating: Self.typoraPasteSmokeMarkdown, count: 2).joined(separator: "\n\n")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownSourceFastPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("<h1>Rendered HTML should not win</h1>", forType: .html)
        pasteboard.setString(markdown, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(storageText == "Before\n\(markdown)")
        #expect(textView.string == storageText)
        #expect(coordinator.editorSession.canUndo)

        #expect(coordinator.performCoreUndo(in: textView))
        #expect(storageText == "Before\n")
        #expect(textView.string == "Before\n")
    }

    @MainActor
    @Test func appKitNativeTextViewWYSIWYGLargePasteArmsSelectionFastPath() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let initialState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = initialState
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        textView.configuration = configuration
        textView.delegate = coordinator
        textView.string = initialState.display
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.textView = textView

        let markdown = Array(repeating: Self.typoraPasteSmokeMarkdown, count: 2).joined(separator: "\n\n")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownWYSIWYGLargePaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(storageText == markdown)
        #expect(coordinator.displayState?.storage == markdown)
        #expect(textView.string == coordinator.displayState?.display)
        #expect(coordinator.wysiwygPasteSelectionFastPathUntil != nil)
        #expect(coordinator.wysiwygPasteImmediateSelectionFastPathUntil != nil)
        #expect(textView.suppressPointerStaticClickCorrectionUntil != nil)

        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        #expect(coordinator.wysiwygPasteSelectionFastPathUntil != nil)
        #expect(coordinator.wysiwygPasteImmediateSelectionFastPathUntil != nil)
    }

    @MainActor
    @Test func appKitNativeTextViewWYSIWYGMarkdownPasteReplacesActiveHeadingMarker() throws {
        var storageText = """
        # Old title

        Old body
        """
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let headingIndex = try #require(tokens.firstIndex { $0.kind == .heading })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex],
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [headingIndex]
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        textView.configuration = configuration
        textView.delegate = coordinator
        textView.string = activeState.display
        let sourceSelection = NSRange(
            location: tokens[headingIndex].contentRange.location,
            length: (storageText as NSString).length - tokens[headingIndex].contentRange.location
        )
        textView.setSelectedRange(activeState.displayRange(forStorageRange: sourceSelection))
        coordinator.textView = textView

        let markdown = """
        # Markdown For Typora

        Overview
        """
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownWYSIWYGActiveHeadingPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(storageText == markdown)
        #expect(!storageText.hasPrefix("# # Markdown For Typora"))
        #expect(coordinator.displayState?.display.hasPrefix("Markdown For Typora") == true)
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == true)
    }

    @MainActor
    @Test func appKitNativeTextViewWYSIWYGPastePrefersHTMLOverExplicitMarkdown() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownWYSIWYGPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("<h1>Rendered</h1>", forType: .html)
        pasteboard.setString(
            "# Source",
            forType: NSPasteboard.PasteboardType(MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0])
        )

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "# Rendered")
    }

    @MainActor
    @Test func appKitNativeTextViewWYSIWYGPastePrefersMarkdownLookingPlainStringOverHTML() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownSourceStringPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("<h1>Rendered HTML</h1><p>Converted path should not win.</p>", forType: .html)
        pasteboard.setString("""
        # Markdown Source

        **Exact** source should be inserted.
        """, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == """
        # Markdown Source

        **Exact** source should be inserted.
        """)
    }

    @MainActor
    @Test func appKitNativeTextViewPastesTyporaMarkdownFixtureWithoutHTMLConversion() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let initialState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = initialState
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = initialState.display
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.textView = textView

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownTyporaFixturePaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        let markdown = Array(repeating: Self.typoraPasteSmokeMarkdown, count: 3).joined(separator: "\n\n")
        pasteboard.setString("<h1>Rendered HTML should not be converted first</h1>", forType: .html)
        pasteboard.setString(markdown, forType: .string)

        #expect(textView.readSelection(from: pasteboard))
        #expect(storageText.contains("# Markdown For Typora"))
        #expect(storageText.contains("````gfm"))
        #expect(storageText.contains("```js"))
        #expect(storageText.contains("$$"))
        #expect(storageText.contains("<video src=\"xxx.mp4\" />"))
        #expect(coordinator.displayState?.storage.contains("# Markdown For Typora") == true)
    }

    @MainActor
    @Test func appKitNativeTextViewRTFOnlyPasteConvertsToMarkdown() throws {
        let textView = NativeTextView(frame: .zero)
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let richText = NSMutableAttributedString(string: "Heading\nBold")
        richText.addAttribute(
            .font,
            value: NSFont.boldSystemFont(ofSize: 20),
            range: NSRange(location: 0, length: 7)
        )
        richText.addAttribute(
            .font,
            value: NSFont.boldSystemFont(ofSize: 13),
            range: NSRange(location: 8, length: 4)
        )
        let rtf = try richText.data(
            from: NSRange(location: 0, length: richText.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownRTFPaste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setData(rtf, forType: .rtf)

        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == """
        ### Heading

        **Bold**
        """)
    }

    @MainActor
    @Test func appKitNativeTextViewCopyPublishesMarkdownAndHTMLClipboardFlavors() throws {
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)

        let textView = NativeTextView(frame: .zero)
        textView.string = "# Title\n\n**Bold**"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        textView.copy(nil)

        #expect(pasteboard.string(forType: .string) == "# Title\n\n**Bold**")
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0])) == "# Title\n\n**Bold**")
        #expect(pasteboard.string(forType: .html)?.contains("<h1>Title</h1>") == true)
        #expect(pasteboard.string(forType: .html)?.contains("<strong>Bold</strong>") == true)
        #expect(pasteboard.data(forType: .rtf) != nil)

        pasteboard.clearContents()
        if let previousString {
            pasteboard.setString(previousString, forType: .string)
        }
    }

    @MainActor
    @Test func appKitNativeTextViewWYSIWYGDefaultCopyPublishesVisibleTextAndMarkdownSource() throws {
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)
        let markdown = "# Title\n\n**Bold**"
        var storageText = markdown
        var isWikiLinkActive = false
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        let state = MarkdownDisplayService.makeDisplayState(
            from: markdown,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = markdown

        let textView = NativeTextView(frame: .zero)
        textView.configuration = configuration
        textView.string = state.display
        textView.delegate = coordinator
        textView.markdownClipboardSourceProvider = { _, _ in markdown }
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: 0, length: (state.display as NSString).length))

        textView.copy(nil)

        #expect(pasteboard.string(forType: .string) == "Title\n\nBold")
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0])) == markdown)
        #expect(pasteboard.string(forType: .html)?.contains("<h1>Title</h1>") == true)
        #expect(pasteboard.data(forType: .rtf) != nil)

        pasteboard.clearContents()
        if let previousString {
            pasteboard.setString(previousString, forType: .string)
        }
    }

    @MainActor
    @Test func appKitNativeTextViewClipboardShortcutsRouteExplicitModes() throws {
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)
        let copyEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "C",
            charactersIgnoringModifiers: "c",
            isARepeat: false,
            keyCode: 8
        ))
        let pastePlainEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "V",
            charactersIgnoringModifiers: "v",
            isARepeat: false,
            keyCode: 9
        ))

        let textView = NativeTextView(frame: .zero)
        textView.string = "# Title\n\n**Bold**"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))

        #expect(textView.performKeyEquivalent(with: copyEvent))
        #expect(pasteboard.string(forType: .string) == "# Title\n\n**Bold**")
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType(MarkdownPasteRules.markdownPasteboardTypeIdentifiers[0])) == "# Title\n\n**Bold**")

        pasteboard.clearContents()
        pasteboard.setString("  Exact\n\tText  ", forType: .string)
        pasteboard.setString("<h1>Rendered</h1>", forType: .html)
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        #expect(textView.performKeyEquivalent(with: pastePlainEvent))
        #expect(textView.string == "  Exact\n\tText  ")

        pasteboard.clearContents()
        if let previousString {
            pasteboard.setString(previousString, forType: .string)
        }
    }

    @MainActor
    @Test func appKitSwitchingSourceToWysiwygProjectsSelection() throws {
        let storageText = "# [[Node|alias]] and **bold**"
        var boundText = storageText
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .source)
        let sourceState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .source)
        coordinator.displayState = sourceState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = sourceState.display
        // The alias is the part a rendered `[[Node|alias]]` shows.
        textView.setSelectedRange((storageText as NSString).range(of: "alias"))
        coordinator.textView = textView

        let sourceSelection = sourceState.storageRange(forDisplayRange: textView.selectedRange())
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.rebuildTextStorageAndStyle(textView, from: storageText)
        let wysiwygState = try #require(coordinator.displayState)
        let displaySelection = wysiwygState.displayRange(forStorageRange: sourceSelection)
        textView.setSelectedRange(displaySelection)

        #expect(textView.string == "alias and bold")
        #expect((textView.string as NSString).substring(with: textView.selectedRange()) == "alias")
    }

    @MainActor
    @Test func appKitSourceTypingUsesCoreBlockBoundaryRulesForMermaid() throws {
        var storageText = """
        ```mermaid
        graph TD
        A --> B
        ```
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let textView = NSTextView()
        textView.string = storageText
        let end = (storageText as NSString).length
        textView.setSelectedRange(NSRange(location: end, length: 0))
        coordinator.textView = textView

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "x"
        )

        #expect(!shouldProceed)
        #expect(textView.string.hasSuffix("```\nx"))
        #expect(textView.selectedRange().location == end + 2)
    }

    @MainActor
    @Test func appKitTableEditNotificationAppliesCommand() throws {
        var storageText = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Count"))
        coordinator.textView = textView

        coordinator.handleTableEditNotification(Notification(
            name: Notification.Name("table.edit"),
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.alignColumnCenter.rawValue
            ]
        ))

        #expect(storageText.contains("| :--- | :---: |"))
        #expect(textView.string == MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg).display)
    }

    @MainActor
    @Test func appKitTableEditNotificationAppliesResizeCommand() throws {
        var storageText = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "A"))
        coordinator.textView = textView

        coordinator.handleTableEditNotification(Notification(
            name: Notification.Name("table.edit"),
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.resizeTable.rawValue,
                MarkdownTableEditingRules.columnCountUserInfoKey: 3,
                MarkdownTableEditingRules.bodyRowCountUserInfoKey: 2
            ]
        ))

        #expect(storageText.contains("| Name | Count |  |"))
        #expect(storageText.contains("| A | 1 |  |"))
        #expect(storageText.contains("|  |  |  |"))
    }

    @MainActor
    @Test func appKitTableEditNotificationShowsTableSource() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "A"))
        coordinator.textView = textView

        coordinator.handleTableEditNotification(Notification(
            name: Notification.Name("table.edit"),
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.showSource.rawValue
            ]
        ))

        #expect(storageText.contains("| Name | Count |"))
        #expect(textView.string.contains("| Name | Count |"))
        #expect(textView.string.contains("| --- | --- |"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == false)
        if case .editing(.wholeTableSourceEditing(let tableRange)) = coordinator.wysiwygInteractionState {
            #expect(tableRange.location == 0)
        } else {
            Issue.record("Expected whole-table source editing state")
        }
    }

    @MainActor
    @Test func appKitWysiwygKeyboardTableCellEditingDoesNotRevealWholeTableSource() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | **A** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        let cellRange = (state.display as NSString).range(of: "A")
        try #require(cellRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: cellRange.location, length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView
        coordinator.selectionEntryOrigin = .keyboard

        let handled = coordinator.activateWYSIWYGTableCellSourceEditing(in: textView)

        #expect(handled)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == true)
        #expect(coordinator.displayState?.sourceRevealRanges.isEmpty == false)
        #expect(textView.string.contains("**A**"))
        #expect(!textView.string.contains("| --- | --- |"))
        if case .editing(.tableCellEditing(let tableRange, let editedCellRange)) = coordinator.wysiwygInteractionState {
            #expect(tableRange.location == 0)
            #expect(editedCellRange.length >= 0)
        } else {
            Issue.record("Expected table-cell editing state")
        }
    }

    @MainActor
    @Test func appKitWysiwygInteractionStateTransitionMatrixMatchesEditingModel() throws {
        var storageText = """
        Before **bold** after

        | Name | Count |
        | --- | --- |
        | **data** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let strongNode = try #require(parsed.markup.descendants(includingSelf: true).first { $0.kind == MarkdownMarkupKind.strong })
        let dataRange = (storageText as NSString).range(of: "**data**")
        try #require(dataRange.location != NSNotFound)
        let tableContext = try #require(MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: dataRange
        ))
        let beforeSelection = NSRange(location: 1, length: 0)
        let strongSelection = NSRange(location: strongNode.contentRange?.location ?? strongNode.range.location, length: 0)
        let tableSelection = NSRange(location: dataRange.location + 2, length: 0)

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: beforeSelection,
            sourceSelection: beforeSelection,
            parsed: parsed,
            reason: .pointerClick,
            entryOrigin: .pointer
        ) == .viewing)

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: strongSelection,
            sourceSelection: strongSelection,
            parsed: parsed,
            reason: .keyboardInput,
            entryOrigin: .keyboard
        ) == .editing(.nonTableEditing(targetRange: strongNode.range)))

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: NSRange(location: strongSelection.location, length: 2),
            sourceSelection: NSRange(location: strongSelection.location, length: 2),
            parsed: parsed,
            reason: .shiftSelection,
            entryOrigin: .keyboard
        ) == .editing(.nonTableSelection(selectionRange: NSRange(location: strongSelection.location, length: 2))))

        if case .editing(.tableSelection(let tableRange, _)) = coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: tableSelection,
            sourceSelection: tableSelection,
            parsed: parsed,
            reason: .pointerClick,
            entryOrigin: .pointer
        ) {
            #expect(tableRange == tableContext.tableRange)
        } else {
            Issue.record("Expected pointer table selection state")
        }

        if case .editing(.tableCellEditing(let tableRange, let cellRange)) = coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: tableSelection,
            sourceSelection: tableSelection,
            parsed: parsed,
            reason: .keyboardInput,
            entryOrigin: .keyboard
        ) {
            #expect(tableRange == tableContext.tableRange)
            #expect(NSIntersectionRange(cellRange, dataRange).length > 0)
        } else {
            Issue.record("Expected keyboard table cell editing state")
        }

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: tableSelection,
            sourceSelection: tableSelection,
            parsed: parsed,
            reason: .wholeTableSourceCommand,
            entryOrigin: .explicitCommand
        ) == .editing(.wholeTableSourceEditing(tableRange: tableContext.tableRange)))

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: tableSelection,
            sourceSelection: tableSelection,
            parsed: parsed,
            reason: .escape,
            entryOrigin: .keyboard
        ) == .viewing)

        #expect(coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: tableSelection,
            sourceSelection: tableSelection,
            parsed: parsed,
            reason: .focusLoss,
            entryOrigin: .programmatic
        ) == .viewing)
    }

    @MainActor
    @Test func appKitWysiwygTableCellSourceRevealOnlyExpandsCurrentCellContent() throws {
        let storageText = """
        | Name | Count |
        | --- | --- |
        | **data** | 1 |
        """
        let cellSourceRange = (storageText as NSString).range(of: "**data**")
        try #require(cellSourceRange.location != NSNotFound)

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [cellSourceRange]
        )

        #expect(state.display.contains("**data**"))
        #expect(!state.display.contains("| --- | --- |"))
        #expect(!state.display.contains("| Name | Count |"))
        #expect(state.sourceRevealTokenIndices.isEmpty)
        #expect(state.sourceRevealRanges == [cellSourceRange])
    }

    @MainActor
    @Test func appKitTableCellSourceEditingUsesSelectionContextAtTableEndBoundary() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        | left | zz |
        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let lastCellRange = (storageText as NSString).range(of: "zz")
        try #require(lastCellRange.location != NSNotFound)
        let tableContext = try #require(MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: lastCellRange
        ))
        let renderedState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = renderedState

        let textView = NSTextView()
        textView.string = renderedState.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let tableEndSelection = NSRange(location: NSMaxRange(tableContext.tableRange), length: 0)
        textView.setSelectedRange(renderedState.displayRange(forStorageRange: tableEndSelection))

        let handled = coordinator.activateWYSIWYGTableCellSourceEditing(
            tableRange: tableContext.tableRange,
            sourceSelection: tableEndSelection,
            in: textView
        )

        #expect(handled)
        if case .editing(.tableCellEditing(let tableRange, let cellRange)) = coordinator.wysiwygInteractionState {
            #expect(tableRange == tableContext.tableRange)
            #expect(cellRange == lastCellRange)
        } else {
            Issue.record("Expected table end boundary to activate the nearest last cell")
        }
    }

    @MainActor
    @Test func appKitTableCellSourceSelectionKeepsInstalledRevealDisplayStable() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        | left | zz |
        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let lastCellRange = (storageText as NSString).range(of: "zz")
        try #require(lastCellRange.location != NSNotFound)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [lastCellRange]
        )
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: state.displayRange(forStorageRange: NSRange(location: lastCellRange.location, length: 0))
        )

        let targetSelection = NSRange(location: lastCellRange.location, length: 0)
        let handled = coordinator.applyWYSIWYGSourceSelection(
            targetSelection,
            entryOrigin: .keyboard,
            to: textView
        )

        #expect(handled)
        #expect(textView.string == state.display)
        #expect(coordinator.displayState?.display == state.display)
        #expect(coordinator.displayState?.sourceRevealRanges == [lastCellRange])
        #expect(coordinator.editorSession.state.selection.storageRange == targetSelection)
    }

    @MainActor
    @Test func appKitTableCellLeftArrowAtCellStartMovesToPreviousVisibleCell() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let nsSource = storageText as NSString
        let previousCellRange = nsSource.range(of: "one")
        let currentCellRange = nsSource.range(of: "two")
        try #require(previousCellRange.location != NSNotFound)
        try #require(currentCellRange.location != NSNotFound)

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [currentCellRange]
        )
        coordinator.displayState = state
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let initialDisplayRange = state.displayRange(forStorageRange: NSRange(location: currentCellRange.location, length: 0))
        let initialDisplaySelection = NSRange(location: initialDisplayRange.location, length: 0)
        textView.setSelectedRange(initialDisplaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialDisplaySelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveLeft(_:)))

        #expect(handled)
        #expect(coordinator.editorSession.state.selection.storageRange.location == NSMaxRange(previousCellRange))
        #expect(coordinator.displayState?.sourceRevealRanges == [previousCellRange])
        #expect(textView.selectedRange() != initialDisplaySelection)
    }

    @MainActor
    @Test func appKitTableCellRightArrowAtCellEndMovesToNextVisibleCell() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let nsSource = storageText as NSString
        let currentCellRange = nsSource.range(of: "one")
        let nextCellRange = nsSource.range(of: "two")
        try #require(currentCellRange.location != NSNotFound)
        try #require(nextCellRange.location != NSNotFound)

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [currentCellRange]
        )
        coordinator.displayState = state
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let initialDisplayRange = state.displayRange(forStorageRange: NSRange(location: NSMaxRange(currentCellRange), length: 0))
        let initialDisplaySelection = NSRange(location: initialDisplayRange.location, length: 0)
        textView.setSelectedRange(initialDisplaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialDisplaySelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveRight(_:)))

        #expect(handled)
        #expect(coordinator.editorSession.state.selection.storageRange.location == nextCellRange.location)
        #expect(coordinator.displayState?.sourceRevealRanges == [nextCellRange])
        #expect(textView.selectedRange() != initialDisplaySelection)
    }

    @MainActor
    @Test func appKitTableCellRightArrowAtTableEndMovesAfterTable() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let nsSource = storageText as NSString
        let lastCellRange = nsSource.range(of: "two")
        try #require(lastCellRange.location != NSNotFound)
        let parsed = coordinator.parsedDocument(for: storageText)
        let tableContext = try #require(MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: lastCellRange
        ))

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [lastCellRange]
        )
        coordinator.displayState = state
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let tableEndSelection = NSRange(location: NSMaxRange(tableContext.tableRange), length: 0)
        let initialDisplaySelection = state.displayRange(forStorageRange: tableEndSelection)
        textView.setSelectedRange(initialDisplaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialDisplaySelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveRight(_:)))

        #expect(handled)
        let expectedSourceLocation = min(nsSource.length, NSMaxRange(tableContext.tableRange) + 1)
        #expect(coordinator.editorSession.state.selection.storageRange.location == expectedSourceLocation)
        let finalState = try #require(coordinator.displayState)
        let expectedDisplaySelection = finalState.displayRange(
            forStorageRange: NSRange(location: expectedSourceLocation, length: 0)
        )
        #expect(textView.selectedRange() == expectedDisplaySelection)
        #expect(textView.selectedRange() != initialDisplaySelection)
    }

    @MainActor
    @Test func appKitTableCellLeftArrowAtTableEndMovesIntoVisibleCellContent() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | one | two |
        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let nsSource = storageText as NSString
        let lastCellRange = nsSource.range(of: "two")
        try #require(lastCellRange.location != NSNotFound)
        let parsed = coordinator.parsedDocument(for: storageText)
        let tableContext = try #require(MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: lastCellRange
        ))

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [lastCellRange]
        )
        coordinator.displayState = state
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let tableEndSelection = NSRange(location: NSMaxRange(tableContext.tableRange), length: 0)
        let initialDisplaySelection = state.displayRange(forStorageRange: tableEndSelection)
        textView.setSelectedRange(initialDisplaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialDisplaySelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveLeft(_:)))

        #expect(handled)
        let expectedSourceLocation = max(lastCellRange.location, NSMaxRange(lastCellRange) - 1)
        #expect(coordinator.editorSession.state.selection.storageRange.location == expectedSourceLocation)
        let expectedDisplaySelection = state.displayRange(
            forStorageRange: NSRange(location: expectedSourceLocation, length: 0)
        )
        #expect(textView.selectedRange() == expectedDisplaySelection)
        #expect(textView.selectedRange() != initialDisplaySelection)
    }

    @MainActor
    @Test func appKitWysiwygTableSelectionEmptyPlanClearsStaleSuppression() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | data | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let tableContext = try #require(MarkdownTableEditingRules.context(
            in: parsed.document,
            selectedRange: (storageText as NSString).range(of: "data")
        ))
        coordinator.displayState = MarkdownDisplayState(
            mode: .wysiwyg,
            storage: storageText,
            display: storageText,
            segments: [],
            sourcePreviewSuppressedTokenIndices: [42]
        )
        coordinator.setWYSIWYGInteractionState(
            .editing(.tableSelection(
                tableRange: tableContext.tableRange,
                selectionRange: NSRange(location: tableContext.tableRange.location, length: 0)
            )),
            reason: .pointerClick
        )

        let plan = coordinator.currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: []
        )

        #expect(plan.sourceRevealRanges.isEmpty)
        #expect(plan.sourceRevealTokenIndices.isEmpty)
        #expect(plan.sourcePreviewSuppressedTokenIndices.isEmpty)
    }

    @MainActor
    @Test func appKitKeyboardDebugFieldsIncludeRecordedSelectorAndKey() throws {
        var storageText = "Text"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.lastKeyboardCommandSelectorName = NSStringFromSelector(#selector(NSResponder.moveLeft(_:)))
        coordinator.lastKeyboardCommandKeyCode = 123
        coordinator.lastKeyboardCommandCharacters = "\u{F702}"
        coordinator.lastKeyboardCommandRecordedAt = CFAbsoluteTimeGetCurrent()

        let fields = coordinator.keyboardEventDebugFields(event: nil)

        #expect(fields.contains("selector=moveLeft:"))
        #expect(fields.contains("commandKeyCode=123"))
        #expect(fields.contains("commandChars=U+F702"))
    }

    @MainActor
    @Test func appKitPlainTypingFastPathAppliesInsideTableCellSourceReveal() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | **data** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let renderedState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = renderedState

        let textView = NSTextView()
        textView.string = renderedState.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let dataDisplayRange = (renderedState.display as NSString).range(of: "data")
        try #require(dataDisplayRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: dataDisplayRange.location + dataDisplayRange.length, length: 0))
        coordinator.selectionEntryOrigin = .keyboard

        let activated = coordinator.activateWYSIWYGTableCellSourceEditing(in: textView)
        #expect(activated)
        let sourceDisplayRange = (textView.string as NSString).range(of: "data")
        try #require(sourceDisplayRange.location != NSNotFound)
        let insertLocation = sourceDisplayRange.location + sourceDisplayRange.length
        textView.setSelectedRange(NSRange(location: insertLocation, length: 0))

        let handled = coordinator.tryApplyPlainTypingFastPath(
            textView: textView,
            affectedDisplayRange: NSRange(location: insertLocation, length: 0),
            replacement: "x"
        )

        #expect(handled)
        #expect(coordinator.pendingPlainTypingBatch != nil)
        #expect(textView.string.contains("**datax**"))
        #expect(storageText.contains("**datax**"))
        if case .editing(.tableCellEditing) = coordinator.wysiwygInteractionState {
            // Expected state.
        } else {
            Issue.record("Expected plain typing to preserve table cell editing state")
        }
    }

    @MainActor
    @Test func appKitWysiwygNonTableEditingDisplayPlanRevealsParagraphRange() throws {
        var storageText = "Before **bold** after\nNext"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let sourceSelection = NSRange(location: 2, length: 0)

        let nextState = coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: sourceSelection,
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: .keyboardInput,
            entryOrigin: .keyboard
        )
        let targetRange = (storageText as NSString).lineRange(for: sourceSelection)
        #expect(nextState == .editing(.nonTableEditing(targetRange: targetRange)))

        let plan = coordinator.currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: []
        )
        #expect(plan.sourceRevealRanges == [targetRange])
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices
        )

        #expect(displayState.display.contains("**bold**"))
        let snapshot = coordinator.currentWYSIWYGDebugSnapshot(
            sourceSelection: sourceSelection,
            parsed: parsed,
            entryOrigin: .keyboard
        )
        #expect(snapshot.interactionState.contains("nonTableEditing"))
        #expect(snapshot.derivedDisplayState.contains("sourceReveal"))
    }

    @MainActor
    @Test func appKitWysiwygDoubleClickActivatesNonTableSourceReveal() throws {
        var storageText = "Before **bold** after"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let displayRange = (state.display as NSString).range(of: "bold")
        try #require(displayRange.location != NSNotFound)

        let handled = coordinator.activateWYSIWYGDoubleClickEditing(
            atDisplayLocation: displayRange.location + 1,
            in: textView
        )

        #expect(handled)
        #expect(textView.string.contains("**bold**"))
        #expect(coordinator.displayState?.sourceRevealRanges.isEmpty == false)
        if case .editing(.nonTableEditing(let targetRange)) = coordinator.wysiwygInteractionState {
            let parsed = coordinator.parsedDocument(for: storageText)
            let strongNode = try #require(parsed.markup.descendants(includingSelf: true).first { $0.kind == MarkdownMarkupKind.strong })
            #expect(targetRange == strongNode.range)
        } else {
            Issue.record("Expected double-click non-table editing state")
        }
    }

    @MainActor
    @Test func appKitWysiwygEscapeCollapsesEditingStateToRenderedViewing() throws {
        var storageText = "Before **bold** after"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let strongNode = try #require(parsed.markup.descendants(includingSelf: true).first { $0.kind == MarkdownMarkupKind.strong })
        coordinator.setWYSIWYGInteractionState(
            .editing(.nonTableEditing(targetRange: strongNode.range)),
            reason: .keyboardInput
        )
        let plan = coordinator.currentWYSIWYGStateDisplayPlan(
            parsed: parsed,
            activeTokenIndices: []
        )
        let sourceRevealState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices
        )
        coordinator.displayState = sourceRevealState
        let textView = NSTextView()
        textView.string = sourceRevealState.display
        textView.setSelectedRange(NSRange(location: min(10, (sourceRevealState.display as NSString).length), length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView

        let collapsed = coordinator.collapseWYSIWYGEditingState(reason: .escape, textView: textView)

        #expect(collapsed)
        #expect(coordinator.wysiwygInteractionState == .viewing)
        #expect(coordinator.displayState?.sourceRevealRanges.isEmpty == true)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == true)
        #expect(!textView.string.contains("**bold**"))
    }

    @MainActor
    @Test func appKitWysiwygDebugSnapshotExposesStateTransitionFields() throws {
        var storageText = "Before **bold** after"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let strongNode = try #require(parsed.markup.descendants(includingSelf: true).first { $0.kind == MarkdownMarkupKind.strong })
        let sourceSelection = NSRange(location: strongNode.range.location + 2, length: 0)
        coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: NSRange(location: 8, length: 0),
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: .keyboardInput,
            entryOrigin: .keyboard
        )

        let snapshot = coordinator.currentWYSIWYGDebugSnapshot(
            sourceSelection: sourceSelection,
            parsed: parsed,
            entryOrigin: .keyboard
        )

        #expect(snapshot.interactionState.contains("nonTableEditing"))
        #expect(snapshot.editState.contains("nonTableEditing"))
        #expect(snapshot.derivedDisplayState.contains("sourceReveal"))
        #expect(snapshot.transitionReason == "keyboardInput")
        #expect(snapshot.selectionEntryOrigin == "keyboard")
    }

    @MainActor
    @Test func appKitWysiwygDebugFieldsExposeRenderedTableLayoutState() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | **data** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let tableNode = try #require(parsed.markup.descendants(includingSelf: true).first {
            if case .table = $0.kind { return true }
            return false
        })
        let cellRange = (storageText as NSString).range(of: "**data**")
        try #require(cellRange.location != NSNotFound)
        coordinator.setWYSIWYGInteractionState(
            .editing(.tableCellEditing(tableRange: tableNode.range, cellRange: cellRange)),
            reason: .keyboardInput
        )
        let plan = coordinator.currentWYSIWYGStateDisplayPlan(parsed: parsed, activeTokenIndices: [])
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: plan.activeTokenIndices,
            sourceRevealTokenIndices: plan.sourceRevealTokenIndices,
            sourceRevealRanges: plan.sourceRevealRanges,
            sourcePreviewSuppressedTokenIndices: plan.sourcePreviewSuppressedTokenIndices
        )
        coordinator.displayState = displayState

        _ = try makeRenderedTableNativeTextViewFixture(
            state: displayState,
            coordinator: coordinator
        )

        let debugFields = coordinator.wysiwygDebugFields(
            sourceSelection: NSRange(location: cellRange.location + 2, length: 0),
            parsed: parsed,
            plan: plan
        )

        #expect(debugFields.contains("tableDisplayMode=structuredEdit"))
        #expect(debugFields.contains("cellDisplayMode=cellSourceReveal"))
        #expect(debugFields.contains("tableRange=(\(tableNode.range.location),\(tableNode.range.length))"))
        #expect(debugFields.contains("cellRange=(\(cellRange.location),\(cellRange.length))"))
        #expect(debugFields.contains("layoutRowCount=2"))
        #expect(debugFields.contains("layoutCellCount=4"))
        #expect(debugFields.contains("layoutColumnCount=2"))
        #expect(debugFields.contains("cellSourceRevealCount=1"))
        #expect(debugFields.contains("cellLineFragmentCount="))
    }

    @MainActor
    @Test func appKitWysiwygTableCellNewlineInsertsSoftBreak() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | A | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let displayRange = (state.display as NSString).range(of: "A")
        try #require(displayRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(displayRange), length: 0))

        let handled = coordinator.handleNewlineCommand(in: textView)

        #expect(handled)
        #expect(storageText.contains("A<br>"))
        #expect(coordinator.displayState?.storage == storageText)
        let editingState = try #require(coordinator.displayState)
        #expect(editingState.sourceRevealRanges.isEmpty == false)
        let renderedState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        let renderedStorage = NSTextStorage(string: renderedState.display)
        let fullRange = NSRange(location: 0, length: renderedStorage.length)
        renderedStorage.setAttributes([
            .font: NSFont.systemFont(ofSize: 14),
            .foregroundColor: NSColor.textColor
        ], range: fullRange)
        for styledRange in MarkdownStyler.styleAttributes(
            text: renderedState.display,
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: renderedState,
            configuration: MarkdownEditorConfiguration(editingMode: .wysiwyg)
        ) {
            renderedStorage.addAttributes(styledRange.attributes, range: styledRange.range)
        }
        let tableRows = RenderedTableLayout.rows(in: renderedStorage)
        #expect(tableRows.contains { $0.hasSoftBreak })
        #expect(coordinator.wysiwygInteractionState.description.contains("tableCellEditing"))
        #expect(coordinator.wysiwygRenderedTableLayoutDebugFields().contains("tableDisplayMode=structuredEdit"))
    }

    @MainActor
    @Test func appKitWysiwygTableCellTabMovesToNextCell() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | A | 1 |
        """
        let originalStorageText = storageText
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let source = storageText as NSString
        let firstCellRange = source.range(of: "A")
        let nextCellRange = source.range(of: "1")
        try #require(firstCellRange.location != NSNotFound)
        try #require(nextCellRange.location != NSNotFound)
        let displayRange = state.displayRange(forStorageRange: firstCellRange)
        textView.setSelectedRange(displayRange)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: displayRange
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertTab(_:)))

        #expect(handled)
        #expect(storageText == originalStorageText)
        #expect(coordinator.editorSession.state.selection.storageRange == nextCellRange)
        #expect(coordinator.displayState?.sourceRevealRanges.isEmpty == true)
        #expect(coordinator.wysiwygInteractionState.description.contains("tableSelection"))
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Tab navigation must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygTableCellBacktabMovesToPreviousCell() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | A | 1 |
        """
        let originalStorageText = storageText
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let source = storageText as NSString
        let previousCellRange = source.range(of: "A")
        let currentCellRange = source.range(of: "1")
        try #require(previousCellRange.location != NSNotFound)
        try #require(currentCellRange.location != NSNotFound)
        let displayRange = state.displayRange(forStorageRange: currentCellRange)
        textView.setSelectedRange(displayRange)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: displayRange
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertBacktab(_:)))

        #expect(handled)
        #expect(storageText == originalStorageText)
        #expect(coordinator.editorSession.state.selection.storageRange == previousCellRange)
        #expect(coordinator.displayState?.sourceRevealRanges.isEmpty == true)
        #expect(coordinator.wysiwygInteractionState.description.contains("tableSelection"))
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Backtab navigation must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygTableCellMoveDownUsesRenderedLayoutForSameColumn() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | alpha | one |
        | beta | two |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let source = storageText as NSString
        let currentCellRange = source.range(of: "one")
        let targetCellRange = source.range(of: "two")
        try #require(currentCellRange.location != NSNotFound)
        try #require(targetCellRange.location != NSNotFound)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [currentCellRange]
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: state,
            coordinator: coordinator
        )
        let sourceSelection = NSRange(location: NSMaxRange(currentCellRange), length: 0)
        let displaySelection = state.displayRange(forStorageRange: sourceSelection)
        fixture.textView.setSelectedRange(displaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: displaySelection
        )

        let handled = coordinator.textView(fixture.textView, doCommandBy: #selector(NSResponder.moveDown(_:)))

        #expect(handled)
        #expect(coordinator.editorSession.state.selection.storageRange.location == NSMaxRange(targetCellRange))
        #expect(coordinator.displayState?.sourceRevealRanges == [targetCellRange])
        #expect(coordinator.wysiwygInteractionState.description.contains("tableCellEditing"))
    }

    @MainActor
    @Test func appKitWysiwygTableCellVerticalArrowsCrossWrappedCellLinesBeforeChangingRow() throws {
        var storageText = """
        | Name | Note |
        | :--- | --- |
        | short | n1 |
        | a longer cell that wraps inside its column | n2 |
        | tail | n3 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let source = storageText as NSString
        let wrappedCellRange = source.range(of: "a longer cell that wraps inside its column")
        let aboveCellRange = source.range(of: "short")
        let belowCellRange = source.range(of: "tail")
        try #require(wrappedCellRange.location != NSNotFound)
        try #require(aboveCellRange.location != NSNotFound)
        try #require(belowCellRange.location != NSNotFound)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [wrappedCellRange]
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: state,
            coordinator: coordinator
        )
        func selectSourceLocation(_ location: Int) {
            let displaySelection = state.displayRange(forStorageRange: NSRange(location: location, length: 0))
            fixture.textView.setSelectedRange(displaySelection)
            coordinator.syncEditorSession(
                storageText: storageText,
                displayState: state,
                displaySelection: displaySelection
            )
        }
        func move(_ command: Selector) -> Int {
            _ = coordinator.textView(fixture.textView, doCommandBy: command)
            return coordinator.editorSession.state.selection.storageRange.location
        }

        let cellFrame = try #require(coordinator.renderedTableLayouts(intersecting: nil, in: fixture.textView)
            .flatMap(\.rowFrames)
            .flatMap(\.cellFrames)
            .first { $0.cell.sourceRange == wrappedCellRange })
        let lines = cellFrame.cell.lineFragments
        try #require(lines.count >= 2)
        let secondLineStart = try #require(RenderedTableLayout.sourceLocation(
            forContentOffset: lines[1].characterRange.location,
            in: cellFrame.cell,
            sourceText: storageText
        ))

        // Down from the first line of the wrapped cell stays inside that cell,
        // on its next line, instead of jumping to the row below.
        selectSourceLocation(wrappedCellRange.location)
        let afterFirstDown = move(#selector(NSResponder.moveDown(_:)))
        #expect(afterFirstDown >= secondLineStart)
        #expect(afterFirstDown < NSMaxRange(wrappedCellRange))
        #expect(coordinator.displayState?.sourceRevealRanges == [wrappedCellRange])
        #expect(coordinator.wysiwygInteractionState.description.contains("tableCellEditing"))

        // Only once the caret is on the cell's last line does it change row.
        var location = afterFirstDown
        var steps = 0
        while location < NSMaxRange(wrappedCellRange), steps <= lines.count {
            location = move(#selector(NSResponder.moveDown(_:)))
            steps += 1
        }
        #expect(location == belowCellRange.location)
        #expect(coordinator.displayState?.sourceRevealRanges == [belowCellRange])

        // Up from the row below comes back into the cell and crosses its lines
        // one at a time before leaving it for the row above.
        let afterUp = move(#selector(NSResponder.moveUp(_:)))
        #expect(afterUp >= secondLineStart)
        #expect(afterUp < NSMaxRange(wrappedCellRange))
        var upLocation = afterUp
        var upSteps = 0
        while upLocation >= secondLineStart, upSteps <= lines.count {
            upLocation = move(#selector(NSResponder.moveUp(_:)))
            upSteps += 1
        }
        #expect(upLocation >= wrappedCellRange.location)
        #expect(move(#selector(NSResponder.moveUp(_:))) == aboveCellRange.location)
    }

    @MainActor
    @Test func appKitWysiwygRightArrowLeavingRevealedInlineSpanAdvancesOneSourceCharacter() throws {
        var storageText = "Before.\n\nStart **bold** mid end.\n\nAfter."
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let source = storageText as NSString
        let boldRange = source.range(of: "**bold**")
        try #require(boldRange.location != NSNotFound)
        let boldEnd = NSMaxRange(boldRange)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [boldRange]
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let initialSelection = state.displayRange(forStorageRange: NSRange(location: boldEnd, length: 0))
        textView.setSelectedRange(initialSelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialSelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveRight(_:)))
        // The text view reports the selection change that the move made.
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(handled)
        let finalState = try #require(coordinator.displayState)
        let sourceSelection = finalState.storageRange(forDisplayRange: textView.selectedRange())
        #expect(sourceSelection == NSRange(location: boldEnd + 1, length: 0))
        #expect(textView.selectedRange() == finalState.displayRange(forStorageRange: sourceSelection))
    }

    @MainActor
    @Test func appKitWysiwygLeftArrowEnteringCollapsedWikiLinkStopsAfterClosingBrackets() throws {
        var storageText = "Before.\n\nSee [[wiki target|Alias]] now.\n\nAfter."
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let source = storageText as NSString
        let wikiRange = source.range(of: "[[wiki target|Alias]]")
        try #require(wikiRange.location != NSNotFound)
        let wikiEnd = NSMaxRange(wikiRange)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText
        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let initialSelection = state.displayRange(forStorageRange: NSRange(location: wikiEnd + 1, length: 0))
        textView.setSelectedRange(initialSelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: initialSelection
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveLeft(_:)))
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(handled)
        let finalState = try #require(coordinator.displayState)
        let sourceSelection = finalState.storageRange(forDisplayRange: textView.selectedRange())
        #expect(sourceSelection == NSRange(location: wikiEnd, length: 0))
        #expect(textView.string.contains("[[wiki target|Alias]]"))
    }

    @MainActor
    @Test func appKitWysiwygTableCellMoveUpUsesRenderedLayoutForSameColumn() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | alpha | one |
        | beta | two |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let source = storageText as NSString
        let targetCellRange = source.range(of: "one")
        let currentCellRange = source.range(of: "two")
        try #require(targetCellRange.location != NSNotFound)
        try #require(currentCellRange.location != NSNotFound)
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [currentCellRange]
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText
        let fixture = try makeRenderedTableNativeTextViewFixture(
            state: state,
            coordinator: coordinator
        )
        let sourceSelection = NSRange(location: currentCellRange.location, length: 0)
        let displaySelection = state.displayRange(forStorageRange: sourceSelection)
        fixture.textView.setSelectedRange(displaySelection)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: displaySelection
        )

        let handled = coordinator.textView(fixture.textView, doCommandBy: #selector(NSResponder.moveUp(_:)))

        #expect(handled)
        #expect(coordinator.editorSession.state.selection.storageRange.location == targetCellRange.location)
        #expect(coordinator.displayState?.sourceRevealRanges == [targetCellRange])
        #expect(coordinator.wysiwygInteractionState.description.contains("tableCellEditing"))
    }

    @MainActor
    @Test func appKitWysiwygTableCellTabAtLastCellAppendsRow() throws {
        var storageText = """
        | Name | Value |
        | --- | --- |
        | A | 1 |
        """
        let originalSource = storageText as NSString
        let bodyRowRange = originalSource.range(of: "| A | 1 |")
        let lastCellRange = originalSource.range(of: "1")
        try #require(bodyRowRange.location != NSNotFound)
        try #require(lastCellRange.location != NSNotFound)
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let displayRange = state.displayRange(forStorageRange: lastCellRange)
        textView.setSelectedRange(displayRange)
        coordinator.syncEditorSession(
            storageText: storageText,
            displayState: state,
            displaySelection: displayRange
        )

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertTab(_:)))

        #expect(handled)
        #expect(storageText.contains("\n|  |  |"))
        #expect(coordinator.editorSession.state.sourceText == storageText)
        #expect(coordinator.editorSession.state.selection.storageRange == NSRange(
            location: NSMaxRange(bodyRowRange) + 4,
            length: 0
        ))
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Tab navigation must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygSourceRevealPolicySeparatesPointerAndExplicitSourceBlockActivation() throws {
        var storageText = """
        Before

        ```swift
        let sample = "code"
        ```
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let codeNode = try #require(parsed.markup.descendants(includingSelf: true).first { node in
            if case .codeBlock = node.kind { return true }
            return false
        })

        coordinator.setWYSIWYGInteractionState(
            WYSIWYGInteractionState.viewing,
            reason: WYSIWYGEditingTransitionReason.pointerClick
        )
        #expect(coordinator.sourceRevealPolicy(
            for: codeNode,
            entryOrigin: NativeTextViewCoordinator.SelectionEntryOrigin.pointer
        ) == .rendered)

        coordinator.setWYSIWYGInteractionState(
            WYSIWYGInteractionState.editing(WYSIWYGEditState.nonTableEditing(targetRange: codeNode.range)),
            reason: WYSIWYGEditingTransitionReason.sourceBlockActivation
        )
        #expect(coordinator.sourceRevealPolicy(
            for: codeNode,
            entryOrigin: NativeTextViewCoordinator.SelectionEntryOrigin.pointer
        ) == .sourceReveal)
    }

    @MainActor
    @Test func appKitWysiwygPointerClickKeepsAtomBlocksRenderedEvenWithStaleRevealRange() throws {
        var storageText = "Before\n\n![Lifecycle image](https://example.com/image.png \"Lifecycle image\")\n\n***\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let imageNode = try #require(parsed.markup.descendants(includingSelf: true).first { node in
            switch node.kind {
            case .image:
                return true
            default:
                return false
            }
        })
        let horizontalRuleNode = try #require(parsed.markup.descendants(includingSelf: true).first { node in
            switch node.kind {
            case .thematicBreak:
                return true
            default:
                return false
            }
        })
        coordinator.displayState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [imageNode.range, horizontalRuleNode.range],
            configuration: coordinator.configuration.coreConfiguration
        )
        for node in [imageNode, horizontalRuleNode] {
            coordinator.setWYSIWYGInteractionState(
                WYSIWYGInteractionState.viewing,
                reason: WYSIWYGEditingTransitionReason.programmatic
            )

            let next = coordinator.transitionWYSIWYGInteractionState(
                sourceText: storageText,
                displaySelection: NSRange(location: node.range.location, length: 0),
                sourceSelection: NSRange(location: node.range.location, length: 0),
                parsed: parsed,
                reason: WYSIWYGEditingTransitionReason.pointerClick,
                entryOrigin: NativeTextViewCoordinator.SelectionEntryOrigin.pointer
            )

            #expect(next == .viewing)
        }
    }

    @MainActor
    @Test func appKitWysiwygKeyboardInlineSpanEntersSourceRevealState() throws {
        var storageText = "Before **bold** after"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let strongNode = try #require(parsed.markup.descendants(includingSelf: true).first { $0.kind == MarkdownMarkupKind.strong })
        let sourceSelection = NSRange(location: strongNode.contentRange?.location ?? strongNode.range.location + 2, length: 0)

        coordinator.transitionWYSIWYGInteractionState(
            sourceText: storageText,
            displaySelection: NSRange(location: 8, length: 0),
            sourceSelection: sourceSelection,
            parsed: parsed,
            reason: WYSIWYGEditingTransitionReason.keyboardInput,
            entryOrigin: NativeTextViewCoordinator.SelectionEntryOrigin.keyboard
        )

        #expect(coordinator.sourceRevealPolicy(
            for: strongNode,
            entryOrigin: NativeTextViewCoordinator.SelectionEntryOrigin.keyboard
        ) == .sourceReveal)
    }

    @MainActor
    @Test func appKitExposesTableToolbarOverlay() throws {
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
    @Test func appKitCoordinatorReportsTableSelectionForToolbar() throws {
        var storageText = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        var reportedSelection: TableSelection?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.onTableSelectionChange = { reportedSelection = $0 }

        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 160))
        let textView = NativeTextView(usingTextLayoutManager: true)
        let font = NSFont.systemFont(ofSize: 14)
        textView.baseFont = font
        textView.font = font
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        let textLayoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(textLayoutManager)
        textView.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        textView.string = state.display
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)
        let fullRange = NSRange(location: 0, length: (state.display as NSString).length)
        textView.textStorage?.setAttributes(
            [
                .font: font,
                .foregroundColor: NSColor.textColor
            ],
            range: fullRange
        )
        let styledRanges = MarkdownStyler.styleAttributes(
            text: state.display,
            fontName: font.fontName,
            fontSize: font.pointSize,
            layoutBridge: bridge,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: state,
            configuration: coordinator.configuration
        )
        for styledRange in styledRanges {
            textView.textStorage?.addAttributes(styledRange.attributes, range: styledRange.range)
        }
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)

        let displaySelection = (state.display as NSString).range(of: "A")
        #expect(displaySelection.location != NSNotFound)
        textView.setSelectedRange(displaySelection)
        coordinator.updateTableSelection(textView: textView)

        let tableSelection = try #require(reportedSelection)
        let tableDisplayRange = state.mergedDisplayRange(intersectingStorageRange: tableSelection.context.tableRange)
            ?? tableSelection.context.tableRange
        let layout = try #require(coordinator.renderedTableLayout(
            intersecting: tableDisplayRange,
            in: textView
        ))
        #expect(tableSelection.columnCount == 2)
        #expect(tableSelection.bodyRowCount == 1)
        #expect(tableSelection.selectedColumnIndex == 0)
        #expect(tableSelection.currentColumnAlignment == .left)
        #expect(tableSelection.rect.width > 0)
        #expect(tableSelection.rect.height > 0)
        #expect(tableSelection.rect == layout.tableRect)
    }

    @MainActor
    @Test func appKitCoordinatorReportsTableSelectionForWrappedRenderedTableToolbar() throws {
        let longCell = String(repeating: "wrapped content ", count: 10)
        var storageText = """
        | Name | Count |
        | :--- | ---: |
        | First<br>Second | \(longCell) |
        """
        var isWikiLinkActive = false
        var reportedSelection: TableSelection?
        let configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let font = NSFont.systemFont(ofSize: 14)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: font.fontName,
            fontSize: font.pointSize,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.onTableSelectionChange = { reportedSelection = $0 }

        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 260, height: 180))
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.baseFont = font
        textView.font = font
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        let textLayoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(textLayoutManager)
        textView.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        textView.string = state.display
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)

        let fullRange = NSRange(location: 0, length: (state.display as NSString).length)
        textView.textStorage?.setAttributes(
            [
                .font: font,
                .foregroundColor: NSColor.textColor
            ],
            range: fullRange
        )
        let styledRanges = MarkdownStyler.styleAttributes(
            text: state.display,
            fontName: font.fontName,
            fontSize: font.pointSize,
            layoutBridge: bridge,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: state,
            configuration: configuration
        )
        for styledRange in styledRanges {
            textView.textStorage?.addAttributes(styledRange.attributes, range: styledRange.range)
        }
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)

        let displaySelection = (state.display as NSString).range(of: "Second")
        #expect(displaySelection.location != NSNotFound)
        textView.setSelectedRange(displaySelection)
        coordinator.updateTableSelection(textView: textView)

        let tableSelection = try #require(reportedSelection)
        let tableDisplayRange = state.mergedDisplayRange(intersectingStorageRange: tableSelection.context.tableRange)
            ?? tableSelection.context.tableRange
        let layout = try #require(coordinator.renderedTableLayout(
            intersecting: tableDisplayRange,
            in: textView
        ))
        #expect(tableSelection.columnCount == 2)
        #expect(tableSelection.bodyRowCount == 1)
        #expect(tableSelection.rect.width > 0)
        #expect(tableSelection.rect.height > layoutBridgeDefaultLineHeight(for: font) * 1.5)
        #expect(tableSelection.rect == layout.tableRect)
    }

    @MainActor
    @Test func appKitCoordinatorSuppressesTableToolbarForSourcePreviewTables() throws {
        var storageText = """
        | Name | Count |
        | :--- | ---: |
        | A | 1 |
        """
        var isWikiLinkActive = false
        var reports: [TableSelection?] = []
        let configuration = MarkdownEditorConfiguration(sourcePreviews: .all)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.onTableSelectionChange = { reports.append($0) }

        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .source,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.string = state.display
        let storageSelection = (storageText as NSString).range(of: "1")
        let displaySelection = state.displayRange(forStorageRange: storageSelection)
        #expect(displaySelection.location != NSNotFound)
        textView.setSelectedRange(displaySelection)

        coordinator.updateTableSelection(textView: textView)

        #expect(reports.count == 1)
        #expect(reports[0] == nil)
    }

    @MainActor
    @Test func appKitSelectionPostsTableEditAvailability() throws {
        let availabilityName = Notification.Name("table.availability.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: availabilityName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = ""
        var isWikiLinkActive = false
        let bus = MarkdownEditorBus(selectionTableEditAvailabilityDidChange: availabilityName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus)
        )

        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let textView = NSTextView()
        textView.string = text
        textView.setSelectedRange((text as NSString).range(of: "1"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let availability = try #require(
            userInfo[MarkdownTableEditAvailability.notificationUserInfoKey] as? MarkdownTableEditAvailability
        )
        let rawValues = try #require(
            userInfo[MarkdownTableEditAvailability.availableCommandsUserInfoKey] as? [String]
        )

        #expect(availability.canApply(.deleteRow))
        #expect(availability.currentColumnAlignment == .right)
        #expect(rawValues.contains(MarkdownTableEditCommand.deleteRow.rawValue))
        #expect(userInfo[MarkdownTableEditAvailability.isInTableUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownTableEditAvailability.currentColumnAlignmentUserInfoKey] as? String == "right")
    }

    @MainActor
    @Test func appKitSelectionPostsHeadingStateInWysiwyg() throws {
        let stateName = Notification.Name("heading.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "## Title"
        var isWikiLinkActive = false
        let bus = MarkdownEditorBus(selectionHeadingDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Title"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let headingState = try #require(
            userInfo[MarkdownHeadingSelectionState.notificationUserInfoKey] as? MarkdownHeadingSelectionState
        )

        #expect(headingState.level == 2)
        #expect(headingState.isHeading)
        #expect(userInfo[MarkdownHeadingSelectionState.isHeadingUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownHeadingSelectionState.levelUserInfoKey] as? Int == 2)
    }

    @MainActor
    @Test func appKitSelectionPostsInlineCodeStateInWysiwyg() throws {
        let stateName = Notification.Name("inline-code.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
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
        let bus = MarkdownEditorBus(selectionInlineCodeDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "code"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let inlineCodeState = try #require(
            userInfo[MarkdownInlineCodeSelectionState.notificationUserInfoKey] as? MarkdownInlineCodeSelectionState
        )
        #expect(inlineCodeState == .active)
        #expect(userInfo[MarkdownInlineCodeSelectionState.isInlineCodeUserInfoKey] as? Bool == true)
    }

    @MainActor
    @Test func appKitSelectionPostsEmphasisStateInWysiwyg() throws {
        let boldName = Notification.Name("bold.state.\(UUID().uuidString)")
        let italicName = Notification.Name("italic.state.\(UUID().uuidString)")
        let boldCapture = NotificationUserInfoCapture()
        let italicCapture = NotificationUserInfoCapture()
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
        let bus = MarkdownEditorBus(
            selectionBoldDidChange: boldName,
            selectionItalicDidChange: italicName
        )
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "word"))

        coordinator.updateSelectionStates(textView)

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
    @Test func appKitSelectionPostsCodeBlockStateInWysiwyg() throws {
        let stateName = Notification.Name("code-block.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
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
        let bus = MarkdownEditorBus(selectionCodeBlockDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "value"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let codeBlockState = try #require(
            userInfo[MarkdownCodeBlockSelectionState.notificationUserInfoKey] as? MarkdownCodeBlockSelectionState
        )
        #expect(codeBlockState == MarkdownCodeBlockSelectionState(isCodeBlock: true, language: "swift"))
        #expect(userInfo[MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownCodeBlockSelectionState.languageUserInfoKey] as? String == "swift")
    }

    @MainActor
    @Test func appKitSelectionOpensWysiwygFencedCodeBlockSourceForEditing() throws {
        var storageText = "Before\n\n``` js\nvar foo = function (bar) {\n  return bar++;\n};\n```\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "return bar++;"))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(textView.string.contains("``` js"))
        #expect(textView.string.contains("return bar++;"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        let languageRange = (textView.string as NSString).range(of: "js")
        #expect(languageRange.location != NSNotFound)

        textView.setSelectedRange((textView.string as NSString).range(of: "After"))
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(!textView.string.contains("``` js"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
    }

    @MainActor
    @Test func appKitRepeatedNaturalWysiwygSelectionSkipsDuplicateDerivedWork() throws {
        var storageText = "Before\n\nPlain paragraph\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let paragraphRange = (state.display as NSString).range(of: "Plain")
        try #require(paragraphRange.location != NSNotFound)
        let selection = NSRange(location: paragraphRange.location + 2, length: 0)
        textView.setSelectedRange(selection)

        coordinator.selectionEntryOrigin = .pointer
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))
        let generationAfterFirstSelection = coordinator.selectionDerivedWorkGeneration

        coordinator.selectionStateRevision &+= 1
        coordinator.lastSelectionFastPathKey = nil
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.selectionDerivedWorkGeneration == generationAfterFirstSelection)
        #expect(coordinator.previousCaretLocation == selection.location)
    }

    @MainActor
    @Test func appKitRepeatedPendingEditSelectionSkipsDuplicateDerivedWork() throws {
        var storageText = "Before\n\nPlain paragraph\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let paragraphRange = (state.display as NSString).range(of: "Plain")
        try #require(paragraphRange.location != NSNotFound)
        let selection = NSRange(location: paragraphRange.location + 4, length: 0)
        textView.setSelectedRange(selection)

        coordinator.selectionEntryOrigin = .keyboard
        coordinator.pendingEditedRange = NSRange(location: selection.location, length: 1)
        coordinator.inputSelectionSettleDeadline = Date().addingTimeInterval(0.28)
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))
        let generationAfterFirstSelection = coordinator.selectionDerivedWorkGeneration

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.selectionDerivedWorkGeneration == generationAfterFirstSelection)
        #expect(coordinator.previousCaretLocation == selection.location)
    }

    @MainActor
    @Test func appKitMarkedTextSelectionRecordsGuardAndSkipsDerivedWork() throws {
        var storageText = "Before\n\nPlain paragraph\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = SelectionGuardTextView()
        textView.string = state.display
        let paragraphRange = (state.display as NSString).range(of: "Plain")
        try #require(paragraphRange.location != NSNotFound)
        let selection = NSRange(location: paragraphRange.location + 2, length: 0)
        textView.setSelectedRange(selection)
        textView.forcedHasMarkedText = true

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.lastSelectionFastPathGuardReason == .hasMarkedText)
        #expect(coordinator.selectionDerivedWorkGeneration == 0)
        #expect(coordinator.previousCaretLocation == selection.location)
    }

    @MainActor
    @Test func appKitProgrammaticSelectionRecordsGuardAndSkipsDerivedWork() throws {
        var storageText = "Before\n\nPlain paragraph\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = SelectionGuardTextView()
        textView.string = state.display
        let selection = NSRange(location: 3, length: 0)
        textView.setSelectedRange(selection)
        coordinator.isProgrammaticEdit = true

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.lastSelectionFastPathGuardReason == .programmatic)
        #expect(coordinator.selectionDerivedWorkGeneration == 0)
        #expect(coordinator.previousCaretLocation == selection.location)
    }

    @MainActor
    @Test func appKitInvalidSelectionRecordsGuardAndSkipsDerivedWork() throws {
        var storageText = "Before\n\nPlain paragraph\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = SelectionGuardTextView()
        textView.string = state.display
        textView.forcedSelectedRange = NSRange(location: NSNotFound, length: 0)

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.lastSelectionFastPathGuardReason == .invalidSelection)
        #expect(coordinator.selectionDerivedWorkGeneration == 0)
        #expect(coordinator.previousCaretLocation == nil)
    }

    @MainActor
    @Test func appKitHeadingRangeSelectionIncludesRevealedSourceMarker() throws {
        var storageText = "# Markdown For Typora\n\nBody"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let headingRange = (state.display as NSString).range(of: "Markdown For Typora")
        try #require(headingRange.location != NSNotFound)
        textView.setSelectedRange(headingRange)

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        let selectedText = (textView.string as NSString).substring(with: textView.selectedRange())
        #expect(textView.string.hasPrefix("# Markdown For Typora"))
        #expect(textView.selectedRange().location == 0)
        #expect(selectedText.hasPrefix("# Markdown For Typora"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitHeadingRangeSelectionDoesNotRevealIntersectedBlockquoteSource() throws {
        var storageText = """
        ### Blockquotes

        Intro paragraph.

        > Quote one

        After quote
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        #expect(!textView.string.contains("> Quote one"))

        let display = state.display as NSString
        let headingRange = display.range(of: "Blockquotes")
        let quoteRange = display.range(of: "Quote one")
        try #require(headingRange.location != NSNotFound)
        try #require(quoteRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(
            location: headingRange.location,
            length: NSMaxRange(quoteRange) - headingRange.location
        ))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(textView.string.contains("### Blockquotes"))
        #expect(!textView.string.contains("> Quote one"))
        #expect(coordinator.displayState?.activeTokenIndices.count == 1)
    }

    @MainActor
    @Test func appKitActiveHeadingSourceClickFallsThroughToSelectionHandling() throws {
        var storageText = "# Markdown For Typora\n\nBody"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 240))
        let textView = NativeTextView(usingTextLayoutManager: true)
        let font = NSFont.systemFont(ofSize: 14)
        textView.baseFont = font
        textView.font = font
        textView.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        textView.delegate = coordinator
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        let textLayoutManager = try #require(textView.textLayoutManager)
        let bridge = LayoutBridge(textLayoutManager)
        textView.layoutBridge = bridge
        textView.string = state.display
        scrollView.documentView = textView
        textView.syncManagedWidth(to: scrollView)
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // NSWindow defaults to isReleasedWhenClosed == true; under ARC that extra
        // release over-releases the window and crashes the whole test process.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = scrollView

        let headingDisplayRange = (state.display as NSString).range(of: "Markdown For Typora")
        try #require(headingDisplayRange.location != NSNotFound)
        let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: headingDisplayRange.location, length: 0),
            in: textView
        )
        #expect(activated)
        #expect(textView.string.hasPrefix("# Markdown For Typora"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)

        textView.ensurePointerHitTestingLayout()
        let sourceHeadingRange = (textView.string as NSString).range(of: "# Markdown For Typora")
        try #require(sourceHeadingRange.location != NSNotFound)
        let line = try #require(bridge.lineFragments(for: NSRange(location: sourceHeadingRange.location, length: 1)).first)
        let viewPoint = NSPoint(
            x: textView.textContainerOrigin.x + line.usedRect.minX + 4,
            y: textView.textContainerOrigin.y + line.usedRect.midY
        )
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: textView.convert(viewPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        #expect(!textView.activateWYSIWYGCodeBlockIfHit(event: event))
    }

    @MainActor
    @Test func appKitSelectionOpensWysiwygInlineSourceForEditing() throws {
        var storageText = "Before **bold** *italic* ~~gone~~ [site](https://example.com) [[Node|alias]] `code` After"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let textView = NSTextView()
        let cases = [
            (display: "bold", expectedSource: "**bold**"),
            (display: "italic", expectedSource: "*italic*"),
            (display: "gone", expectedSource: "~~gone~~"),
            (display: "site", expectedSource: "[site](https://example.com)"),
            // `[[Node|alias]]` renders as "alias"; entering it reveals the whole link.
            (display: "alias", expectedSource: "[[Node|alias]]"),
            (display: "code", expectedSource: "`code`")
        ]

        for item in cases {
            let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
            coordinator.displayState = state
            coordinator.activeTokenIndices = []
            coordinator.previousActiveTokenIndices = []
            coordinator.lastSyncedText = storageText
            textView.string = state.display
            textView.setSelectedRange((state.display as NSString).range(of: item.display))

            coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

            #expect(textView.string.contains(item.expectedSource))
            #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        }
    }

    @MainActor
    @Test func appKitSelectionOpensWysiwygImageSourceForEditing() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)

        let textView = NSTextView()
        let cases = [
            "![Alt](https://example.com/image.png)",
            "![[Diagram|11111111-2222-3333-4444-555555555555|120]]"
        ]

        for source in cases {
            storageText = "Before \(source) After"
            let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
            coordinator.displayState = state
            coordinator.activeTokenIndices = []
            coordinator.previousActiveTokenIndices = []
            coordinator.lastSyncedText = storageText
            textView.string = state.display
            let imageRange = (state.display as NSString).range(of: MarkdownDisplayService.objectReplacementCharacter)
            try #require(imageRange.location != NSNotFound)
            textView.setSelectedRange(imageRange)

            coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

            #expect(textView.string.contains(source))
            // A revealed image is tracked through `sourceRevealTokenIndices`; atoms
            // such as images are not kept in `activeTokenIndices`.
            #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == false)

            let selectedAfterActivation = textView.selectedRange()
            textView.setSelectedRange(NSRange(location: max(0, selectedAfterActivation.location - 1), length: 0))
            coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

            #expect(textView.string.contains(source))
            #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == false)
        }
    }

    @MainActor
    @Test func appKitCodeBlockActivationKeepsCaretInsideOpenedSourceBlock() throws {
        var storageText = "Before\n\n``` js\nvar foo = function (bar) {\n  return bar++;\n};\n```\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let returnLocation = (state.display as NSString).range(of: "return bar++;").location
        let activated = coordinator.activateWYSIWYGCodeBlockForEditing(
            displayRange: NSRange(location: returnLocation, length: 0),
            in: textView
        )

        #expect(activated)
        #expect(textView.string.contains("``` js"))
        let selectedLocation = textView.selectedRange().location
        let codeStart = (textView.string as NSString).range(of: "``` js")
        let afterRange = (textView.string as NSString).range(of: "After")
        #expect(codeStart.location != NSNotFound)
        #expect(afterRange.location != NSNotFound)
        #expect(selectedLocation >= codeStart.location)
        #expect(selectedLocation < afterRange.location)
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitCodeBlockActivationExpandsNoSpaceInfoStringFence() throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let sampleLocation = (state.display as NSString).range(of: "let sample").location
        let activated = coordinator.activateWYSIWYGCodeBlockForEditing(
            displayRange: NSRange(location: sampleLocation, length: 0),
            in: textView
        )

        #expect(activated)
        #expect(textView.string.contains("```swift"))
        #expect(textView.string.contains("After code block"))
        let selectedLocation = textView.selectedRange().location
        let codeStart = (textView.string as NSString).range(of: "```swift")
        let afterRange = (textView.string as NSString).range(of: "After code block")
        #expect(codeStart.location != NSNotFound)
        #expect(afterRange.location != NSNotFound)
        #expect(selectedLocation >= codeStart.location)
        #expect(selectedLocation < afterRange.location)
    }

    @MainActor
    @Test func appKitHorizontalRuleActivationExpandsSourceForEditing() throws {
        var storageText = "Before\n\n---\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let atomRange = try #require(state.mergedDisplayRange(
            intersectingStorageRange: NSRange(location: 8, length: 3)
        ))
        #expect(textView.string.contains(MarkdownDisplayService.objectReplacementCharacter))
        #expect(!textView.string.contains("---"))

        let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: atomRange.location, length: 0),
            in: textView
        )

        #expect(activated)
        #expect(textView.string.contains("---"))
        #expect(!textView.string.contains(MarkdownDisplayService.objectReplacementCharacter))
        let ruleRange = (textView.string as NSString).range(of: "---")
        #expect(ruleRange.location != NSNotFound)
        #expect(textView.selectedRange().location >= ruleRange.location)
        #expect(textView.selectedRange().location <= NSMaxRange(ruleRange))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitSelectionOpensWysiwygTaskListSourceForEditing() throws {
        var storageText = "Before\n\n- [x] Done task\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        #expect(textView.string.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(!textView.string.contains("- [x]"))
        textView.setSelectedRange((state.display as NSString).range(of: "Done task"))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(textView.string.contains("- [x] Done task"))
        #expect(!textView.string.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)

        textView.setSelectedRange((textView.string as NSString).range(of: "After"))
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(!textView.string.contains("- [x]"))
        #expect(textView.string.contains(MarkdownDisplayService.checkedTaskCharacter))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
    }

    @MainActor
    @Test func appKitBlockquoteSourceReturnContinuesQuoteAndKeepsSourceVisible() throws {
        var storageText = "Before\n\n> Lifecycle blockquote\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        let blockquoteDisplayRange = (state.display as NSString).range(of: "Lifecycle blockquote")
        try #require(blockquoteDisplayRange.location != NSNotFound)

        let activated = coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: NSMaxRange(blockquoteDisplayRange), length: 0),
            in: textView
        )

        #expect(activated)
        #expect(textView.string.contains("> Lifecycle blockquote"))
        let sourceLineEnd = (textView.string as NSString).range(of: "> Lifecycle blockquote")
        try #require(sourceLineEnd.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(sourceLineEnd), length: 0))
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))
        #expect(textView.string.contains("> Lifecycle blockquote"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)

        let shouldContinue = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "\n"
        )

        #expect(!shouldContinue)
        #expect(storageText.contains("> Lifecycle blockquote\n> "))
        #expect(textView.string.contains("Lifecycle blockquote\n> "))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
        let selectedLocation = textView.selectedRange().location
        let textAfterEdit = textView.string as NSString
        let continuationSearchStart = NSMaxRange((textAfterEdit).range(of: "Lifecycle blockquote"))
        let continuationSearchRange = NSRange(
            location: continuationSearchStart,
            length: max(0, textAfterEdit.length - continuationSearchStart)
        )
        let continuedPrefix = textAfterEdit.range(of: "\n> ", options: [], range: continuationSearchRange)
        try #require(continuedPrefix.location != NSNotFound)
        #expect(selectedLocation == NSMaxRange(continuedPrefix))
    }

    @MainActor
    @Test func appKitNativeTextViewReturnKeepsActiveBlockquoteSourceVisible() throws {
        var storageText = "Before\n\n> Lifecycle blockquote\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: .zero)
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        textView.string = state.display
        coordinator.textView = textView

        let blockquoteDisplayRange = (state.display as NSString).range(of: "Lifecycle blockquote")
        try #require(blockquoteDisplayRange.location != NSNotFound)
        #expect(coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: NSMaxRange(blockquoteDisplayRange), length: 0),
            in: textView
        ))

        let sourceLine = (textView.string as NSString).range(of: "> Lifecycle blockquote")
        try #require(sourceLine.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: NSMaxRange(sourceLine), length: 0))
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))
        textView.insertText("\n", replacementRange: textView.selectedRange())

        #expect(storageText.contains("> Lifecycle blockquote\n> "))
        #expect(textView.string.contains("Lifecycle blockquote\n> "))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitNativeTextViewPasteKeepsActiveMermaidSourceVisible() throws {
        var storageText = """
        Before

        ```mermaid
        graph TD
          A[Lifecycle] --> B[Mermaid]
        ```

        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        configuration.sourcePreviews = .all
        coordinator.configuration = configuration
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            configuration: configuration.coreConfiguration
        )
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NativeTextView(frame: .zero)
        textView.configuration = configuration
        textView.delegate = coordinator
        textView.string = state.display
        coordinator.textView = textView

        let mermaidDisplayRange = (state.display as NSString).range(of: MarkdownDisplayService.objectReplacementCharacter)
        try #require(mermaidDisplayRange.location != NSNotFound)
        #expect(coordinator.activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange(location: mermaidDisplayRange.location, length: 0),
            in: textView
        ))
        #expect(textView.string.contains("```mermaid"))

        let mermaidContentRange = (textView.string as NSString).range(of: "graph TD")
        try #require(mermaidContentRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: mermaidContentRange.location, length: 0))
        textView.insertText("LIFECYCLETEXT", replacementRange: textView.selectedRange())

        #expect(storageText.contains("LIFECYCLETEXT"))
        #expect(textView.string.contains("```mermaid"))
        #expect(textView.string.contains("LIFECYCLETEXT"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitWysiwygBackspaceAtLineStartAfterHiddenHeadingDeletesNewline() throws {
        var storageText = """
        Before delete previous

        # Lifecycle H1 Heading
        DELETE_BACKSPACE_TARGET

        After delete previous
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        coordinator.textView = textView
        let targetDisplayLocation = (state.display as NSString).range(of: "DELETE_BACKSPACE_TARGET").location
        try #require(targetDisplayLocation != NSNotFound)
        textView.setSelectedRange(NSRange(location: targetDisplayLocation, length: 0))

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: NSRange(location: targetDisplayLocation - 1, length: 1),
            replacementString: ""
        )

        #expect(!shouldProceed)
        #expect(storageText.contains("# Lifecycle H1 HeadingDELETE_BACKSPACE_TARGET"))
        #expect(!storageText.contains("# Lifecycle H1 Heading\nDELETE_BACKSPACE_TARGET"))
        let joinedTargetLocation = (textView.string as NSString).range(of: "DELETE_BACKSPACE_TARGET").location
        try #require(joinedTargetLocation != NSNotFound)
        #expect(textView.selectedRange().location == joinedTargetLocation)
    }

    @MainActor
    @Test func appKitWysiwygBackspaceAtLineStartAfterImageRevealsImageSource() throws {
        var storageText = """
        ![Lifecycle image](https://example.com/lifecycle.png "Lifecycle image")
        **Lifecycle bold**
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        coordinator.textView = textView
        let targetDisplayLocation = (state.display as NSString).range(of: "Lifecycle bold").location
        try #require(targetDisplayLocation != NSNotFound)
        textView.setSelectedRange(NSRange(location: targetDisplayLocation, length: 0))

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: NSRange(location: targetDisplayLocation - 1, length: 1),
            replacementString: ""
        )

        #expect(!shouldProceed)
        #expect(storageText.contains(#"![Lifecycle image](https://example.com/lifecycle.png "Lifecycle image")**Lifecycle bold**"#))
        #expect(!storageText.contains(#""Lifecycle image")\n**Lifecycle bold**"#))
        #expect(textView.string.contains("![Lifecycle image]"))
        #expect(!textView.string.contains(MarkdownDisplayService.objectReplacementCharacter))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == false)
    }

    @MainActor
    @Test func appKitWysiwygBackspaceAtActiveBoldLineStartAfterImageRevealsImageSource() throws {
        var storageText = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |
        **Lifecycle bold**
        <!-- navigation-target:bold:12 -->

        ![Lifecycle image](https://octodex.github.com/images/dojocat.jpg "Lifecycle image")
        **Lifecycle bold**
        <!-- navigation-target:bold:13 -->

        ---
        **Lifecycle bold**
        <!-- navigation-target:bold:14 -->
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let imageIndex = try #require(tokens.firstIndex { $0.kind == .image })
        let boldIndex = try #require(tokens.indices.first { index in
            tokens[index].kind == .bold && tokens[index].range.location > tokens[imageIndex].range.location
        })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [boldIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [boldIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let boldSourceStart = tokens[boldIndex].range.location
        let boldDisplayStart = activeState.displayLocation(forStorageLocation: boldSourceStart, edge: .start)
        textView.setSelectedRange(NSRange(location: boldDisplayStart, length: 0))

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: NSRange(location: boldDisplayStart - 1, length: 1),
            replacementString: ""
        )

        #expect(!shouldProceed)
        #expect(storageText.contains(#"![Lifecycle image](https://octodex.github.com/images/dojocat.jpg "Lifecycle image")**Lifecycle bold**"#))
        #expect(textView.string.contains("![Lifecycle image]"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(imageIndex) == true)
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandAtActiveBoldLineStartAfterImageRevealsImageSource() throws {
        var storageText = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |
        **Lifecycle bold**
        <!-- navigation-target:bold:12 -->

        ![Lifecycle image](https://octodex.github.com/images/dojocat.jpg "Lifecycle image")
        **Lifecycle bold**
        <!-- navigation-target:bold:13 -->

        ---
        **Lifecycle bold**
        <!-- navigation-target:bold:14 -->
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let imageIndex = try #require(tokens.firstIndex { $0.kind == .image })
        let boldIndex = try #require(tokens.indices.first { index in
            tokens[index].kind == .bold && tokens[index].range.location > tokens[imageIndex].range.location
        })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [boldIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [boldIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let boldSourceStart = tokens[boldIndex].range.location
        let boldDisplayStart = activeState.displayLocation(forStorageLocation: boldSourceStart, edge: .start)
        textView.setSelectedRange(NSRange(location: boldDisplayStart, length: 0))

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))

        #expect(handled)
        #expect(storageText.contains(#"![Lifecycle image](https://octodex.github.com/images/dojocat.jpg "Lifecycle image")**Lifecycle bold**"#))
        #expect(textView.string.contains("![Lifecycle image]"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(imageIndex) == true)
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandAtActiveWikiLinkLineStartAfterTableDoesNotRevealWholeTableSource() throws {
        var storageText = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |
        [[Lifecycle Wiki|lifecycle-wiki]]
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let tableIndex = try #require(tokens.firstIndex { $0.kind == .table })
        let wikiIndex = try #require(tokens.firstIndex { $0.kind == .wikiLink })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [wikiIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [wikiIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let wikiSourceStart = tokens[wikiIndex].range.location
        let wikiDisplayStart = activeState.displayLocation(forStorageLocation: wikiSourceStart, edge: .start)
        textView.setSelectedRange(NSRange(location: wikiDisplayStart, length: 0))

        let originalStorage = storageText
        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))

        // Delete at the line start after a table moves the caret into the last cell
        // instead of merging the line into the table.
        #expect(handled)
        #expect(storageText == originalStorage)
        if case .editing(.tableCellEditing) = coordinator.wysiwygInteractionState {} else {
            Issue.record("Delete at the line start after a table must enter table cell editing")
        }
        #expect(textView.string.contains("Option"))
        #expect(!textView.string.contains("| Option | Value |"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) != true)
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Delete keyboard path must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandAtActiveHeadingLineStartAfterTableDoesNotRevealWholeTableSource() throws {
        var storageText = """
        | Option | Value |
        | :----- | ----: |
        | data | 42 |
        | engine | 108 |
        # Lifecycle H1 Heading
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let tableIndex = try #require(tokens.firstIndex { $0.kind == .table })
        let headingIndex = try #require(tokens.firstIndex { $0.kind == .heading })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [headingIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let headingSourceStart = tokens[headingIndex].range.location
        let headingDisplayStart = activeState.displayLocation(forStorageLocation: headingSourceStart, edge: .start)
        textView.setSelectedRange(NSRange(location: headingDisplayStart, length: 0))

        let originalStorage = storageText
        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        // Delete at the line start after a table moves the caret into the last cell
        // instead of merging the line into the table.
        #expect(handled)
        #expect(storageText == originalStorage)
        if case .editing(.tableCellEditing) = coordinator.wysiwygInteractionState {} else {
            Issue.record("Delete at the line start after a table must enter table cell editing")
        }
        #expect(textView.string.contains("Option"))
        #expect(!textView.string.contains("| Option | Value |"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) != true)
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Delete keyboard path must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandInNavigationFixtureAfterTableDoesNotRevealWholeTableSource() throws {
        var storageText = Self.navigationDeleteFixture(for: "heading1")
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let markerRange = (storageText as NSString).range(of: "<!-- navigation-target:heading1:12 -->")
        try #require(markerRange.location != NSNotFound)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let tableIndex = try #require(tokens.indices.last { index in
            tokens[index].kind == .table && NSMaxRange(tokens[index].range) < markerRange.location
        })
        let headingIndex = try #require(tokens.indices.last { index in
            tokens[index].kind == .heading && NSMaxRange(tokens[index].range) < markerRange.location
        })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [headingIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let headingSourceStart = tokens[headingIndex].range.location
        let headingDisplayStart = activeState.displayLocation(forStorageLocation: headingSourceStart, edge: .start)
        textView.setSelectedRange(NSRange(location: headingDisplayStart, length: 0))

        let originalStorage = storageText
        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        // Delete at the line start after a table moves the caret into the last cell
        // instead of merging the line into the table.
        #expect(handled)
        #expect(storageText == originalStorage)
        if case .editing(.tableCellEditing) = coordinator.wysiwygInteractionState {} else {
            Issue.record("Delete at the line start after a table must enter table cell editing")
        }
        #expect(textView.string.contains("Option"))
        #expect(!textView.string.contains("| Option | Value |"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) != true)
        if case .editing(.wholeTableSourceEditing) = coordinator.wysiwygInteractionState {
            Issue.record("Delete keyboard path must not enter whole-table source editing")
        }
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandInNavigationFixtureAfterCodeBlockRevealsSourceBeforeOrderedList() throws {
        var storageText = Self.navigationDeleteFixture(for: "orderedList")
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let markerRange = (storageText as NSString).range(of: "<!-- navigation-target:orderedList:8 -->")
        try #require(markerRange.location != NSNotFound)
        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let codeBlockIndex = try #require(tokens.indices.last(where: { index in
            tokens[index].kind == .codeBlock && NSMaxRange(tokens[index].range) < markerRange.location
        }))
        let codeBlockRange = tokens[codeBlockIndex].range
        var orderedListCandidate: Int?
        for index in tokens.indices {
            let token = tokens[index]
            if token.kind == .listItem
                && token.range.location > codeBlockRange.location
                && token.range.location < markerRange.location {
                orderedListCandidate = index
                break
            }
        }
        let orderedListIndex = try #require(orderedListCandidate)
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [orderedListIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [orderedListIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        textView.delegate = coordinator
        let orderedListSourceStart = tokens[orderedListIndex].range.location
        let orderedListDisplayStart = activeState.displayLocation(
            forStorageLocation: orderedListSourceStart,
            edge: MarkdownRangeEdge.start
        )
        textView.setSelectedRange(NSRange(location: orderedListDisplayStart, length: 0))

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(handled)
        #expect(storageText.contains("```7. Lifecycle ordered first"))
        #expect(textView.string.contains("```swift"))
        #expect(!textView.string.contains("Preview\n"))
    }

    @MainActor
    @Test func appKitSelectionKeepsWysiwygTableRenderedForToolbar() throws {
        var storageText = """
        Before

        | Name | Count |
        | :--- | ----: |
        | data | 1     |

        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        #expect(textView.string.contains("\tName\tCount"))
        #expect(!textView.string.contains("| :--- | ----: |"))
        textView.setSelectedRange((state.display as NSString).range(of: "data"))

        coordinator.selectionEntryOrigin = .pointer
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(textView.string.contains("\tName\tCount"))
        #expect(textView.string.contains("\tdata\t1"))
        #expect(!textView.string.contains("| Name | Count |"))
        #expect(!textView.string.contains("| :--- | ----: |"))
        #expect(!textView.string.contains("| data | 1     |"))
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)

        let selectedLocation = textView.selectedRange().location
        let tableStart = (textView.string as NSString).range(of: "\tName\tCount")
        let afterRange = (textView.string as NSString).range(of: "After")
        #expect(tableStart.location != NSNotFound)
        #expect(afterRange.location != NSNotFound)
        #expect(selectedLocation >= tableStart.location)
        #expect(selectedLocation < afterRange.location)
    }

    @MainActor
    @Test func appKitWysiwygCommandASelectsFullDisplayWithoutSourceRevealCollapse() throws {
        var storageText = """
        Intro

        ```swift
        let sample = "code"
        print(sample)
        ```

        | Name | Count |
        | :--- | ----: |
        | data | 1     |

        Done
        """
        var publishedSelection: NSRange?
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onSelectionRangeChange: { publishedSelection = $0 },
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        #expect(textView.string.contains("\tName\tCount"))
        #expect(!textView.string.contains("```swift"))
        let displayLength = (textView.string as NSString).length

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSText.selectAll(_:)))
        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )

        #expect(handled)
        #expect(textView.selectedRange() == NSRange(location: 0, length: displayLength))
        #expect(textView.string == state.display)
        #expect(coordinator.displayState?.display == state.display)
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == true)
        #expect(publishedSelection == NSRange(location: 0, length: (storageText as NSString).length))
    }

    @MainActor
    @Test func appKitWysiwygSourceMovementWithinVisibleCodeBlockKeepsDisplayStable() throws {
        var storageText = """
        Before

        ```swift
        let sample = "code"
        print(sample)
        ```

        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        coordinator.displayState = state
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let sourceLocation = tokens[codeIndex].contentRange.location + 1
        let displaySelection = state.displayRange(forStorageRange: NSRange(location: sourceLocation, length: 0))
        textView.setSelectedRange(displaySelection)

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveRight(_:)))
        let expectedSelection = state.displayRange(forStorageRange: NSRange(location: sourceLocation + 1, length: 0))

        #expect(handled)
        #expect(textView.string == state.display)
        #expect(coordinator.displayState?.display == state.display)
        #expect(textView.selectedRange() == expectedSelection)
    }

    @MainActor
    @Test func appKitWysiwygPointerSelectionInsideVisibleCodeBlockKeepsDisplayStable() throws {
        var storageText = """
        Before

        ```swift
        let sample = "code"
        print(sample)
        ```

        After
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let state = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        coordinator.displayState = state
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let sourceLocation = tokens[codeIndex].contentRange.location + 1
        let displaySelection = state.displayRange(forStorageRange: NSRange(location: sourceLocation, length: 0))
        textView.setSelectedRange(displaySelection)

        coordinator.selectionEntryOrigin = .pointer
        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )

        #expect(textView.string == state.display)
        #expect(coordinator.displayState?.display == state.display)
        #expect(coordinator.displayState?.activeTokenIndices == [codeIndex])
        #expect(coordinator.activeTokenIndices == [codeIndex])
        #expect(textView.selectedRange() == displaySelection)
    }

    @MainActor
    @Test func appKitPointerMouseDownDefersSourceBlockRefresh() throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText
        coordinator.selectionEntryOrigin = .pointer

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.string = activeState.display
        let afterRange = (activeState.display as NSString).range(of: "After code block")
        try #require(afterRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: afterRange.location, length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.isHandlingPointerMouseDown = true

        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )

        #expect(coordinator.lastPointerSourceBlockRefreshDecision == .deferUntilMouseDownEnd)
        #expect(coordinator.pendingPointerSourceBlockRefresh != nil)
        #expect(textView.string == activeState.display)
        #expect(coordinator.displayState?.activeTokenIndices == [codeIndex])
    }

    @MainActor
    @Test func appKitPointerMouseDownEndAppliesDeferredSourceBlockRefresh() async throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        let collapsedState = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText
        coordinator.selectionEntryOrigin = .pointer

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.string = activeState.display
        let afterRange = (activeState.display as NSString).range(of: "After code block")
        try #require(afterRange.location != NSNotFound)
        textView.setSelectedRange(NSRange(location: afterRange.location, length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.isHandlingPointerMouseDown = true

        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )
        textView.isHandlingPointerMouseDown = false
        coordinator.pointerMouseDownDidEnd(textView: textView)
        try await Task.sleep(nanoseconds: 120_000_000)

        #expect(coordinator.pendingPointerSourceBlockRefresh == nil)
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
        #expect(textView.string == collapsedState.display)
    }

    @MainActor
    @Test func appKitPointerSelectionNearVisibleSourceBlockSkipsStickyCollapse() throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [codeIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = []
        coordinator.lastSyncedText = storageText
        coordinator.selectionEntryOrigin = .pointer

        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.string = activeState.display
        let displayRange = try #require(activeState.mergedDisplayRange(intersectingStorageRange: tokens[codeIndex].range))
        let trailingBoundary = min((activeState.display as NSString).length, NSMaxRange(displayRange) + 1)
        textView.setSelectedRange(NSRange(location: trailingBoundary, length: 0))
        textView.delegate = coordinator
        coordinator.textView = textView

        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )

        #expect(coordinator.lastPointerSourceBlockRefreshDecision == .skipStickySameBlock)
        #expect(coordinator.pendingPointerSourceBlockRefresh == nil)
        #expect(textView.string == activeState.display)
        #expect(coordinator.displayState?.sourceRevealTokenIndices == [codeIndex])
    }

    @MainActor
    @Test func appKitWysiwygSourceRevealRefreshSkipsUnchangedDistantSelection() throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let codeIndex = try #require(parsed.tokens.firstIndex { $0.kind == .codeBlock })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [codeIndex]
        )
        coordinator.displayState = activeState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        coordinator.textView = textView
        let tokenState = NativeTextViewCoordinator.SourceBlockRefreshTokenState(
            sourceVisibleTokens: activeState.activeTokenIndices,
            explicitSourceRevealTokens: activeState.sourceRevealTokenIndices,
            sourcePreviewSuppressedTokens: activeState.sourcePreviewSuppressedTokenIndices
        )

        let distantSourceSelection = NSRange(location: 1, length: 0)
        textView.setSelectedRange(activeState.displayRange(forStorageRange: distantSourceSelection))
        let distantSkip = coordinator.shouldSkipUnchangedSourceRevealDisplayRefresh(
            textView: textView,
            sourceSelection: distantSourceSelection,
            parsed: parsed,
            tokenState: tokenState,
            currentState: activeState
        )

        let codeSourceSelection = NSRange(location: parsed.tokens[codeIndex].contentRange.location + 1, length: 0)
        textView.setSelectedRange(activeState.displayRange(forStorageRange: codeSourceSelection))
        let codeSkip = coordinator.shouldSkipUnchangedSourceRevealDisplayRefresh(
            textView: textView,
            sourceSelection: codeSourceSelection,
            parsed: parsed,
            tokenState: tokenState,
            currentState: activeState
        )

        #expect(distantSkip)
        #expect(!codeSkip)
    }

    @MainActor
    @Test func appKitWysiwygSourceRevealRangeCollapseIsNotSkippedWhenPlanClearsTableCellReveal() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | **data** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let parsed = coordinator.parsedDocument(for: storageText)
        let cellRange = (storageText as NSString).range(of: "**data**")
        try #require(cellRange.location != NSNotFound)
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealRanges: [cellRange]
        )
        coordinator.displayState = activeState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = activeState.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let tokenState = NativeTextViewCoordinator.SourceBlockRefreshTokenState(
            sourceVisibleTokens: [],
            explicitSourceRevealTokens: [],
            sourcePreviewSuppressedTokens: []
        )

        let skip = coordinator.shouldSkipUnchangedSourceRevealDisplayRefresh(
            textView: textView,
            sourceSelection: NSRange(location: 0, length: 0),
            parsed: parsed,
            tokenState: tokenState,
            currentState: activeState,
            sourceRevealRanges: []
        )

        #expect(!skip)
    }

    @MainActor
    @Test func appKitWysiwygTableCellStorageEditSkipsRevealWhenCaretWasOffscreen() throws {
        var storageText = """
        | Name | Count |
        | --- | --- |
        | **data** | 1 |
        """
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.setWYSIWYGInteractionState(
            .editing(.tableCellEditing(
                tableRange: NSRange(location: 0, length: (storageText as NSString).length),
                cellRange: (storageText as NSString).range(of: "**data**")
            )),
            reason: .keyboardInput
        )

        let offscreen = coordinator.shouldScheduleWYSIWYGStorageEditReveal(
            suppressesTransientTypingReveal: true,
            preMutationDisplaySelection: NSRange(location: 120, length: 0),
            preMutationVisibleDisplayRange: NSRange(location: 0, length: 40)
        )
        let visible = coordinator.shouldScheduleWYSIWYGStorageEditReveal(
            suppressesTransientTypingReveal: true,
            preMutationDisplaySelection: NSRange(location: 20, length: 0),
            preMutationVisibleDisplayRange: NSRange(location: 0, length: 40)
        )

        #expect(!offscreen)
        #expect(visible)
    }

    @MainActor
    @Test func appKitWysiwygProgrammaticSelectionRestoreDoesNotPublishOrRestyle() throws {
        var storageText = """
        Before

        ```swift
        let sample = "code"
        print(sample)
        ```

        After
        """
        var isWikiLinkActive = false
        var publishedSelection: NSRange?
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onSelectionRangeChange: { publishedSelection = $0 },
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.previousActiveTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText
        coordinator.selectionEntryOrigin = .programmatic

        let textView = NSTextView()
        textView.string = state.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let displaySelection = (state.display as NSString).range(of: "After")
        textView.setSelectedRange(NSRange(location: displaySelection.location, length: 0))

        coordinator.textViewDidChangeSelection(
            Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        )

        #expect(textView.string == state.display)
        #expect(coordinator.displayState?.display == state.display)
        #expect(coordinator.displayState?.activeTokenIndices.isEmpty == true)
        #expect(coordinator.displayState?.sourceRevealTokenIndices.isEmpty == true)
        #expect(coordinator.activeTokenIndices.isEmpty)
        #expect(publishedSelection == nil)
        #expect(coordinator.editorSession.state.selection.storageRange == state.storageRange(
            forDisplayRange: NSRange(location: displaySelection.location, length: 0)
        ))
    }

    @MainActor
    @Test func appKitProgrammaticSelectionDuringCodeBlockActivationDoesNotCollapseSourceView() throws {
        var storageText = "Before code block\n\n```swift\nlet sample = \"code block\"\nprint(sample)\n```\n\nAfter code block"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let codeIndex = try #require(tokens.firstIndex { $0.kind == .codeBlock })
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            activeTokenIndices: [codeIndex]
        )
        coordinator.displayState = activeState
        coordinator.activeTokenIndices = [codeIndex]
        coordinator.lastSyncedText = storageText
        coordinator.isProgrammaticEdit = true

        let textView = NSTextView()
        textView.string = activeState.display
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.displayState?.display.contains("```swift") == true)
        #expect(coordinator.displayState?.activeTokenIndices == [codeIndex])
        #expect(coordinator.activeTokenIndices == [codeIndex])
    }

    @MainActor
    @Test func appKitSelectionRetainsExplicitSourceRevealAtTrailingParagraphBoundary() throws {
        var storageText = "Before\n\n> Lifecycle blockquote\n\nAfter"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let quoteIndex = try #require(tokens.firstIndex { $0.kind == .blockQuote })
        let revealedState = MarkdownDisplayService.makeDisplayState(
            from: storageText,
            mode: .wysiwyg,
            sourceRevealTokenIndices: [quoteIndex]
        )
        coordinator.displayState = revealedState
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = revealedState.display
        textView.delegate = coordinator
        coordinator.textView = textView
        let displayRange = try #require(revealedState.mergedDisplayRange(intersectingStorageRange: tokens[quoteIndex].range))
        let trailingBoundary = min((textView.string as NSString).length, NSMaxRange(displayRange) + 1)
        // A real mouseDown marks the entry origin before the caret moves; setting
        // the selection on a delegated text view re-enters the handler synchronously.
        coordinator.selectionEntryOrigin = .pointer
        textView.setSelectedRange(NSRange(location: trailingBoundary, length: 0))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(textView.string.contains("> Lifecycle blockquote"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(quoteIndex) == true)
    }

    @MainActor
    @Test func appKitSelectionRestyleClampsStaleDisplayParagraphRanges() throws {
        var storageText = "Before\n\n![Alt](https://example.com/image.png)"
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state
        coordinator.lastSyncedText = storageText

        let textView = NSTextView()
        textView.string = "Before"
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(coordinator.displayState?.storage == storageText)
    }

    @MainActor
    @Test func appKitSafeParagraphRangeClampsOutOfBoundsLocation() throws {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let text = "first\nsecond" as NSString

        let paragraph = try #require(coordinator.safeParagraphRange(
            in: text,
            for: NSRange(location: text.length + 8, length: 1)
        ))

        #expect((text.substring(with: paragraph) as String) == "second")
        #expect(coordinator.safeParagraphRange(in: "" as NSString, for: NSRange(location: 4, length: 1)) == NSRange(location: 0, length: 0))
    }

    @MainActor
    @Test func appKitSelectionPostsLinkStateInWysiwyg() throws {
        let stateName = Notification.Name("link.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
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
        let bus = MarkdownEditorBus(selectionLinkDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "OpenAI"))

        coordinator.updateSelectionStates(textView)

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
    @Test func appKitSelectionPostsWikiLinkStateInWysiwyg() throws {
        let stateName = Notification.Name("wiki-link.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "[[Node|alias]]"
        var isWikiLinkActive = false
        let bus = MarkdownEditorBus(selectionWikiLinkDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        // `[[Node|alias]]` is rendered as its alias.
        textView.setSelectedRange((state.display as NSString).range(of: "alias"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let wikiLinkState = try #require(
            userInfo[MarkdownWikiLinkSelectionState.notificationUserInfoKey] as? MarkdownWikiLinkSelectionState
        )
        // The state names the link's target; a wiki link carries no stored id.
        #expect(wikiLinkState == MarkdownWikiLinkSelectionState(isWikiLink: true, displayName: "Node", id: nil))
        #expect(userInfo[MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownWikiLinkSelectionState.displayNameUserInfoKey] as? String == "Node")
        #expect(userInfo[MarkdownWikiLinkSelectionState.idUserInfoKey] as? String == nil)
    }

    @MainActor
    @Test func appKitSelectionPostsTaskCheckboxAvailabilityInWysiwyg() throws {
        let availabilityName = Notification.Name("task.availability.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: availabilityName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "- [x] Done"
        var isWikiLinkActive = false
        let bus = MarkdownEditorBus(selectionTaskCheckboxAvailabilityDidChange: availabilityName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Done"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let availability = try #require(
            userInfo[MarkdownTaskCheckboxAvailability.notificationUserInfoKey] as? MarkdownTaskCheckboxAvailability
        )

        #expect(availability.canToggle)
        #expect(availability.isChecked == true)
        #expect(userInfo[MarkdownTaskCheckboxAvailability.canToggleUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownTaskCheckboxAvailability.isCheckedUserInfoKey] as? Bool == true)
    }

    @MainActor
    @Test func appKitSelectionPostsListStateInWysiwyg() throws {
        let stateName = Notification.Name("list.state.\(UUID().uuidString)")
        let capture = NotificationUserInfoCapture()
        let observer = NotificationCenter.default.addObserver(
            forName: stateName,
            object: nil,
            queue: nil
        ) { notification in
            capture.userInfo = notification.userInfo
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var storageText = "- [ ] Task"
        var isWikiLinkActive = false
        let bus = MarkdownEditorBus(selectionListDidChange: stateName)
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        coordinator.configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            editingMode: .wysiwyg
        )
        let state = MarkdownDisplayService.makeDisplayState(from: storageText, mode: .wysiwyg)
        coordinator.displayState = state

        let textView = NSTextView()
        textView.string = state.display
        textView.setSelectedRange((state.display as NSString).range(of: "Task"))

        coordinator.updateSelectionStates(textView)

        let userInfo = try #require(capture.userInfo)
        let listState = try #require(
            userInfo[MarkdownListSelectionState.notificationUserInfoKey] as? MarkdownListSelectionState
        )

        #expect(listState.kind == .task)
        #expect(listState.isList)
        #expect(userInfo[MarkdownListSelectionState.isListUserInfoKey] as? Bool == true)
        #expect(userInfo[MarkdownListSelectionState.kindUserInfoKey] as? String == MarkdownListSelectionKind.task.rawValue)
    }

    @MainActor
    @Test func appKitTableAlignmentMenuReflectsCurrentColumnAlignment() {
        var storageText = ""
        var isWikiLinkActive = false
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { storageText }, set: { storageText = $0 }),
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            isWikiLinkActive: Binding(get: { isWikiLinkActive }, set: { isWikiLinkActive = $0 }),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
        let text = """
        | Name | Count |
        | --- | ---: |
        | A | 1 |
        """
        let textView = NSTextView()
        textView.string = text
        textView.setSelectedRange((text as NSString).range(of: "1"))
        coordinator.textView = textView

        let rightItem = NSMenuItem(
            title: "Right",
            action: #selector(NativeTextViewCoordinator.didMarkdownAlignTableColumnRight(_:)),
            keyEquivalent: ""
        )
        let centerItem = NSMenuItem(
            title: "Center",
            action: #selector(NativeTextViewCoordinator.didMarkdownAlignTableColumnCenter(_:)),
            keyEquivalent: ""
        )

        #expect(coordinator.validateMenuItem(rightItem))
        #expect(rightItem.state == .on)
        #expect(coordinator.validateMenuItem(centerItem))
        #expect(centerItem.state == .off)
    }

    @Test func appKitStyleApplierMapsMermaidDiagramAttachment() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let request = MermaidDiagramRequest(source: "graph TD\nA --> B")
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(diagrams: FixedAppKitMermaidRenderer())
        )

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 1),
                    styles: [.imageAttachment(.mermaidDiagram(request))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: configuration
        )

        #expect(attrs.count == 1)
        #expect(attrs[0].attributes[.attachment] is NSTextAttachment)
    }

    @Test func appKitStyleApplierMapsStandardMarkdownImageAttachment() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let request = MarkdownImageRequest(
            altText: "Minion",
            source: "https://octodex.github.com/images/minion.png"
        )
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(images: FixedAppKitImageProvider())
        )

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 12),
                    styles: [.imageAttachment(.markdownImage(request))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: configuration
        )

        #expect(attrs.count == 2)
        #expect(attrs[0].range == NSRange(location: 0, length: 1))
        #expect(attrs[0].attributes[.attachment] is NSTextAttachment)
        #expect(attrs[1].range == NSRange(location: 1, length: 11))
        #expect(attrs[1].attributes[.foregroundColor] as? NSColor == NSColor.clear)
    }

    @Test func appKitStyleApplierMapsSourcePreviewAttachmentWithoutHidingTail() {
        let baseFont = NSFont.systemFont(ofSize: 14)
        let imageRequest = MarkdownImageRequest(
            altText: "Minion",
            source: "https://octodex.github.com/images/minion.png"
        )
        let previewRequest = MarkdownSourcePreviewRequest(
            id: "preview",
            kind: .markdownImage(imageRequest),
            sourceRange: NSRange(location: 0, length: 12),
            accessibilityLabel: "Image source preview"
        )
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(images: FixedAppKitImageProvider())
        )

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 2),
                    styles: [.imageAttachment(.sourcePreview(previewRequest))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: configuration
        )

        #expect(attrs.count == 1)
        #expect(attrs[0].range == NSRange(location: 0, length: 1))
        #expect(attrs[0].attributes[.attachment] is NSTextAttachment)
    }

    @Test func appKitStyleApplierMarksSourcePreviewLabelForTabDrawing() throws {
        let baseFont = NSFont.systemFont(ofSize: 14)

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 7),
                    styles: [.imageAttachment(.sourcePreviewLabel("Preview"))]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: MarkdownEditorConfiguration()
        )

        #expect(attrs.count == 1)
        #expect(attrs[0].range == NSRange(location: 0, length: 7))
        #expect(attrs[0].attributes[.markdownSourcePreviewLabel] as? String == "Preview")
        #expect(attrs[0].attributes[.attachment] == nil)
        #expect(attrs[0].attributes[.foregroundColor] as? NSColor == NSColor.clear)
        #expect(attrs[0].attributes[.backgroundColor] as? NSColor == NSColor.clear)
        let font = try #require(attrs[0].attributes[.font] as? NSFont)
        #expect(font.pointSize < 1)
        let paragraphStyle = try #require(attrs[0].attributes[.paragraphStyle] as? NSParagraphStyle)
        #expect(paragraphStyle.minimumLineHeight >= 30)
        #expect(paragraphStyle.paragraphSpacing >= 18)
    }

    @Test func appKitStyleApplierIndentsSourcePreviewContentForContainerPadding() {
        let baseFont = NSFont.systemFont(ofSize: 14)

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 1),
                    styles: [.sourcePreviewContent]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: MarkdownEditorConfiguration()
        )

        let paragraph = attrs[0].attributes[.paragraphStyle] as? NSParagraphStyle
        #expect(paragraph?.firstLineHeadIndent == 24)
        #expect(paragraph?.headIndent == 24)
    }

    @Test func appKitStyleApplierMarksSourcePreviewContainerForTabDrawing() {
        let baseFont = NSFont.systemFont(ofSize: 14)

        let attrs = MarkdownStyleApplierAppKit.attributes(
            for: [
                StyledRangePlan(
                    range: NSRange(location: 0, length: 20),
                    styles: [.sourcePreviewContainer]
                )
            ],
            baseFont: baseFont,
            fontName: baseFont.fontName,
            codeFont: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            codeBackgroundColor: .red,
            configuration: MarkdownEditorConfiguration()
        )

        #expect(attrs.count == 1)
        #expect(attrs[0].range == NSRange(location: 0, length: 20))
        #expect(attrs[0].attributes[.markdownSourcePreviewContainer] as? Bool == true)
    }

    @Test func appKitURLImageProviderLoadsMarkdownImageSourceURL() throws {
        let expectedURL = try #require(URL(string: "https://octodex.github.com/images/minion.png"))
        let loader = RecordingAppKitDataLoader(data: try onePixelPNGData())
        let provider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            completion(loader.load(url))
        })
        let request = MarkdownImageRequest(altText: "Minion", source: expectedURL.absoluteString)

        let image = try #require(provider.image(for: request))
        _ = provider.image(for: request)

        #expect(image.size.width > 0)
        #expect(image.size.height > 0)
        #expect(loader.loadedURLs == [expectedURL])
    }

    @Test func appKitURLImageProviderResolvesImageRootURL() throws {
        let expectedURL = try #require(URL(string: "https://static.example.com/assets/blog/minion.png"))
        let loader = RecordingAppKitDataLoader(data: try onePixelPNGData())
        let provider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            completion(loader.load(url))
        })
        let request = MarkdownImageRequest(
            altText: "Minion",
            source: "/blog/minion.png",
            frontMatter: MarkdownFrontMatter(values: ["image-root-url": "https://static.example.com/assets"])
        )

        let image = try #require(provider.image(for: request))

        #expect(image.size.width > 0)
        #expect(image.size.height > 0)
        #expect(request.preferredSource == expectedURL.absoluteString)
        #expect(loader.loadedURLs == [expectedURL])
    }

    @Test func appKitURLImageProviderResolvesDocumentRelativeMarkdownImage() throws {
        let expectedURL = try #require(URL(string: "https://docs.example.com/notes/images/minion.png"))
        let documentURL = try #require(URL(string: "https://docs.example.com/notes/page.md"))
        let loader = RecordingAppKitDataLoader(data: try onePixelPNGData())
        let provider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            completion(loader.load(url))
        })
        let request = MarkdownImageRequest(
            altText: "Minion",
            source: "images/minion.png",
            documentURL: documentURL
        )

        let image = try #require(provider.image(for: request))

        #expect(image.size.width > 0)
        #expect(image.size.height > 0)
        #expect(request.documentRelativeResolvedSource == expectedURL.absoluteString)
        #expect(loader.loadedURLs == [expectedURL])
    }

    @Test func appKitURLImageProviderDefersRemoteLoadsThroughAsyncLoader() throws {
        let expectedURL = try #require(URL(string: "https://octodex.github.com/images/minion.png"))
        let loader = RecordingAsyncAppKitDataLoader(data: try onePixelPNGData())
        let provider = URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
            loader.load(url, completion: completion)
        })
        let request = MarkdownImageRequest(altText: "Minion", source: expectedURL.absoluteString)
        let initialFingerprint = provider.fingerprint()

        #expect(provider.image(for: request) == nil)
        #expect(provider.image(for: request) == nil)
        #expect(loader.loadedURLs == [expectedURL])
        #expect(provider.fingerprint() == initialFingerprint)

        loader.completeNext()

        let image = try #require(provider.image(for: request))
        #expect(image.size.width > 0)
        #expect(image.size.height > 0)
        #expect(provider.fingerprint() != initialFingerprint)
    }

    @Test func appKitWYSIWYGMarkdownImageLoadsURLAndCreatesAttachment() throws {
        let expectedURL = try #require(URL(string: "https://octodex.github.com/images/minion.png"))
        let loader = RecordingAppKitDataLoader(data: try onePixelPNGData())
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(
                images: URLLoadingEmbeddedImageProvider(asyncDataLoader: { url, completion in
                    completion(loader.load(url))
                })
            ),
            editingMode: .wysiwyg
        )
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: "![Minion](\(expectedURL.absoluteString))",
            mode: .wysiwyg
        )
        let display = displayState.display as NSString
        let imageRange = display.range(of: MarkdownDisplayService.objectReplacementCharacter)
        try #require(imageRange.location != NSNotFound)

        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            displayState: displayState,
            configuration: configuration
        )

        #expect(loader.loadedURLs == [expectedURL])
        #expect(attrs.contains { styledRange in
            styledRange.range == imageRange
                && styledRange.attributes[.attachment] is NSTextAttachment
        })
    }

    @Test func appKitMermaidPlaceholderRendererProducesImage() throws {
        let renderer = AppKitMermaidPlaceholderRenderer()
        let result = try #require(renderer.render(
            diagram: MermaidDiagramRequest(source: "graph TD\nA --> B"),
            theme: .default
        ))

        #expect(result.size.width > 0)
        #expect(result.size.height > 0)
        #expect(result.image.size == result.size)
    }

    @Test func appKitWYSIWYGStylerOnlyRendersScopedMermaidDiagrams() throws {
        let storage = """
        ```mermaid
        graph TD
        A --> B
        ```

        middle

        ```mermaid
        graph TD
        C --> D
        ```
        """
        let displayState = MarkdownDisplayService.makeDisplayState(from: storage, mode: .wysiwyg)
        let display = displayState.display as NSString
        let firstAtomRange = display.range(of: MarkdownDisplayService.objectReplacementCharacter)
        try #require(firstAtomRange.location != NSNotFound)
        let renderer = CountingAppKitMermaidRenderer()
        let configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(diagrams: renderer),
            editingMode: .wysiwyg
        )

        let attrs = MarkdownStyler.styleAttributes(
            text: displayState.display,
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: firstAtomRange.location,
            activeTokenIndices: [],
            scopedRanges: [firstAtomRange],
            displayState: displayState,
            configuration: configuration
        )

        #expect(!attrs.isEmpty)
        #expect(renderer.callCount == 1)
    }

    @Test func appKitNavigationDeleteFixtureKeepsHorizontalRuleAfterWikiLinkAsTarget() throws {
        let storageText = Self.navigationDeleteFixture(for: "horizontalRule")
        let nsText = storageText as NSString
        let targetCluster = "[[Lifecycle Wiki|lifecycle-wiki]]\n***\n<!-- navigation-target:horizontalRule:6 -->"
        let clusterRange = nsText.range(of: targetCluster)
        try #require(clusterRange.location != NSNotFound)

        let tokens = MarkdownParsedDocument.parse(storageText).tokens
        let rule = try #require(tokens.last { token in
            token.kind == .horizontalRule && NSLocationInRange(token.range.location, clusterRange)
        })

        #expect(nsText.substring(with: rule.range) == "***")
        #expect(!tokens.contains { token in
            token.kind == .heading && NSIntersectionRange(token.range, clusterRange).length > 0
        })
    }

    private static func navigationDeleteFixture(for identifier: String) -> String {
        let testSource = navigationSource(for: identifier)
        return navigationIdentifiers
            .filter { $0 != identifier }
            .enumerated()
            .map { index, otherIdentifier in
                """
                \(navigationSource(for: otherIdentifier))
                \(testSource)
                <!-- navigation-target:\(identifier):\(index) -->
                """
            }
            .joined(separator: "\n\n")
    }

    private static let navigationIdentifiers = [
        "heading1",
        "heading2",
        "bold",
        "italic",
        "strikethrough",
        "link",
        "wikiLink",
        "inlineCode",
        "codeBlock",
        "blockquote",
        "unorderedList",
        "orderedList",
        "taskList",
        "table",
        "image",
        "horizontalRule",
        "mermaid"
    ]

    private static var typoraPasteSmokeMarkdown: String {
        #"""
        # Markdown For Typora

        ## Overview

        **Markdown** is created by [John Gruber](http://daringfireball.net/), the original guideline is [here](http://daringfireball.net/projects/markdown/syntax).

        [toc]

        ## Block Elements

        ### Blockquotes

        ``` markdown
        > This is a blockquote with two paragraphs. This is first paragraph.
        >
        > This is second paragraph.



        > This is another blockquote with one paragraph. There is three empty line to separate two blockquote.
        ```

        ### Task List

        ``` markdown
        - [ ] a task list item
        - [ ] normal **formatting**, @mentions, #1234 refs
        - [x] completed
        ```

        ### (Fenced) Code Blocks

        ````gfm
        Here's an example:

        ```js
        function test() {
          console.log("notice the blank line before this function?");
        }
        ```

        syntax highlighting:
        ```ruby
        require 'redcarpet'
        markdown = Redcarpet.new("Hello World!")
        puts markdown.to_html
        ```
        ````

        ### Math Blocks

        $$
        \mathbf{V}_1 \times \mathbf{V}_2 =  \begin{vmatrix}
        \mathbf{i} & \mathbf{j} & \mathbf{k} \\
        \frac{\partial X}{\partial u} &  \frac{\partial Y}{\partial u} & 0 \\
        \frac{\partial X}{\partial v} &  \frac{\partial Y}{\partial v} & 0 \\
        \end{vmatrix}
        $$

        ``` markdown
        $$
        \mathbf{V}_1 \times \mathbf{V}_2 =  \begin{vmatrix}
        \mathbf{i} & \mathbf{j} & \mathbf{k} \\
        \end{vmatrix}
        $$
        ```

        ### Tables

        | Left-Aligned  | Center Aligned  | Right Aligned |
        | :------------ |:---------------:| -----:|
        | col 3 is      | some wordy text | $1600 |
        | col 2 is      | centered        |   $12 |
        | zebra stripes | are neat        |    $1 |

        ### Footnotes

        You can create footnotes like this[^footnote].

        [^footnote]: Here is the *text* of the **footnote**.

        ## Span Elements

        This is [an example](http://example.com/ "Title") inline link.

        `<i@typora.io>` becomes <i@typora.io>.

        ### Images

        ![Alt text](/path/to/img.jpg "Optional title")

        ### HTML

        <span style="color:red">this text is red</span>

        <iframe height='265' scrolling='no' title='Fancy Animated SVG Menu' src='http://codepen.io/example/embed/' frameborder='no' allowtransparency='true' allowfullscreen='true' style='width: 100%;'></iframe>

        <video src="xxx.mp4" />

        [GFM]: https://help.github.com/articles/github-flavored-markdown/
        """#
    }

    private static func navigationSource(for identifier: String) -> String {
        switch identifier {
        case "heading1":
            return "# Lifecycle H1 Heading"
        case "heading2":
            return "## Lifecycle H2 Heading"
        case "bold":
            return "**Lifecycle bold**"
        case "italic":
            return "*Lifecycle italic*"
        case "strikethrough":
            return "~~Lifecycle strikethrough~~"
        case "link":
            return "[Lifecycle link](https://example.com/lifecycle)"
        case "wikiLink":
            return "[[Lifecycle Wiki|lifecycle-wiki]]"
        case "inlineCode":
            return "Inline `lifecycleCode()` text"
        case "codeBlock":
            return """
            ```swift
            let lifecycle = "code block"
            print(lifecycle)
            ```
            """
        case "blockquote":
            return "> Lifecycle blockquote"
        case "unorderedList":
            return """
            + Lifecycle unordered
              * Lifecycle nested unordered
            """
        case "orderedList":
            return """
            7. Lifecycle ordered first
            1. Lifecycle ordered second
            """
        case "taskList":
            return "- [ ] Lifecycle task"
        case "table":
            return """
            | Option | Value |
            | :----- | ----: |
            | data | 42 |
            | engine | 108 |
            """
        case "image":
            return "![Lifecycle image](https://octodex.github.com/images/dojocat.jpg \"Lifecycle image\")"
        case "horizontalRule":
            return "***"
        case "mermaid":
            return """
            ```mermaid
            graph TD
              A[Lifecycle] --> B[Mermaid]
            ```
            """
        default:
            fatalError("Unknown navigation source \(identifier)")
        }
    }
}

private struct FixedAppKitMermaidRenderer: MermaidDiagramRenderer {
    func render(diagram: MermaidDiagramRequest, theme: MarkdownEditorTheme) -> MermaidRenderResult? {
        let size = CGSize(width: 48, height: 24)
        return MermaidRenderResult(image: NSImage(size: size), size: size)
    }
}

private struct FixedAppKitImageProvider: EmbeddedImageProvider {
    func image(for reference: EmbeddedImageRequest) -> NSImage? {
        NSImage(size: CGSize(width: 12, height: 12))
    }

    func image(for reference: MarkdownImageRequest) -> NSImage? {
        NSImage(size: CGSize(width: 12, height: 12))
    }

    func fingerprint() -> AnyHashable { 1 }
}

private final class RecordingAppKitDataLoader: @unchecked Sendable {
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

private final class RecordingAsyncAppKitDataLoader: @unchecked Sendable {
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

private final class CountingAppKitMermaidRenderer: MermaidDiagramRenderer, @unchecked Sendable {
    private(set) var callCount = 0

    func render(diagram: MermaidDiagramRequest, theme: MarkdownEditorTheme) -> MermaidRenderResult? {
        callCount += 1
        let size = CGSize(width: 48, height: 24)
        return MermaidRenderResult(image: NSImage(size: size), size: size)
    }
}

private final class NotificationUserInfoCapture: @unchecked Sendable {
    var userInfo: [AnyHashable: Any]?
}

private final class TrackingTextView: NSTextView {
    var scrolledRange: NSRange?

    override func scrollRangeToVisible(_ range: NSRange) {
        scrolledRange = range
    }
}

private final class SelectionGuardTextView: NSTextView {
    var forcedHasMarkedText = false
    var forcedSelectedRange: NSRange?

    override func hasMarkedText() -> Bool {
        forcedHasMarkedText || super.hasMarkedText()
    }

    override func selectedRange() -> NSRange {
        forcedSelectedRange ?? super.selectedRange()
    }
}

private struct FixedCompletionProvider: MarkdownCompletionProvider {
    let values: [String]

    func completions(for context: MarkdownCompletionContext) -> [String] {
        values.filter { $0.hasPrefix(context.partialWord) }
    }
}

@MainActor
private func findEditor(_ parent: NSView) -> NativeTextView? {
    if let view = parent as? NativeTextView { return view }
    for child in parent.subviews {
        if let view = findEditor(child) { return view }
    }
    return nil
}

@MainActor
private func makeInputMethodEditor(
    text: Binding<String>, mode: MarkdownEditingMode, selection: NSRange
) throws -> (NativeTextView, NativeTextViewCoordinator, NSWindow) {
    _ = NSApplication.shared
    let coordinator = NativeTextViewCoordinator(
        text: text, fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
        isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
    )
    coordinator.configuration = MarkdownEditorConfiguration(editingMode: mode)
    let state = MarkdownDisplayService.makeDisplayState(
        from: text.wrappedValue, mode: mode, configuration: coordinator.configuration.coreConfiguration
    )
    let view = NativeTextView(usingTextLayoutManager: true)
    view.configuration = coordinator.configuration
    view.allowsUndo = true
    view.string = state.display
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    try #require(window.makeFirstResponder(view))
    view.setSelectedRange(state.displayRange(forStorageRange: selection))
    view.delegate = coordinator
    coordinator.textView = view
    coordinator.lastSyncedText = text.wrappedValue
    coordinator.syncEditorSession(storageText: text.wrappedValue, displayState: state, displaySelection: view.selectedRange())
    return (view, coordinator, window)
}

@MainActor
private func makeCaretRevealFixture() throws -> (
    scrollView: ClampedScrollView,
    textView: NativeTextView,
    bridge: LayoutBridge,
    text: String
) {
    let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
    scrollView.borderType = .noBorder
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

    let textView = NativeTextView(usingTextLayoutManager: true)
    let font = NSFont.systemFont(ofSize: 14)
    textView.baseFont = font
    textView.font = font
    textView.textContainerInset = NSSize(width: 12, height: 12)
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    let textLayoutManager = try #require(textView.textLayoutManager)
    let bridge = LayoutBridge(textLayoutManager)
    textView.layoutBridge = bridge

    let text = (1...80)
        .map { String(format: "Line %03d for caret centering", $0) }
        .joined(separator: "\n")
    textView.string = text
    scrollView.documentView = textView
    textView.syncManagedWidth(to: scrollView)
    textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
    textView.recalcOverscroll(for: scrollView)
    return (scrollView, textView, bridge, text)
}

@MainActor
private func makeRenderedTableNativeTextViewFixture(
    state: MarkdownDisplayState,
    coordinator: NativeTextViewCoordinator,
    width: CGFloat = 360,
    height: CGFloat = 220
) throws -> (
    scrollView: ClampedScrollView,
    textView: NativeTextView,
    bridge: LayoutBridge
) {
    let font = NSFont.systemFont(ofSize: 14)
    let scrollView = ClampedScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    let textView = NativeTextView(usingTextLayoutManager: true)
    textView.configuration = coordinator.configuration
    textView.baseFont = font
    textView.font = font
    textView.textContainerInset = NSSize(width: 12, height: 12)
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    let textLayoutManager = try #require(textView.textLayoutManager)
    let bridge = LayoutBridge(textLayoutManager)
    textView.layoutBridge = bridge
    coordinator.layoutBridge = bridge
    textView.string = state.display
    textView.delegate = coordinator
    coordinator.textView = textView
    scrollView.documentView = textView
    textView.syncManagedWidth(to: scrollView)

    let fullRange = NSRange(location: 0, length: (state.display as NSString).length)
    textView.textStorage?.setAttributes([
        .font: font,
        .foregroundColor: NSColor.textColor
    ], range: fullRange)
    for styledRange in MarkdownStyler.styleAttributes(
        text: state.display,
        fontName: font.fontName,
        fontSize: font.pointSize,
        layoutBridge: bridge,
        caretLocation: 0,
        activeTokenIndices: [],
        displayState: state,
        configuration: coordinator.configuration
    ) {
        textView.textStorage?.addAttributes(styledRange.attributes, range: styledRange.range)
    }
    textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
    return (scrollView, textView, bridge)
}

private func onePixelPNGData() throws -> Data {
    try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII="))
}
#endif
