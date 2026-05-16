//
//  MarkdownTokenizer+BlockQuotes.swift
//  MarkdownEngineCore
//
//  Shared blockquote token parsing.
//

import Foundation

extension MarkdownTokenizer {
    private static let blockQuoteRegex = try! NSRegularExpression(
        pattern: #"^([ \t]{0,3})((?:>[ \t]?)+)([^\r\n]*)"#,
        options: [.anchorsMatchLines]
    )

    static func appendBlockQuoteTokens(
        in text: String,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in blockQuoteRegex.matches(in: text, options: [], range: fullRange) {
            let full = match.range(at: 0)
            if MarkdownDetection.isInsideCodeBlock(range: full, codeTokens: codeTokens) { continue }

            let content = match.range(at: 3)
            let marker = NSRange(
                location: full.location,
                length: max(0, content.location - full.location)
            )
            guard marker.length > 0 else { continue }

            tokens.append(MarkdownToken(
                kind: .blockQuote,
                range: full,
                contentRange: content,
                markerRanges: [marker]
            ))
        }
    }
}
