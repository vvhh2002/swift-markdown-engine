//
//  MarkdownMarkup+SyntaxHelpers.swift
//  MarkdownEngineCore
//
//  AST-oriented helpers for extracting semantic requests from markup nodes.
//

import Foundation

public extension MarkdownMarkupNode {
    var markupID: MarkdownMarkupNodeID {
        MarkdownMarkupNodeID(range)
    }

    func mermaidDiagramRequest(in sourceText: String) -> MermaidDiagramRequest? {
        guard kind == .mermaidBlock,
              let contentRange,
              Self.isValid(contentRange, in: sourceText) else { return nil }
        let nsText = sourceText as NSString
        let source = nsText.substring(with: contentRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        return MermaidDiagramRequest(source: source, language: codeLanguage(in: sourceText) ?? "mermaid")
    }

    func codeLanguage(in sourceText: String) -> String? {
        if case .codeBlock(let language) = kind {
            return language
        }
        guard kind == .mermaidBlock || kind == .latexBlock || kind == .codeBlock(language: nil),
              let openingMarker = markerRanges.first,
              Self.isValid(openingMarker, in: sourceText),
              openingMarker.length > 4 else { return nil }
        let nsText = sourceText as NSString
        let languageRange = NSRange(location: openingMarker.location + 3, length: openingMarker.length - 4)
        guard Self.isValid(languageRange, in: sourceText) else { return nil }
        let language = nsText.substring(with: languageRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return language.isEmpty ? nil : language
    }

    func markdownLinkURL(in sourceText: String, markup: MarkdownMarkupNode? = nil) -> URL? {
        guard let destination = markdownLinkDestination(in: sourceText, markup: markup) else { return nil }
        return Self.markdownURL(from: destination)
    }

    func markdownLinkDestination(in sourceText: String, markup: MarkdownMarkupNode? = nil) -> String? {
        guard kind == .link, Self.isValid(range, in: sourceText) else { return nil }
        let nsText = sourceText as NSString
        let raw = nsText.substring(with: range)
        let displayText = contentRange.flatMap { contentRange -> String? in
            guard Self.isValid(contentRange, in: sourceText) else { return nil }
            return nsText.substring(with: contentRange)
        } ?? ""

        if let inlineDestination = Self.markdownInlineLinkDestination(fromRawLink: raw) {
            return inlineDestination
        }

        if raw.hasPrefix("<"),
           raw.hasSuffix(">"),
           let contentRange,
           Self.isValid(contentRange, in: sourceText) {
            return nsText.substring(with: contentRange)
        }

        if let referenceID = Self.markdownLinkReferenceID(fromRawLink: raw, displayText: displayText),
           let markup {
            let definitions = markup.linkReferenceDefinitions(in: sourceText)
            if let definition = definitions[Self.normalizedReferenceID(referenceID)] {
                return definition.destination
            }
        }

        guard markerRanges.isEmpty else { return nil }
        return raw
    }

    func htmlEntityDecodedText(in sourceText: String) -> String? {
        guard kind == .htmlEntity,
              Self.isValid(range, in: sourceText) else {
            return nil
        }
        return Self.decodedHTMLEntity((sourceText as NSString).substring(with: range))
    }

    func emojiShortcode(in sourceText: String) -> String? {
        guard kind == .emojiShortcode,
              let contentRange,
              Self.isValid(contentRange, in: sourceText) else {
            return nil
        }
        return (sourceText as NSString).substring(with: contentRange)
    }

    func frontMatter(in sourceText: String) -> MarkdownFrontMatter? {
        let frontMatterNode = descendants(includingSelf: true).first { $0.kind == .yamlFrontMatter }
        guard let frontMatterNode,
              let contentRange = frontMatterNode.contentRange,
              Self.isValid(contentRange, in: sourceText) else {
            return nil
        }
        let raw = (sourceText as NSString).substring(with: contentRange)
        return MarkdownFrontMatter.parse(raw, sourceRange: frontMatterNode.range)
    }

    func markdownImageRequest(in sourceText: String, markup: MarkdownMarkupNode) -> MarkdownImageRequest? {
        guard kind == .image || kind == .htmlImage,
              let contentRange,
              Self.isValid(range, in: sourceText),
              Self.isValid(contentRange, in: sourceText) else { return nil }
        let nsText = sourceText as NSString
        let raw = nsText.substring(with: range)
        let frontMatter = markup.frontMatter(in: sourceText)

        if kind == .htmlImage {
            let attributes = Self.htmlAttributes(in: raw)
            guard let source = attributes["src"], !source.isEmpty else { return nil }
            return MarkdownImageRequest(
                altText: attributes["alt"] ?? "",
                source: source,
                title: attributes["title"],
                frontMatter: frontMatter
            )
        }

        let altText = nsText.substring(with: contentRange)

        let inlineRange = (raw as NSString).range(of: #"\]\("#, options: .regularExpression)
        if inlineRange.location != NSNotFound {
            let destinationStart = inlineRange.location + inlineRange.length
            let destinationLength = (raw as NSString).length - destinationStart - 1
            guard destinationLength >= 0 else { return nil }
            let rawDestination = (raw as NSString).substring(
                with: NSRange(location: destinationStart, length: destinationLength)
            )
            guard let destination = Self.markdownDestinationAndTitle(from: rawDestination) else { return nil }
            return MarkdownImageRequest(
                altText: altText,
                source: destination.source,
                title: destination.title,
                frontMatter: frontMatter
            )
        }

        guard let referenceID = Self.markdownImageReferenceID(fromRawImage: raw) else { return nil }
        let definitions = markup.linkReferenceDefinitions(in: sourceText)
        guard let definition = definitions[Self.normalizedReferenceID(referenceID)] else { return nil }
        return MarkdownImageRequest(
            altText: altText,
            source: definition.destination,
            title: definition.title,
            referenceID: referenceID,
            frontMatter: frontMatter
        )
    }

    func htmlMediaRequest(in sourceText: String) -> MarkdownHTMLMediaRequest? {
        guard case .htmlMedia(let kind) = self.kind,
              Self.isValid(range, in: sourceText) else {
            return nil
        }
        let attributes = Self.htmlAttributes(in: (sourceText as NSString).substring(with: range))
        guard let source = attributes["src"], !source.isEmpty else { return nil }
        return MarkdownHTMLMediaRequest(kind: kind, source: source, title: attributes["title"])
    }

    func linkReferenceDefinition(in sourceText: String) -> MarkdownLinkReferenceDefinition? {
        guard case .linkReferenceDefinition(let id) = kind,
              let contentRange,
              Self.isValid(contentRange, in: sourceText),
              let destination = Self.markdownDestinationAndTitle(
                from: (sourceText as NSString).substring(with: contentRange)
              ) else {
            return nil
        }
        return MarkdownLinkReferenceDefinition(
            id: id,
            destination: destination.source,
            title: destination.title
        )
    }

    func linkReferenceDefinitions(in sourceText: String) -> [String: MarkdownLinkReferenceDefinition] {
        var definitions: [String: MarkdownLinkReferenceDefinition] = [:]
        for node in descendants(includingSelf: true) {
            guard let definition = node.linkReferenceDefinition(in: sourceText) else { continue }
            let key = Self.normalizedReferenceID(definition.id)
            if definitions[key] == nil {
                definitions[key] = definition
            }
        }
        return definitions
    }

    func standaloneParagraphRange(in text: NSString) -> NSRange? {
        let paragraphRange = text.paragraphRange(for: range)
        let paragraphText = text.substring(with: paragraphRange) as NSString
        let nodeRelativeRange = NSRange(
            location: range.location - paragraphRange.location,
            length: range.length
        )
        let mutableParagraph = paragraphText.mutableCopy() as! NSMutableString
        mutableParagraph.replaceCharacters(in: nodeRelativeRange, with: "")
        return mutableParagraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? paragraphRange : nil
    }

    func containsSelectionOrStandaloneParagraph(_ selectionLocation: Int, in text: NSString) -> Bool {
        let start = range.location
        let end = NSMaxRange(range) - 1
        if selectionLocation >= start && selectionLocation <= end {
            return true
        }

        guard let paragraphRange = standaloneParagraphRange(in: text) else {
            return false
        }
        let paragraphEnd = NSMaxRange(paragraphRange)
        let isAtLastParagraphEnd = selectionLocation == text.length && paragraphEnd == text.length
        return (selectionLocation >= paragraphRange.location && selectionLocation < paragraphEnd)
            || isAtLastParagraphEnd
    }

    private static func markdownImageReferenceID(fromRawImage raw: String) -> String? {
        guard raw.hasPrefix("!["),
              raw.hasSuffix("]"),
              let separator = raw.range(of: "][", options: .backwards) else {
            return nil
        }
        let id = raw[separator.upperBound..<raw.index(before: raw.endIndex)]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    private static func decodedHTMLEntity(_ raw: String) -> String? {
        let lowercased = raw.lowercased()
        switch lowercased {
        case "&amp;":
            return "&"
        case "&lt;":
            return "<"
        case "&gt;":
            return ">"
        case "&quot;":
            return "\""
        case "&apos;":
            return "'"
        case "&nbsp;":
            return "\u{00A0}"
        default:
            break
        }

        if lowercased.hasPrefix("&#x"), lowercased.hasSuffix(";") {
            let hex = String(lowercased.dropFirst(3).dropLast())
            guard let value = UInt32(hex, radix: 16),
                  let scalar = UnicodeScalar(value) else {
                return nil
            }
            return String(Character(scalar))
        }

        if lowercased.hasPrefix("&#"), lowercased.hasSuffix(";") {
            let decimal = String(lowercased.dropFirst(2).dropLast())
            guard let value = UInt32(decimal, radix: 10),
                  let scalar = UnicodeScalar(value) else {
                return nil
            }
            return String(Character(scalar))
        }

        return nil
    }

    private static func markdownInlineLinkDestination(fromRawLink raw: String) -> String? {
        let rawText = raw as NSString
        let inlineRange = rawText.range(of: #"\]\("#, options: .regularExpression)
        guard inlineRange.location != NSNotFound, raw.hasSuffix(")") else { return nil }
        let destinationStart = inlineRange.location + inlineRange.length
        let destinationLength = rawText.length - destinationStart - 1
        guard destinationLength >= 0 else { return nil }
        let rawDestination = rawText.substring(
            with: NSRange(location: destinationStart, length: destinationLength)
        )
        return markdownDestinationAndTitle(from: rawDestination)?.source
    }

    private static func markdownLinkReferenceID(fromRawLink raw: String, displayText: String) -> String? {
        guard raw.hasPrefix("["),
              raw.hasSuffix("]") else {
            return nil
        }

        if let separator = raw.range(of: "][", options: .backwards) {
            let id = raw[separator.upperBound..<raw.index(before: raw.endIndex)]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty {
                return id
            }
            let collapsedID = displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            return collapsedID.isEmpty ? nil : collapsedID
        }

        let shortcutID = displayText.trimmingCharacters(in: .whitespacesAndNewlines)
        return shortcutID.isEmpty ? nil : shortcutID
    }

    private static func markdownURL(from source: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let internalURL = MarkdownInternalLinkTarget.url(for: trimmed) {
            return internalURL
        }
        if isEmailAddress(trimmed), !hasURLScheme(trimmed) {
            return URL(string: "mailto:\(trimmed)")
        }
        if trimmed.lowercased().hasPrefix("www.") {
            return URL(string: "https://\(trimmed)")
        }
        if hasURLScheme(trimmed) {
            return URL(string: trimmed)
        }
        return URL(string: "https://\(trimmed)")
    }

    private static func hasURLScheme(_ source: String) -> Bool {
        source.range(
            of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#,
            options: .regularExpression
        ) != nil
    }

    private static func isEmailAddress(_ source: String) -> Bool {
        source.range(
            of: #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#,
            options: [.caseInsensitive, .regularExpression]
        ) != nil
    }

    private static func markdownDestinationAndTitle(from raw: String) -> (source: String, title: String?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let source: String
        let remainder: String
        if trimmed.hasPrefix("<"), let close = trimmed.firstIndex(of: ">") {
            source = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            remainder = String(trimmed[trimmed.index(after: close)...])
        } else {
            let splitIndex = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" })
            if let splitIndex {
                source = String(trimmed[..<splitIndex])
                remainder = String(trimmed[splitIndex...])
            } else {
                source = trimmed
                remainder = ""
            }
        }

        let title = markdownOptionalTitle(from: remainder)
        return source.isEmpty ? nil : (source, title)
    }

    private static func markdownOptionalTitle(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let first = trimmed.first
        let last = trimmed.last
        let isQuoted = (first == "\"" && last == "\"")
            || (first == "'" && last == "'")
            || (first == "(" && last == ")")
        guard isQuoted else { return nil }
        return String(trimmed.dropFirst().dropLast())
    }

    private static func htmlAttributes(in raw: String) -> [String: String] {
        let regex = try! NSRegularExpression(
            pattern: #"\b([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#,
            options: [.caseInsensitive]
        )
        let nsRaw = raw as NSString
        let fullRange = NSRange(location: 0, length: nsRaw.length)
        var attributes: [String: String] = [:]
        for match in regex.matches(in: raw, options: [], range: fullRange) {
            let nameRange = match.range(at: 1)
            guard nameRange.location != NSNotFound else { continue }
            let valueRange = [match.range(at: 2), match.range(at: 3), match.range(at: 4)]
                .first { $0.location != NSNotFound }
            guard let valueRange else { continue }
            attributes[nsRaw.substring(with: nameRange).lowercased()] = nsRaw.substring(with: valueRange)
        }
        return attributes
    }

    private static func normalizedReferenceID(_ id: String) -> String {
        id.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()
    }

    private static func isValid(_ range: NSRange, in text: String) -> Bool {
        range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= (text as NSString).length
    }
}

public struct MarkdownMarkupNodeID: Sendable, Hashable {
    public let location: Int
    public let length: Int

    public init(_ range: NSRange) {
        self.location = range.location
        self.length = range.length
    }

    public var range: NSRange {
        NSRange(location: location, length: length)
    }
}
