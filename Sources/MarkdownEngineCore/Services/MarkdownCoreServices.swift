//
//  MarkdownCoreServices.swift
//  MarkdownEngineCore
//
//  Platform-neutral service boundaries used by parser and styling-plan code.
//

import Foundation

// MARK: - Wiki Links

/// Resolves a wiki-link's display name to a stable storage identifier.
///
/// The core stores wiki-links as `[[Name|<id>]]` and displays them as
/// `[[Name]]`. The resolver maps a display name and document range to an
/// embedder-owned identifier.
public protocol WikiLinkResolver: Sendable {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution?
}

/// The result of resolving a wiki-link.
public struct WikiLinkResolution: Sendable, Equatable {
    public let id: String
    public let exists: Bool

    public init(id: String, exists: Bool) {
        self.id = id
        self.exists = exists
    }
}

/// Default resolver that never resolves anything.
public struct NoOpWikiLinkResolver: WikiLinkResolver {
    public init() {}
    public func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? { nil }
}

// MARK: - Syntax Highlighting

/// Platform-neutral syntax highlighting. The core returns token kinds and
/// ranges only; platform targets map token kinds to colors and fonts.
public protocol SyntaxHighlightingService: Sendable {
    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan]
}

public struct SyntaxHighlightSpan: Sendable, Equatable {
    public let range: NSRange
    public let tokenKind: String

    public init(range: NSRange, tokenKind: String) {
        self.range = range
        self.tokenKind = tokenKind
    }
}

/// Default syntax highlighter that emits no spans.
public struct NoOpSyntaxHighlightingService: SyntaxHighlightingService {
    public init() {}
    public func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] { [] }
}

// MARK: - Completion

public enum MarkdownCompletionKind: Sendable, Equatable {
    case text
    case emojiShortcode
}

public struct MarkdownCompletionContext: Sendable, Equatable {
    public let text: String
    public let selectedRange: NSRange
    public let partialWordRange: NSRange
    public let partialWord: String
    public let kind: MarkdownCompletionKind

    public init(
        text: String,
        selectedRange: NSRange,
        partialWordRange: NSRange,
        partialWord: String,
        kind: MarkdownCompletionKind = .text
    ) {
        self.text = text
        self.selectedRange = selectedRange
        self.partialWordRange = partialWordRange
        self.partialWord = partialWord
        self.kind = kind
    }

    public var emojiQuery: String? {
        guard kind == .emojiShortcode else { return nil }
        return partialWord.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
    }

    public static func make(
        text: String,
        selectedRange: NSRange,
        partialWordRange: NSRange
    ) -> MarkdownCompletionContext {
        let nsText = text as NSString
        var safeRange = clamped(partialWordRange, documentLength: nsText.length)
        var partialWord = nsText.substring(with: safeRange)
        var kind: MarkdownCompletionKind = .text

        if isEmojiCompletionWord(partialWord) {
            kind = .emojiShortcode
        } else if safeRange.location > 0,
                  nsText.character(at: safeRange.location - 1) == CharacterCode.colon,
                  isEmojiBoundary(before: safeRange.location - 1, in: nsText),
                  isEmojiCompletionTail(partialWord) {
            safeRange = NSRange(location: safeRange.location - 1, length: safeRange.length + 1)
            partialWord = nsText.substring(with: safeRange)
            kind = .emojiShortcode
        }

        return MarkdownCompletionContext(
            text: text,
            selectedRange: selectedRange,
            partialWordRange: safeRange,
            partialWord: partialWord,
            kind: kind
        )
    }

    private static func clamped(_ range: NSRange, documentLength: Int) -> NSRange {
        let location = min(max(range.location, 0), documentLength)
        let length = min(max(range.length, 0), max(0, documentLength - location))
        return NSRange(location: location, length: length)
    }

    private static func isEmojiCompletionWord(_ word: String) -> Bool {
        guard word.hasPrefix(":"),
              !word.dropFirst().contains(":") else {
            return false
        }
        return isEmojiCompletionTail(String(word.dropFirst()))
    }

    private static func isEmojiCompletionTail(_ word: String) -> Bool {
        word.unicodeScalars.allSatisfy { scalar in
            isEmojiShortcodeCharacter(UInt32(scalar.value))
        }
    }

