//
//  MarkdownTokenizer+HorizontalRules.swift
//  MarkdownEngineCore
//
//  CommonMark thematic break recognition.
//

import Foundation

extension MarkdownTokenizer {
    private static let horizontalRuleRegex = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(?:(?:-[ \t]*){3,}|(?:_[ \t]*){3,}|(?:\*[ \t]*){3,})$"#,
        options: [.anchorsMatchLines]
    )

    static func appendHorizontalRuleTokens(
        in text: String,
        fullRange: NSRange,
        codeTokens: [MarkdownToken],
        to tokens: inout [MarkdownToken]
    ) {
        for match in horizontalRuleRegex.matches(in: text, options: [], range: fullRange) {
            let ruleRange = match.range(at: 0)
            guard ruleRange.length > 0 else { continue }
            guard !MarkdownDetection.isInsideCodeBlock(range: ruleRange, codeTokens: codeTokens) else { continue }
            tokens.append(MarkdownToken(
                kind: .horizontalRule,
                range: ruleRange,
                contentRange: NSRange(location: ruleRange.location, length: 0),
                markerRanges: [ruleRange]
            ))
        }
    }
}
