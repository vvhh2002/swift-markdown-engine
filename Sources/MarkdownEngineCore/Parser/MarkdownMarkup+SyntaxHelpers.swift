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
        guard kind == .mermaidBlock || kind == .codeBlock(language: nil),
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

    func markdownLinkURL(in sourceText: String) -> URL? {
        guard kind == .link, Self.isValid(range, in: sourceText) else { return nil }
        let raw = (sourceText as NSString).substring(with: range)
        guard let urlStart = raw.firstIndex(of: "("),
              let urlEnd = raw.lastIndex(of: ")") else { return nil }
        let rawURL = String(raw[raw.index(after: urlStart)..<urlEnd])
        let urlCandidate = rawURL.contains("://") ? rawURL : "https://\(rawURL)"
        return URL(string: urlCandidate)
    }

    func markdownImageRequest(in sourceText: String, markup: MarkdownMarkupNode) -> MarkdownImageRequest? {
        guard kind == .image,
              let contentRange,
              Self.isValid(range, in: sourceText),
              Self.isValid(contentRange, in: sourceText) else { return nil }
        let nsText = sourceText as NSString
        let raw = nsText.substring(with: range)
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
                title: destination.title
            )
        }

        guard let referenceID = Self.markdownImageReferenceID(fromRawImage: raw) else { return nil }
        let definitions = markup.linkReferenceDefinitions(in: sourceText)
        guard let definition = definitions[Self.normalizedReferenceID(referenceID)] else { return nil }
        return MarkdownImageRequest(
            altText: altText,
            source: definition.destination,
            title: definition.title,
            referenceID: referenceID
        )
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
