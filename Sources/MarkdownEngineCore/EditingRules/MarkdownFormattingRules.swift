//
//  MarkdownFormattingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral edit rules for host-driven formatting commands.
//

import Foundation

public struct MarkdownBoldSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "boldSelectionState"
    public static let isBoldUserInfoKey = "isBold"

    public let isBold: Bool

    public init(isBold: Bool) {
        self.isBold = isBold
    }

    public static let active = MarkdownBoldSelectionState(isBold: true)
    public static let inactive = MarkdownBoldSelectionState(isBold: false)
}

public struct MarkdownItalicSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "italicSelectionState"
    public static let isItalicUserInfoKey = "isItalic"

    public let isItalic: Bool

    public init(isItalic: Bool) {
        self.isItalic = isItalic
    }

    public static let active = MarkdownItalicSelectionState(isItalic: true)
    public static let inactive = MarkdownItalicSelectionState(isItalic: false)
}

public struct MarkdownInlineCodeSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "inlineCodeSelectionState"
    public static let isInlineCodeUserInfoKey = "isInlineCode"

    public let isInlineCode: Bool

    public init(isInlineCode: Bool) {
        self.isInlineCode = isInlineCode
    }

    public static let active = MarkdownInlineCodeSelectionState(isInlineCode: true)
    public static let inactive = MarkdownInlineCodeSelectionState(isInlineCode: false)
}

public struct MarkdownHeadingSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "headingSelectionState"
    public static let isHeadingUserInfoKey = "isHeading"
    public static let levelUserInfoKey = "headingLevel"

    public let level: Int?

    public var isHeading: Bool {
        level != nil
    }

    public init(level: Int?) {
        if let level {
            self.level = max(1, min(level, 6))
        } else {
            self.level = nil
        }
    }

    public static let body = MarkdownHeadingSelectionState(level: nil)
}

public struct MarkdownHeadingEditCommand: Sendable, Equatable, Hashable {
    public static let notificationUserInfoKey = "heading"
    public static let legacyLevelUserInfoKey = "level"
    public static let bodyRawValue = "body"

    public let level: Int?

    public init(level: Int?) {
        if let level {
            self.level = max(1, min(level, 6))
        } else {
            self.level = nil
        }
    }

    public static let body = MarkdownHeadingEditCommand(level: nil)

    public static func heading(_ level: Int) -> MarkdownHeadingEditCommand {
        MarkdownHeadingEditCommand(level: level)
    }

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownHeadingEditCommand {
            self = command
            return
        }
        if let level = value as? Int {
            self = .heading(level)
            return
        }
        guard let rawValue = value as? String else { return nil }
        let lowercased = rawValue.lowercased()
        if lowercased == Self.bodyRawValue {
            self = .body
            return
        }
        if lowercased.hasPrefix("h"),
           let parsed = Int(lowercased.dropFirst()) {
            self = .heading(parsed)
            return
        }
        if let parsed = Int(lowercased) {
            self = .heading(parsed)
            return
        }
        return nil
    }
}

public struct MarkdownCodeBlockEditCommand: Sendable, Equatable, Hashable {
    public static let notificationUserInfoKey = "codeBlock"
    public static let languageUserInfoKey = "language"

    public let language: String?

    public init(language: String? = nil) {
        self.language = Self.normalizedLanguage(language)
    }

    public init(userInfo: [AnyHashable: Any]?) {
        if let value = userInfo?[Self.notificationUserInfoKey],
           let command = MarkdownCodeBlockEditCommand(userInfoValue: value) {
            self = command
            return
        }
        self.init(language: userInfo?[Self.languageUserInfoKey] as? String)
    }

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownCodeBlockEditCommand {
            self = command
            return
        }
        guard let language = value as? String else { return nil }
        self.init(language: language)
    }

    private static func normalizedLanguage(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

public struct MarkdownCodeBlockSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "codeBlockSelectionState"
    public static let isCodeBlockUserInfoKey = "isCodeBlock"
    public static let languageUserInfoKey = "codeBlockLanguage"

    public let isCodeBlock: Bool
    public let language: String?

    public init(isCodeBlock: Bool, language: String? = nil) {
        self.isCodeBlock = isCodeBlock
        guard isCodeBlock,
              let trimmed = language?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            self.language = nil
            return
        }
        self.language = trimmed
    }

    public static let none = MarkdownCodeBlockSelectionState(isCodeBlock: false)
}

