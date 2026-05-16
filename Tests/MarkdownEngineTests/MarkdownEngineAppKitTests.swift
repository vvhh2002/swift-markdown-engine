//
//  MarkdownEngineAppKitTests.swift
//  MarkdownEngineTests
//

import AppKit
import Foundation
import Testing
import MarkdownEngineCore
@testable import MarkdownEngineAppKit

@Suite("MarkdownEngineAppKit")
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

        #expect(attrs.count == 2)
        #expect(attrs[0].attributes[.font] is NSFont)
        #expect(attrs[0].attributes[.foregroundColor] is NSColor)
        #expect(attrs[1].attributes[.font] as? NSFont == codeFont)
        #expect(attrs[1].attributes[.backgroundColor] is NSColor)
    }

    @Test func appKitConfigurationExposesCoreConfiguration() {
        var config = MarkdownEditorConfiguration.default
        config.headings = HeadingStyle(fontMultipliers: [3, 2, 1.5, 1, 0.9, 0.8])
        config.textInsets = TextInsets(horizontal: 12, vertical: 8)

        #expect(config.coreConfiguration.headings.fontMultiplier(for: 1) == 3)
        #expect(config.coreConfiguration.textInsets.horizontal == 12)
        #expect(config.coreConfiguration.textInsets.vertical == 8)
    }
}
