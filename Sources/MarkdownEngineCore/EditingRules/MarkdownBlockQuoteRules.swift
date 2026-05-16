//
//  MarkdownBlockQuoteRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral blockquote typing helpers.
//

import Foundation

public enum MarkdownBlockQuoteRules {
    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^([ \t]{0,3})((?:>[ \t]?)+)([^\r\n]*)"#,
        options: []
    )

    public static func continuationEdit(
        in text: NSString,
        currentLineRange: NSRange,
        affectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let line = text.substring(with: currentLineRange)
        let nsLine = line as NSString
        let fullLineRange = NSRange(location: 0, length: nsLine.length)
        guard let match = lineRegex.firstMatch(in: line, range: fullLineRange) else {
            return nil
        }

        let markerRange = match.range(at: 0).location..<match.range(at: 3).location
        let absoluteMarkerRange = NSRange(
            location: currentLineRange.location + markerRange.lowerBound,
            length: markerRange.upperBound - markerRange.lowerBound
        )
        let contentRange = match.range(at: 3)
        let content = nsLine
            .substring(with: contentRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if content.isEmpty {
            let removalLength = min(absoluteMarkerRange.length, max(0, currentLineRange.length - trailingNewlineLength(in: line)))
            return MarkdownTextEdit(
                range: NSRange(location: absoluteMarkerRange.location, length: removalLength),
                replacement: "",
                selectedRange: NSRange(location: absoluteMarkerRange.location, length: 0)
            )
        }

        let prefix = continuationPrefix(
            leadingWhitespace: nsLine.substring(with: match.range(at: 1)),
            markerText: nsLine.substring(with: match.range(at: 2))
        )
        let replacement = "\n\(prefix)"
        return MarkdownTextEdit(
            range: affectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: affectedRange.location + replacement.utf16.count, length: 0)
        )
    }

    private static func continuationPrefix(leadingWhitespace: String, markerText: String) -> String {
        if markerText.last?.isWhitespace == true {
            return leadingWhitespace + markerText
        }
        return leadingWhitespace + markerText + " "
    }

    private static func trailingNewlineLength(in line: String) -> Int {
        if line.hasSuffix("\r\n") { return 2 }
        if line.hasSuffix("\n") || line.hasSuffix("\r") { return 1 }
        return 0
    }
}
