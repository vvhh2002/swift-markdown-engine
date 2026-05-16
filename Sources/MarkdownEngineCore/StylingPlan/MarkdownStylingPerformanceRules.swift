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
        decision(
            for: text,
            codeBlockCount: tokens.reduce(0) { partial, token in
                token.kind.isFencedCodeBlock ? partial + 1 : partial
            },
            policy: policy
        )
    }

    public static func decision(
        for document: MarkdownParsedDocument,
        policy: StylingPerformancePolicy = .default
    ) -> MarkdownStylingPerformanceDecision {
        decision(
            for: document.text,
            codeBlockCount: document.markup.descendants(includingSelf: true).reduce(0) { partial, node in
                node.kind.isFencedCodeBlockMarkup ? partial + 1 : partial
            },
            policy: policy
        )
    }

    private static func decision(
        for text: String,
        codeBlockCount: Int,
        policy: StylingPerformancePolicy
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

    public static func prefersScopedRestyling(
        for document: MarkdownParsedDocument,
        policy: StylingPerformancePolicy = .default
    ) -> Bool {
        decision(for: document, policy: policy).usesSimplifiedStyling
    }
}

private extension MarkdownMarkupKind {
    var isFencedCodeBlockMarkup: Bool {
        switch self {
        case .codeBlock, .mermaidBlock:
            return true
        default:
            return false
        }
    }
}
