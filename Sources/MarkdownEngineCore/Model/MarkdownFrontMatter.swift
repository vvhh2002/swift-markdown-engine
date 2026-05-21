//
//  MarkdownFrontMatter.swift
//  MarkdownEngineCore
//
//  Lightweight YAML front matter metadata used by editor services.
//

import Foundation

public struct MarkdownFrontMatter: Sendable, Equatable {
    public let values: [String: String]
    public let sourceRange: NSRange?

    public init(values: [String: String] = [:], sourceRange: NSRange? = nil) {
        self.values = values
        self.sourceRange = sourceRange
    }

    public subscript(_ key: String) -> String? {
        values[Self.normalizedKey(key)]
    }

    public var typoraRootURL: String? {
        self["typora-root-url"]
    }

    public var typoraCopyImagesTo: String? {
        self["typora-copy-images-to"]
    }

    public static func parse(_ raw: String, sourceRange: NSRange? = nil) -> MarkdownFrontMatter {
        var values: [String: String] = [:]
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("#"),
                  let separator = trimmed.firstIndex(of: ":") else {
                continue
            }
            let key = String(trimmed[..<separator])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            let value = String(trimmed[trimmed.index(after: separator)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .strippingMatchingYAMLQuotes()
            values[normalizedKey(key)] = value
        }
        return MarkdownFrontMatter(values: values, sourceRange: sourceRange)
    }

    private static func normalizedKey(_ key: String) -> String {
        key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private extension String {
    func strippingMatchingYAMLQuotes() -> String {
        guard count >= 2,
              let first,
              let last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'") else {
            return self
        }
        return String(dropFirst().dropLast())
    }
}