public struct MarkdownLinkEditCommand: Sendable, Equatable, Hashable {
    public static let notificationUserInfoKey = "link"
    public static let urlUserInfoKey = "url"
    public static let removeRawValue = "remove"

    public let url: String?
    public let removesLink: Bool

    public init(url: String, removesLink: Bool = false) {
        self.url = Self.normalizedURL(url)
        self.removesLink = removesLink
    }

    private init(url: String?, removesLink: Bool) {
        self.url = url.flatMap(Self.normalizedURL)
        self.removesLink = removesLink
    }

    public static let remove = MarkdownLinkEditCommand(url: nil, removesLink: true)

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownLinkEditCommand {
            self = command
            return
        }
        guard let rawValue = value as? String else { return nil }
        if rawValue.lowercased() == Self.removeRawValue {
            self = .remove
            return
        }
        guard let url = Self.normalizedURL(rawValue) else { return nil }
        self.init(url: url)
    }

    public init?(userInfo: [AnyHashable: Any]?) {
        if let value = userInfo?[Self.notificationUserInfoKey],
           let command = MarkdownLinkEditCommand(userInfoValue: value) {
            self = command
            return
        }
        guard let url = userInfo?[Self.urlUserInfoKey] as? String,
              let normalizedURL = Self.normalizedURL(url) else {
            return nil
        }
        self.init(url: normalizedURL)
    }

    private static func normalizedURL(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct MarkdownLinkSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "linkSelectionState"
    public static let isLinkUserInfoKey = "isLink"
    public static let urlUserInfoKey = "linkURL"
    public static let textUserInfoKey = "linkText"

    public let isLink: Bool
    public let url: String?
    public let text: String?

    public init(isLink: Bool, url: String? = nil, text: String? = nil) {
        self.isLink = isLink
        self.url = isLink ? url : nil
        self.text = isLink ? text : nil
    }

    public static let none = MarkdownLinkSelectionState(isLink: false)
}

public struct MarkdownWikiLinkEditCommand: Sendable, Equatable, Hashable {
    public static let notificationUserInfoKey = "wikiLink"
    public static let displayNameUserInfoKey = "displayName"
    public static let idUserInfoKey = "id"
    public static let removeRawValue = "remove"

    public let displayName: String?
    public let id: String?
    public let removesWikiLink: Bool

    public init(displayName: String? = nil, id: String? = nil) {
        self.displayName = Self.normalized(displayName)
        self.id = Self.normalized(id)
        self.removesWikiLink = false
    }

    private init(displayName: String?, id: String?, removesWikiLink: Bool) {
        self.displayName = Self.normalized(displayName)
        self.id = Self.normalized(id)
        self.removesWikiLink = removesWikiLink
    }

    public static let remove = MarkdownWikiLinkEditCommand(displayName: nil, id: nil, removesWikiLink: true)

    public init(userInfo: [AnyHashable: Any]?) {
        if let value = userInfo?[Self.notificationUserInfoKey],
           let command = MarkdownWikiLinkEditCommand(userInfoValue: value) {
            self = command
            return
        }
        self.init(
            displayName: userInfo?[Self.displayNameUserInfoKey] as? String,
            id: userInfo?[Self.idUserInfoKey] as? String
        )
    }

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownWikiLinkEditCommand {
            self = command
            return
        }
        guard let rawValue = value as? String else { return nil }
        if rawValue.lowercased() == Self.removeRawValue {
            self = .remove
            return
        }
        self.init(displayName: rawValue)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

public struct MarkdownWikiLinkSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "wikiLinkSelectionState"
    public static let isWikiLinkUserInfoKey = "isWikiLink"
    public static let displayNameUserInfoKey = "wikiLinkDisplayName"
    public static let idUserInfoKey = "wikiLinkID"

    public let isWikiLink: Bool
    public let displayName: String?
    public let id: String?

    public init(isWikiLink: Bool, displayName: String? = nil, id: String? = nil) {
        self.isWikiLink = isWikiLink
        self.displayName = isWikiLink ? displayName : nil
        self.id = isWikiLink ? id : nil
    }

