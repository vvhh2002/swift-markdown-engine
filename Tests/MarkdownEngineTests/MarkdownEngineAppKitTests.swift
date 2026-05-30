#if canImport(AppKit)
import AppKit
import Foundation
import Testing
import SwiftUI
import MarkdownEngineCore
import MarkdownEngineDiagrams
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
        #expect((attrs[4].attributes[.markdownTableHeaderBackgroundColor] as? NSColor)?.isEqual(NSColor.green) == true)
        #expect((attrs[4].attributes[.backgroundColor] as? NSColor)?.isEqual(NSColor.green) == true)
        #expect((attrs[5].attributes[.horizontalRuleColor] as? NSColor)?.isEqual(NSColor.blue) == true)
        #expect((attrs[6].attributes[.backgroundColor] as? NSColor)?.isEqual(NSColor.magenta) == true)
    }

    @Test func appKitStylerKeepsHeadingStyleWhenWysiwygHeadingShowsSource() throws {
        let source = "# Title"
        let document = MarkdownParsedDocument.parse(source)
        let headingIndex = try #require(document.tokens.firstIndex { $0.kind == .heading })
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: source,
            mode: .wysiwyg,
            activeTokenIndices: [headingIndex]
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
            configuration: .default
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
        let ranges = MarkdownStyler.styleAttributes(
            text: text,
            fontName: NSFont.systemFont(ofSize: 14).fontName,
            fontSize: 14,
            caretLocation: 0,
            activeTokenIndices: [],
            configuration: .default
        )
        let markerRanges = [
            NSRange(location: 0, length: 2),
            NSRange(location: 8, length: 2),
            NSRange(location: 15, length: 4)
        ]

        for markerRange in markerRanges {
            #expect(ranges.contains {
                $0.range == markerRange
                    && $0.attributes[.foregroundColor] is NSColor
            })
            #expect(!ranges.contains {
                $0.range == markerRange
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
        let eventIndex = try #require(textView.pointerStaticClickInsertionIndex(forWindowPoint: event.locationInWindow))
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
        #expect(textView.selectedRange().location == selectedRange.location)
        #expect(textView.selectedRange().length == 0)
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
        let expectedEditorWidth = rawClipWidth - gutterWidth
        textView.syncManagedWidth(to: scrollView)

        #expect(abs(rawClipWidth - 320) <= 0.5)
        #expect(abs(textView.frame.width - expectedEditorWidth) <= 0.5)
        #expect(abs((textView.textContainer?.size.width ?? 0) - (expectedEditorWidth - 48)) <= 0.5)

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

        #expect(maxLineRight <= expectedEditorWidth + 0.5)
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

        #expect(storageText == "[[Node|node-id]]")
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

        let textView = NativeTextView()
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

        let textView = NativeTextView()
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

        let textView = NativeTextView()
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
        let storageText = "# [[Node|node-id]]"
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
        #expect(textView.string == "Node")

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
        var storageText = "# [[Node|node-id]]"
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
        textView.setSelectedRange((staleWysiwygState.display as NSString).range(of: "Node"))
        coordinator.textView = textView

        let shouldProceed = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "Edited"
        )

        #expect(!shouldProceed)
        #expect(textView.string == storageText)
        #expect(storageText == "# [[Node|node-id]]")
        #expect((textView.string as NSString).substring(with: textView.selectedRange()) == "Node")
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
        let storageText = "# [[Node|node-id]] and **bold**"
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
        textView.setSelectedRange((storageText as NSString).range(of: "Node"))
        coordinator.textView = textView

        let sourceSelection = sourceState.storageRange(forDisplayRange: textView.selectedRange())
        coordinator.configuration = MarkdownEditorConfiguration(editingMode: .wysiwyg)
        coordinator.rebuildTextStorageAndStyle(textView, from: storageText)
        let wysiwygState = try #require(coordinator.displayState)
        let displaySelection = wysiwygState.displayRange(forStorageRange: sourceSelection)
        textView.setSelectedRange(displaySelection)

        #expect(textView.string == "Node and bold")
        #expect((textView.string as NSString).substring(with: textView.selectedRange()) == "Node")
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
        textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)

        let displaySelection = (state.display as NSString).range(of: "A")
        #expect(displaySelection.location != NSNotFound)
        textView.setSelectedRange(displaySelection)
        coordinator.updateTableSelection(textView: textView)

        let tableSelection = try #require(reportedSelection)
        #expect(tableSelection.columnCount == 2)
        #expect(tableSelection.bodyRowCount == 1)
        #expect(tableSelection.selectedColumnIndex == 0)
        #expect(tableSelection.currentColumnAlignment == .left)
        #expect(tableSelection.rect.width > 0)
        #expect(tableSelection.rect.height > 0)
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
        var storageText = "Before **bold** *italic* ~~gone~~ [site](https://example.com) [[Node|node-id]] `code` After"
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
            (display: "Node", expectedSource: "[[Node]]"),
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
            #expect(!textView.string.contains("node-id"))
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
            #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)

            let selectedAfterActivation = textView.selectedRange()
            textView.setSelectedRange(NSRange(location: max(0, selectedAfterActivation.location - 1), length: 0))
            coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

            #expect(textView.string.contains(source))
            #expect(coordinator.displayState?.activeTokenIndices.isEmpty == false)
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
    @Test func appKitWysiwygDeleteCommandAtActiveWikiLinkLineStartAfterTableRevealsTableSource() throws {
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

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))

        #expect(handled)
        #expect(storageText.contains(#"| engine | 108 |[[Lifecycle Wiki|lifecycle-wiki]]"#))
        #expect(textView.string.contains("| Option | Value |"))
        #expect(!textView.string.contains("\tOption\tValue"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) == true)
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandAtActiveHeadingLineStartAfterTableRevealsTableSource() throws {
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

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(handled)
        #expect(storageText.contains(#"| engine | 108 |# Lifecycle H1 Heading"#))
        #expect(textView.string.contains("| Option | Value |"))
        #expect(!textView.string.contains("\tOption\tValue"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) == true)
    }

    @MainActor
    @Test func appKitWysiwygDeleteCommandInNavigationFixtureAfterTableRevealsTableSource() throws {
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

        let handled = coordinator.textView(textView, doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        coordinator.selectionEntryOrigin = .keyboard
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))

        #expect(handled)
        #expect(storageText.contains(#"| engine | 108 |# Lifecycle H1 Heading"#))
        #expect(textView.string.contains("| Option | Value |"))
        #expect(!textView.string.contains("\tOption\tValue"))
        #expect(coordinator.displayState?.sourceRevealTokenIndices.contains(tableIndex) == true)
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
        textView.delegate = coordinator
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
        textView.setSelectedRange(NSRange(location: trailingBoundary, length: 0))

        coordinator.selectionEntryOrigin = .pointer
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

        var storageText = "[[Node|node-id]]"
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
        textView.setSelectedRange((state.display as NSString).range(of: "Node"))

        coordinator.updateSelectionStates(textView)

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

private func onePixelPNGData() throws -> Data {
    try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII="))
}
#endif
