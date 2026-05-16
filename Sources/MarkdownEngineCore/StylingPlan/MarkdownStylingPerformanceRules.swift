//
//  MarkdownStylingPerformanceRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral styling performance decisions.
//

import Foundation

public struct MarkdownStylingPerformanceDecision: Sendable, Equatable {
    public let usesSimplifiedStyling: Bool
    public let skipsSyntaxHighlighting: Bool

    public init(usesSimplifiedStyling: Bool, skipsSyntaxHighlighting: Bool) {
        self.usesSimplifiedStyling = usesSimplifiedStyling
        self.skipsSyntaxHighlighting = skipsSyntaxHighlighting
    }

    public static let full = MarkdownStylingPerformanceDecision(
        usesSimplifiedStyling: false,
        skipsSyntaxHighlighting: false
    )
}

public enum MarkdownStylingPerformanceRules {
    public static func decision(
        for text: String,
        tokens: [MarkdownToken],
        policy: StylingPerformancePolicy = .default
    ) -> MarkdownStylingPerformanceDecision {
        guard policy.isEnabled else { return .full }

        let lineCount = text.utf16.reduce(1) { partial, codeUnit in
            codeUnit == 0x0A ? partial + 1 : partial
        }
        if lineCount > policy.skipSyntaxHighlightingLineThreshold {
            return MarkdownStylingPerformanceDecision(usesSimplifiedStyling: true, skipsSyntaxHighlighting: true)
        }
        if lineCount > policy.simplifiedStylingLineThreshold {
            return MarkdownStylingPerformanceDecision(usesSimplifiedStyling: true, skipsSyntaxHighlighting: false)
        }

        let codeBlockCount = tokens.reduce(0) { partial, token in
            token.kind.isFencedCodeBlock ? partial + 1 : partial
        }
        if codeBlockCount > policy.skipSyntaxHighlightingCodeBlockCount {
            return MarkdownStylingPerformanceDecision(usesSimplifiedStyling: false, skipsSyntaxHighlighting: true)
        }

        return .full
    }

    public static func prefersScopedRestyling(
        for text: String,
        tokens: [MarkdownToken],
        policy: StylingPerformancePolicy = .default
    ) -> Bool {
        decision(for: text, tokens: tokens, policy: policy).usesSimplifiedStyling
    }
}