    public static let none = MarkdownWikiLinkSelectionState(isWikiLink: false)
}

public enum MarkdownListSelectionKind: String, Sendable, Equatable {
    case unordered
    case ordered
    case task
}

public enum MarkdownListEditCommand: String, Sendable, Equatable, Hashable, CaseIterable {
    case unordered
    case ordered
    case task

    public static let notificationUserInfoKey = "command"

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownListEditCommand {
            self = command
            return
        }
        guard let rawValue = value as? String,
              let command = MarkdownListEditCommand(rawValue: rawValue) else {
            return nil
        }
        self = command
    }
}

public struct MarkdownListSelectionState: Sendable, Equatable {
    public static let notificationUserInfoKey = "listSelectionState"
    public static let isListUserInfoKey = "isList"
    public static let kindUserInfoKey = "listKind"

    public let kind: MarkdownListSelectionKind?

    public var isList: Bool {
        kind != nil
    }

    public var kindRawValue: String? {
        kind?.rawValue
    }

    public init(kind: MarkdownListSelectionKind?) {
        self.kind = kind
    }

    public static let none = MarkdownListSelectionState(kind: nil)
}

public enum MarkdownFormattingRules {
    public static let unorderedListPrefix = "\t• "
    public static let orderedListPrefix = "1. "
    public static let taskListPrefix = "- [ ] "

    public static func toggleBold(text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        toggleEmphasis(
            text: text,
            selectedRange: selectedRange,
            marker: "**",
            matches: { kind in
                if case .strong = kind { return true }
                if case .strongEmphasis = kind { return true }
                return false
            },
            replacementForNode: { node in
                if case .strongEmphasis = node.kind { return ("*", "*") }
                return ("", "")
            }
        )
    }

    public static func toggleItalic(text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        toggleEmphasis(
            text: text,
            selectedRange: selectedRange,
            marker: "*",
            matches: { kind in
                if case .emphasis = kind { return true }
                if case .strongEmphasis = kind { return true }
                return false
            },
            replacementForNode: { node in
                if case .strongEmphasis = node.kind { return ("**", "**") }
                return ("", "")
            }
        )
    }

    public static func toggleInlineCode(text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        if let node = enclosingNode(text: text, selectedRange: selectedRange, matches: { kind in
            if case .inlineCode = kind { return true }
            return false
        }),
           let contentRange = node.contentRange {
            let content = nsText.substring(with: contentRange)
            return MarkdownTextEdit(
                range: node.range,
                replacement: content,
                selectedRange: NSRange(location: node.range.location, length: (content as NSString).length)
            )
        }

        if selectedRange.length > 0,
           nsText.substring(with: selectedRange).rangeOfCharacter(from: .newlines) != nil {
            return nil
        }

        if selectedRange.length == 0 {
            return MarkdownTextEdit(
                range: selectedRange,
                replacement: "``",
                selectedRange: NSRange(location: selectedRange.location + 1, length: 0)
            )
        }

        return wrapSelection(in: nsText, selectedRange: selectedRange, marker: "`")
    }

    public static func toggleCodeBlock(
        command: MarkdownCodeBlockEditCommand = MarkdownCodeBlockEditCommand(),
        text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        if let node = enclosingNode(text: text, selectedRange: selectedRange, matches: { kind in
            if case .codeBlock = kind { return true }
            return false
        }),
           let contentRange = node.contentRange {
            let content = nsText.substring(with: contentRange)
            return MarkdownTextEdit(
                range: node.range,
                replacement: content,
                selectedRange: NSRange(location: node.range.location, length: (content as NSString).length)
            )
        }

        let language = command.language ?? ""
        let openingFence = "```" + language + "\n"
        if selectedRange.length == 0 {
            let replacement = openingFence + "\n```"
            return MarkdownTextEdit(
                range: selectedRange,
                replacement: replacement,
                selectedRange: NSRange(location: selectedRange.location + (openingFence as NSString).length, length: 0)
            )
        }

        let blockRange = selectedLineRange(in: nsText, selectedRange: selectedRange)
        let selectedText = nsText.substring(with: blockRange)
        let content = selectedText.hasSuffix("\n") ? selectedText : selectedText + "\n"
        let replacement = openingFence + content + "```"
        return MarkdownTextEdit(
            range: blockRange,
            replacement: replacement,
            selectedRange: NSRange(
                location: blockRange.location + (openingFence as NSString).length,
                length: (selectedText as NSString).length
            )
        )
    }

