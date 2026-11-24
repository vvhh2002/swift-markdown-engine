//
//  MarkdownListRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral list detection and continuation helpers.
//

import Foundation

public enum MarkdownListRules {
    public static let listRegex = try! NSRegularExpression(
        pattern: #"^\s*((?:(\d+)\.|[-+*•◦▪])(?:\s+\[[ xX]\])?\s+)"#
    )
    public static let dashNoSpaceRegex = try! NSRegularExpression(pattern: #"^\s*[-+*](?!\s)"#)
    public static let numberRegex = try! NSRegularExpression(pattern: #"^\s*(\d+)\.$"#)
    public static let leadingWhitespaceRegex = try! NSRegularExpression(pattern: #"^\s*"#)

    public static func indentLevel(from leadingWhitespace: String) -> Int {
        let tabCount = leadingWhitespace.filter { $0 == "\t" }.count
        let spaceCount = leadingWhitespace.filter { $0 == " " }.count
        return tabCount + (spaceCount / 2)
    }

    public static func listContinuationPrefix(
        for line: String,
        maximumNestingLevel: Int = ListStyle.default.maximumNestingLevel
    ) -> String? {
        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)
        guard let match = listRegex.firstMatch(in: line, range: fullRange) else { return nil }

        let markerRange = match.range(at: 1)
        guard markerRange.location != NSNotFound else { return nil }
        let marker = nsLine.substring(with: markerRange)
        let trimmedMarker = marker.trimmingCharacters(in: .whitespaces)
        let whitespaceRange = leadingWhitespaceRegex.firstMatch(in: line, range: fullRange)?.range
            ?? NSRange(location: 0, length: 0)
        let whitespace = nsLine.substring(with: whitespaceRange)
        guard indentLevel(from: whitespace) <= maximumNestingLevel else { return nil }
        let hasCheckbox = marker.range(of: #"\[[ xX]\]"#, options: .regularExpression) != nil

        if let ordered = marker.range(of: #"(\d+)\."#, options: .regularExpression) {
            let numberText = String(marker[ordered]).dropLast()
            let nextNumber = (Int(numberText) ?? 0) + 1
            return hasCheckbox
                ? "\(whitespace)\(nextNumber). [ ] "
                : "\(whitespace)\(nextNumber). "
        }

        // Keep the item's own bullet character and indentation: the Markdown source stays a
        // CommonMark list, and a continued item is a sibling of the one it follows.
        // Nested display glyphs that only exist in rich text fall back to "-".
        let bulletChar = trimmedMarker.first { "-+*•".contains($0) } ?? "-"
        return hasCheckbox
            ? "\(whitespace)\(bulletChar) [ ] "
            : "\(whitespace)\(bulletChar) "
    }
}
