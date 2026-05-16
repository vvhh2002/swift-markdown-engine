//
//  MarkdownPasteRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral paste normalization helpers.
//

import Foundation

public enum MarkdownPasteRules {
    public static let pastableTextExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "txt", "text"
    ]

    public static func sanitizedText(_ text: String) -> String {
        var output = text
        if let regex = try? NSRegularExpression(pattern: "\\n{3,}") {
            let range = NSRange(location: 0, length: (output as NSString).length)
            output = regex.stringByReplacingMatches(in: output, range: range, withTemplate: "\n\n")
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func blockEmbedEdit(
        embed: String,
        in text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard !embed.isEmpty else { return nil }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length,
              selectedRange.location + selectedRange.length <= nsText.length else { return nil }

        var prefix = ""
        var suffix = ""
        if selectedRange.location > 0,
           nsText.character(at: selectedRange.location - 1) != 0x0A {
            prefix = "\n"
        }

        let afterLocation = selectedRange.location + selectedRange.length
        if afterLocation < nsText.length,
           nsText.character(at: afterLocation) != 0x0A {
            suffix = "\n"
        }

        let replacement = prefix + embed + suffix
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: selectedRange.location + (replacement as NSString).length, length: 0)
        )
    }
}