    public static func applyLink(
        command: MarkdownLinkEditCommand,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        if let node = enclosingNode(text: text, selectedRange: selectedRange, matches: { kind in
            if case .link = kind { return true }
            return false
        }),
           let contentRange = node.contentRange {
            let content = nsText.substring(with: contentRange)
            if command.removesLink {
                return MarkdownTextEdit(
                    range: node.range,
                    replacement: content,
                    selectedRange: NSRange(location: node.range.location, length: (content as NSString).length)
                )
            }
            guard let url = command.url else { return nil }
            let replacement = "[\(content)](\(url))"
            return MarkdownTextEdit(
                range: node.range,
                replacement: replacement,
                selectedRange: NSRange(location: node.range.location + 1, length: (content as NSString).length)
            )
        }

        guard !command.removesLink,
              let url = command.url else {
            return nil
        }
        if selectedRange.length > 0,
           nsText.substring(with: selectedRange).rangeOfCharacter(from: .newlines) != nil {
            return nil
        }

        if selectedRange.length == 0 {
            let replacement = "[\(url)](\(url))"
            return MarkdownTextEdit(
                range: selectedRange,
                replacement: replacement,
                selectedRange: NSRange(location: selectedRange.location + 1, length: (url as NSString).length)
            )
        }

        let original = nsText.substring(with: selectedRange) as NSString
        let leadingWhitespaceLength = leadingWhitespaceLength(in: original)
        let trailingWhitespaceLength = trailingWhitespaceLength(in: original, after: leadingWhitespaceLength)
        let coreLength = max(0, original.length - leadingWhitespaceLength - trailingWhitespaceLength)
        guard coreLength > 0 else { return nil }

        let leading = original.substring(with: NSRange(location: 0, length: leadingWhitespaceLength))
        let core = original.substring(with: NSRange(location: leadingWhitespaceLength, length: coreLength))
        let trailing = original.substring(
            with: NSRange(location: leadingWhitespaceLength + coreLength, length: trailingWhitespaceLength)
        )
        let replacement = leading + "[\(core)](\(url))" + trailing
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: selectedRange.location + leadingWhitespaceLength + 1, length: coreLength)
        )
    }

    public static func applyWikiLink(
        command: MarkdownWikiLinkEditCommand = MarkdownWikiLinkEditCommand(),
        text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        if let node = enclosingNode(text: text, selectedRange: selectedRange, matches: { kind in
            if case .wikiLink = kind { return true }
            return false
        }),
           let parts = wikiLinkParts(from: node, in: nsText) {
            if command.removesWikiLink {
                return MarkdownTextEdit(
                    range: node.range,
                    replacement: parts.displayName,
                    selectedRange: NSRange(location: node.range.location, length: (parts.displayName as NSString).length)
                )
            }
            let displayName = command.displayName ?? parts.displayName
            let id = command.id ?? parts.id
            let replacement = wikiLinkStorageFragment(displayName: displayName, id: id)
            return MarkdownTextEdit(
                range: node.range,
                replacement: replacement,
                selectedRange: NSRange(location: node.range.location + 2, length: (displayName as NSString).length)
            )
        }

        guard !command.removesWikiLink else { return nil }

        if selectedRange.length > 0,
           nsText.substring(with: selectedRange).rangeOfCharacter(from: .newlines) != nil {
            return nil
        }

        if selectedRange.length == 0 {
            let displayName = command.displayName ?? "Link"
            let replacement = wikiLinkStorageFragment(displayName: displayName, id: command.id)
            return MarkdownTextEdit(
                range: selectedRange,
                replacement: replacement,
                selectedRange: NSRange(location: selectedRange.location + 2, length: (displayName as NSString).length)
            )
        }

        let original = nsText.substring(with: selectedRange) as NSString
        let leadingWhitespaceLength = leadingWhitespaceLength(in: original)
        let trailingWhitespaceLength = trailingWhitespaceLength(in: original, after: leadingWhitespaceLength)
        let coreLength = max(0, original.length - leadingWhitespaceLength - trailingWhitespaceLength)
        guard coreLength > 0 else { return nil }

        let leading = original.substring(with: NSRange(location: 0, length: leadingWhitespaceLength))
        let selectedName = original.substring(with: NSRange(location: leadingWhitespaceLength, length: coreLength))
        let trailing = original.substring(
            with: NSRange(location: leadingWhitespaceLength + coreLength, length: trailingWhitespaceLength)
        )
        let displayName = command.displayName ?? selectedName
        let replacement = leading + wikiLinkStorageFragment(displayName: displayName, id: command.id) + trailing
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: selectedRange.location + leadingWhitespaceLength + 2, length: (displayName as NSString).length)
        )
    }

    public static func applyHeading(level: Int, text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        applyHeading(command: .heading(level), text: text, selectedRange: selectedRange)
    }

    public static func applyHeading(
        command: MarkdownHeadingEditCommand,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }

        let lineRange = nsText.lineRange(for: NSRange(location: min(selectedRange.location, nsText.length), length: 0))
        let originalLine = nsText.substring(with: lineRange)
        let lineNSString = originalLine as NSString
        let hasNewline = lineNSString.length > 0
            && lineNSString.substring(with: NSRange(location: lineNSString.length - 1, length: 1)) == "\n"
        let bodyRange = NSRange(location: 0, length: lineNSString.length - (hasNewline ? 1 : 0))
        let rawBody = lineNSString.substring(with: bodyRange).trimmingCharacters(in: .whitespaces)
        var content = rawBody
        while content.hasPrefix("#") {
            content.removeFirst()
        }
        content = content.trimmingCharacters(in: .whitespaces)

        let prefix = command.level.map { String(repeating: "#", count: $0) + " " } ?? ""
        let replacement = prefix + content + (hasNewline ? "\n" : "")
        return MarkdownTextEdit(
            range: lineRange,
            replacement: replacement,
            selectedRange: NSRange(
                location: lineRange.location + prefix.utf16.count,
                length: (content as NSString).length
            )
        )
    }

    public static func applyUnorderedList(text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        applyList(prefix: unorderedListPrefix, text: text, selectedRange: selectedRange)
    }

    public static func applyOrderedList(text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        applyList(prefix: orderedListPrefix, text: text, selectedRange: selectedRange)
    }

    public static func applyList(
        command: MarkdownListEditCommand,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        switch command {
        case .unordered:
            return applyUnorderedList(text: text, selectedRange: selectedRange)
        case .ordered:
            return applyOrderedList(text: text, selectedRange: selectedRange)
        case .task:
            return applyList(prefix: taskListPrefix, text: text, selectedRange: selectedRange)
        }
    }

    public static func applyList(prefix: String, text: String, selectedRange: NSRange) -> MarkdownTextEdit? {
        guard !prefix.isEmpty else { return nil }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        let lineRange = nsText.lineRange(for: NSRange(location: min(selectedRange.location, nsText.length), length: 0))
        let originalLine = nsText.substring(with: lineRange)
        let lineNSString = originalLine as NSString
        let hasNewline = lineNSString.length > 0
            && lineNSString.substring(with: NSRange(location: lineNSString.length - 1, length: 1)) == "\n"
        let bodyLength = lineNSString.length - (hasNewline ? 1 : 0)
        var content = lineNSString.substring(with: NSRange(location: 0, length: bodyLength))
        if content.hasPrefix(prefix) {
            content = String(content.dropFirst(prefix.count))
        }
        let replacement = prefix + content + (hasNewline ? "\n" : "")
        return MarkdownTextEdit(
            range: lineRange,
            replacement: replacement,
            selectedRange: NSRange(
                location: lineRange.location + (prefix as NSString).length,
                length: (content as NSString).length
            )
        )
    }

    public static func isSelectionBold(text: String, selectedRange: NSRange) -> Bool {
        isSelectionBold(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func isSelectionBold(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        enclosingNode(document: document, selectedRange: selectedRange) { kind in
            if case .strong = kind { return true }
            if case .strongEmphasis = kind { return true }
            return false
        } != nil
    }

    public static func boldSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownBoldSelectionState {
        MarkdownBoldSelectionState(isBold: isSelectionBold(text: text, selectedRange: selectedRange))
    }

    public static func boldSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownBoldSelectionState {
        MarkdownBoldSelectionState(isBold: isSelectionBold(document: document, selectedRange: selectedRange))
    }

    public static func isSelectionItalic(text: String, selectedRange: NSRange) -> Bool {
        isSelectionItalic(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func isSelectionItalic(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        enclosingNode(document: document, selectedRange: selectedRange) { kind in
            if case .emphasis = kind { return true }
            if case .strongEmphasis = kind { return true }
            return false
        } != nil
    }

    public static func italicSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownItalicSelectionState {
        MarkdownItalicSelectionState(isItalic: isSelectionItalic(text: text, selectedRange: selectedRange))
    }

    public static func italicSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownItalicSelectionState {
        MarkdownItalicSelectionState(isItalic: isSelectionItalic(document: document, selectedRange: selectedRange))
    }

    public static func isSelectionInlineCode(text: String, selectedRange: NSRange) -> Bool {
        isSelectionInlineCode(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func isSelectionInlineCode(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        enclosingNode(document: document, selectedRange: selectedRange) { kind in
            if case .inlineCode = kind { return true }
            return false
        } != nil
    }

    public static func inlineCodeSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownInlineCodeSelectionState {
        MarkdownInlineCodeSelectionState(isInlineCode: isSelectionInlineCode(text: text, selectedRange: selectedRange))
    }

    public static func inlineCodeSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownInlineCodeSelectionState {
        MarkdownInlineCodeSelectionState(isInlineCode: isSelectionInlineCode(document: document, selectedRange: selectedRange))
    }

    public static func isSelectionCodeBlock(text: String, selectedRange: NSRange) -> Bool {
        codeBlockSelectionState(text: text, selectedRange: selectedRange).isCodeBlock
    }

    public static func isSelectionCodeBlock(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        codeBlockSelectionState(document: document, selectedRange: selectedRange).isCodeBlock
    }

    public static func codeBlockSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownCodeBlockSelectionState {
        codeBlockSelectionState(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func codeBlockSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownCodeBlockSelectionState {
        guard let node = enclosingNode(document: document, selectedRange: selectedRange, matches: { kind in
            if case .codeBlock = kind { return true }
            return false
        }) else {
            return .none
        }
        let language: String?
        if case .codeBlock(let nodeLanguage) = node.kind {
            language = nodeLanguage
        } else {
            language = nil
        }
        return MarkdownCodeBlockSelectionState(
            isCodeBlock: true,
            language: language
        )
    }

    public static func isSelectionLink(text: String, selectedRange: NSRange) -> Bool {
        linkSelectionState(text: text, selectedRange: selectedRange).isLink
    }

    public static func isSelectionLink(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        linkSelectionState(document: document, selectedRange: selectedRange).isLink
    }

    public static func linkSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownLinkSelectionState {
        linkSelectionState(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func linkSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownLinkSelectionState {
        let nsText = document.text as NSString
        guard let node = enclosingNode(document: document, selectedRange: selectedRange, matches: { kind in
            if case .link = kind { return true }
            return false
        }),
              let contentRange = node.contentRange,
              let url = linkDestination(from: node, in: nsText) else {
            return .none
        }
        return MarkdownLinkSelectionState(
            isLink: true,
            url: url,
            text: nsText.substring(with: contentRange)
        )
    }

    public static func isSelectionWikiLink(text: String, selectedRange: NSRange) -> Bool {
        wikiLinkSelectionState(text: text, selectedRange: selectedRange).isWikiLink
    }

    public static func isSelectionWikiLink(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        wikiLinkSelectionState(document: document, selectedRange: selectedRange).isWikiLink
    }

    public static func wikiLinkSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownWikiLinkSelectionState {
        wikiLinkSelectionState(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func wikiLinkSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownWikiLinkSelectionState {
        let nsText = document.text as NSString
        guard let node = enclosingNode(document: document, selectedRange: selectedRange, matches: { kind in
            if case .wikiLink = kind { return true }
            return false
        }),
              let parts = wikiLinkParts(from: node, in: nsText) else {
            return .none
        }
        return MarkdownWikiLinkSelectionState(
            isWikiLink: true,
            displayName: parts.displayName,
            id: parts.id
        )
    }

    public static func isSelectionHeading(level: Int, text: String, selectedRange: NSRange) -> Bool {
        let clampedLevel = max(1, min(level, 6))
        return headingSelectionState(text: text, selectedRange: selectedRange).level == clampedLevel
    }

    public static func isSelectionHeading(
        level: Int,
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        let clampedLevel = max(1, min(level, 6))
        return headingSelectionState(document: document, selectedRange: selectedRange).level == clampedLevel
    }

    public static func headingSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownHeadingSelectionState {
        headingSelectionState(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func headingSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownHeadingSelectionState {
        let nsText = document.text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length else {
            return .body
        }
        guard let node = enclosingNode(document: document, selectedRange: selectedRange, matches: { kind in
            if case .heading = kind { return true }
            return false
        }),
              case .heading(let level) = node.kind else {
            return .body
        }
        return MarkdownHeadingSelectionState(level: level)
    }

    public static func isSelectionList(text: String, selectedRange: NSRange) -> Bool {
        listSelectionState(text: text, selectedRange: selectedRange).isList
    }

    public static func isSelectionList(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> Bool {
        listSelectionState(document: document, selectedRange: selectedRange).isList
    }

    public static func listSelectionState(
        text: String,
        selectedRange: NSRange
    ) -> MarkdownListSelectionState {
        listSelectionState(
            document: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func listSelectionState(
        document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownListSelectionState {
        let nsText = document.text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length else {
            return .none
        }
        guard let node = enclosingNode(document: document, selectedRange: selectedRange, matches: { kind in
            if case .listItem = kind { return true }
            return false
        }),
              case .listItem(_, let orderedNumber, _, let checked) = node.kind else {
            return .none
        }
        if checked != nil {
            return MarkdownListSelectionState(kind: .task)
        }
        if orderedNumber != nil {
            return MarkdownListSelectionState(kind: .ordered)
        }
        return MarkdownListSelectionState(kind: .unordered)
    }

    private static func toggleEmphasis(
        text: String,
        selectedRange: NSRange,
        marker: String,
        matches: (MarkdownMarkupKind) -> Bool,
        replacementForNode: (MarkdownMarkupNode) -> (left: String, right: String)
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else {
            return nil
        }

        if let node = enclosingNode(text: text, selectedRange: selectedRange, matches: matches),
           let contentRange = node.contentRange {
            let replacements = replacementForNode(node)
            let content = nsText.substring(with: contentRange)
            let replacement = replacements.left + content + replacements.right
            return MarkdownTextEdit(
                range: node.range,
                replacement: replacement,
                selectedRange: NSRange(
                    location: node.range.location + (replacements.left as NSString).length,
                    length: (content as NSString).length
                )
            )
        }

        if selectedRange.length == 0 {
            let insertion = marker + marker
            return MarkdownTextEdit(
                range: selectedRange,
                replacement: insertion,
                selectedRange: NSRange(location: selectedRange.location + (marker as NSString).length, length: 0)
            )
        }

        return wrapSelection(in: nsText, selectedRange: selectedRange, marker: marker)
    }

    private static func wrapSelection(in text: NSString, selectedRange: NSRange, marker: String) -> MarkdownTextEdit? {
        let original = text.substring(with: selectedRange) as NSString
        let leadingWhitespaceLength = leadingWhitespaceLength(in: original)
        let trailingWhitespaceLength = trailingWhitespaceLength(in: original, after: leadingWhitespaceLength)
        let coreLength = max(0, original.length - leadingWhitespaceLength - trailingWhitespaceLength)
        let leading = original.substring(with: NSRange(location: 0, length: leadingWhitespaceLength))
        let core = original.substring(with: NSRange(location: leadingWhitespaceLength, length: coreLength))
        let trailing = original.substring(
            with: NSRange(location: leadingWhitespaceLength + coreLength, length: trailingWhitespaceLength)
        )
        let replacement = leading + marker + core + marker + trailing
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: NSRange(
                location: selectedRange.location + leadingWhitespaceLength + (marker as NSString).length,
                length: coreLength
            )
        )
    }

    private static func selectedLineRange(in text: NSString, selectedRange: NSRange) -> NSRange {
        let startLocation = min(selectedRange.location, text.length)
        let endLocation = min(NSMaxRange(selectedRange), text.length)
        let lowerLineRange = text.lineRange(for: NSRange(location: startLocation, length: 0))
        let upperLocation = max(startLocation, endLocation - 1)
        let upperLineRange = text.lineRange(for: NSRange(location: upperLocation, length: 0))
        let location = lowerLineRange.location
        return NSRange(location: location, length: NSMaxRange(upperLineRange) - location)
    }

    private static func enclosingNode(
        text: String,
        selectedRange: NSRange,
        matches: (MarkdownMarkupKind) -> Bool
    ) -> MarkdownMarkupNode? {
        enclosingNode(
            text: text,
            markup: MarkdownMarkupParser.parse(text),
            selectedRange: selectedRange,
            matches: matches
        )
    }

    private static func enclosingNode(
        document: MarkdownParsedDocument,
        selectedRange: NSRange,
        matches: (MarkdownMarkupKind) -> Bool
    ) -> MarkdownMarkupNode? {
        enclosingNode(
            text: document.text,
            markup: document.markup,
            selectedRange: selectedRange,
            matches: matches
        )
    }

    private static func enclosingNode(
        text: String,
        markup: MarkdownMarkupNode,
        selectedRange: NSRange,
        matches: (MarkdownMarkupKind) -> Bool
    ) -> MarkdownMarkupNode? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length else {
            return nil
        }

        return markup.descendants(includingSelf: true)
            .filter { node in
                matches(node.kind)
                    && selectedRange.location >= node.range.location
                    && NSMaxRange(selectedRange) <= NSMaxRange(node.range)
            }
            .sorted { lhs, rhs in
                if lhs.range.length == rhs.range.length {
                    return lhs.range.location > rhs.range.location
                }
                return lhs.range.length < rhs.range.length
            }
            .first
    }

    private static func linkDestination(from node: MarkdownMarkupNode, in text: NSString) -> String? {
        guard case .link = node.kind,
              node.markerRanges.count >= 4 else {
            return nil
        }
        let openParen = node.markerRanges[2]
        let closeParen = node.markerRanges[3]
        let urlRange = NSRange(
            location: openParen.location + openParen.length,
            length: closeParen.location - (openParen.location + openParen.length)
        )
        guard urlRange.location >= 0,
              urlRange.length >= 0,
              NSMaxRange(urlRange) <= text.length else {
            return nil
        }
        return text.substring(with: urlRange)
    }

    private static func wikiLinkStorageFragment(displayName: String, id: String?) -> String {
        if let id, !id.isEmpty {
            return "[[\(displayName)|\(id)]]"
        }
        return "[[\(displayName)]]"
    }

    private static func wikiLinkParts(
        from node: MarkdownMarkupNode,
        in text: NSString
    ) -> (displayName: String, id: String?)? {
        guard case .wikiLink = node.kind,
              let contentRange = node.contentRange,
              contentRange.location >= 0,
              NSMaxRange(contentRange) <= text.length,
              let closingMarker = node.markerRanges.last else {
            return nil
        }
        let displayName = text.substring(with: contentRange)
        let idStart = NSMaxRange(contentRange)
        guard idStart < closingMarker.location else {
            return (displayName, nil)
        }
        let tailRange = NSRange(location: idStart, length: closingMarker.location - idStart)
        guard tailRange.length > 1,
              text.substring(with: NSRange(location: tailRange.location, length: 1)) == "|" else {
            return (displayName, nil)
        }
        let idRange = NSRange(location: tailRange.location + 1, length: tailRange.length - 1)
        let id = text.substring(with: idRange)
        return (displayName, id.isEmpty ? nil : id)
    }

    private static func leadingWhitespaceLength(in text: NSString) -> Int {
        var length = 0
        while length < text.length, isWhitespace(text.character(at: length)) {
            length += 1
        }
        return length
    }

    private static func trailingWhitespaceLength(in text: NSString, after leadingLength: Int) -> Int {
        var length = 0
        while length < text.length - leadingLength,
              isWhitespace(text.character(at: text.length - length - 1)) {
            length += 1
        }
        return length
    }

    private static func isWhitespace(_ value: unichar) -> Bool {
        guard let scalar = UnicodeScalar(Int(value)) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }
}