    private static func isEmojiBoundary(before colonLocation: Int, in text: NSString) -> Bool {
        guard colonLocation > 0 else { return true }
        return !isEmojiShortcodeCharacter(UInt32(text.character(at: colonLocation - 1)))
    }

    private static func isEmojiShortcodeCharacter(_ value: UInt32) -> Bool {
        (65...90).contains(value)
            || (97...122).contains(value)
            || (48...57).contains(value)
            || value == CharacterCode.underscore
            || value == CharacterCode.plus
            || value == CharacterCode.hyphen
    }

    private enum CharacterCode {
        static let colon: unichar = 58
        static let underscore: UInt32 = 95
        static let plus: UInt32 = 43
        static let hyphen: UInt32 = 45
    }
}

/// Platform-neutral completion provider. AppKit can feed this into native
/// `NSTextView` completion; UIKit embedders can use it to drive a custom
/// candidate surface.
public protocol MarkdownCompletionProvider: Sendable {
    func completions(for context: MarkdownCompletionContext) -> [String]
}

public struct NoOpMarkdownCompletionProvider: MarkdownCompletionProvider {
    public init() {}
    public func completions(for context: MarkdownCompletionContext) -> [String] { [] }
}

// MARK: - Emoji Shortcodes

public struct MarkdownEmojiCandidate: Sendable, Equatable, Hashable {
    public let shortcode: String
    public let replacement: String
    public let displayText: String

    public init(shortcode: String, replacement: String, displayText: String? = nil) {
        self.shortcode = shortcode
        self.replacement = replacement
        self.displayText = displayText ?? ":\(shortcode):"
    }
}

public protocol EmojiShortcodeResolver: Sendable {
    func emoji(for shortcode: String) -> MarkdownEmojiCandidate?
    func completions(matching prefix: String) -> [MarkdownEmojiCandidate]
}

public struct NoOpEmojiShortcodeResolver: EmojiShortcodeResolver {
    public init() {}
    public func emoji(for shortcode: String) -> MarkdownEmojiCandidate? { nil }
    public func completions(matching prefix: String) -> [MarkdownEmojiCandidate] { [] }
}

public struct StaticEmojiShortcodeResolver: EmojiShortcodeResolver {
    private let candidatesByShortcode: [String: MarkdownEmojiCandidate]

    public init(candidates: [MarkdownEmojiCandidate]) {
        self.candidatesByShortcode = Dictionary(
            uniqueKeysWithValues: candidates.map { ($0.shortcode, $0) }
        )
    }

    public init(mapping: [String: String]) {
        self.init(candidates: mapping.map {
            MarkdownEmojiCandidate(shortcode: $0.key, replacement: $0.value)
        })
    }

    public func emoji(for shortcode: String) -> MarkdownEmojiCandidate? {
        candidatesByShortcode[shortcode]
    }

    public func completions(matching prefix: String) -> [MarkdownEmojiCandidate] {
        let normalizedPrefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        return candidatesByShortcode.values
            .filter { normalizedPrefix.isEmpty || $0.shortcode.hasPrefix(normalizedPrefix) }
            .sorted { $0.shortcode < $1.shortcode }
    }
}

public struct EmojiMarkdownCompletionProvider: MarkdownCompletionProvider {
    public enum CompletionText: Sendable, Equatable {
        case shortcode
        case replacement
        case displayText
    }

    private let resolver: any EmojiShortcodeResolver
    private let fallback: any MarkdownCompletionProvider
    private let completionText: CompletionText

    public init(
        resolver: any EmojiShortcodeResolver,
        fallback: any MarkdownCompletionProvider = NoOpMarkdownCompletionProvider(),
        completionText: CompletionText = .shortcode
    ) {
        self.resolver = resolver
        self.fallback = fallback
        self.completionText = completionText
    }

    public func completions(for context: MarkdownCompletionContext) -> [String] {
        guard context.kind == .emojiShortcode else {
            return fallback.completions(for: context)
        }
        let query = context.emojiQuery ?? context.partialWord
        return resolver.completions(matching: query).map { candidate in
            switch completionText {
            case .shortcode:
                return ":\(candidate.shortcode):"
            case .replacement:
                return candidate.replacement
            case .displayText:
                return candidate.displayText
            }
        }
    }
}
