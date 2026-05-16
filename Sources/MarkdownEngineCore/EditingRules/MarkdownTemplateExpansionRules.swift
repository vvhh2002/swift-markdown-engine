//
//  MarkdownTemplateExpansionRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral slash-template expansion rules.
//

import Foundation

public enum MarkdownTemplateExpansionRules {
    public struct Template: Sendable, Equatable {
        public let key: String
        public let content: String
        public let selectedRange: NSRange

        public init(key: String, content: String, selectedRange: NSRange) {
            self.key = key
            self.content = content
            self.selectedRange = selectedRange
        }

        public init(key: String, template: String) {
            let parsed = Self.parse(template: template)
            self.init(key: key, content: parsed.content, selectedRange: parsed.selectedRange)
        }

        private static func parse(template: String) -> (content: String, selectedRange: NSRange) {
            let cursorMarker = "{{cursor}}"
            let selectionStartMarker = "{{select}}"
            let selectionEndMarker = "{{/select}}"
            let mutable = NSMutableString(string: template)
            let nsTemplate = template as NSString

            let selectionStartRange = nsTemplate.range(of: selectionStartMarker)
            let selectionEndRange = nsTemplate.range(of: selectionEndMarker)
            let cursorMarkerRange = nsTemplate.range(of: cursorMarker)

            var selectedRange = NSRange(location: mutable.length, length: 0)
            if selectionStartRange.location != NSNotFound,
               selectionEndRange.location != NSNotFound,
               selectionEndRange.location >= selectionStartRange.location {
                let contentStart = selectionStartRange.location + selectionStartRange.length
                selectedRange = NSRange(
                    location: selectionStartRange.location,
                    length: max(0, selectionEndRange.location - contentStart)
                )
                mutable.deleteCharacters(in: NSRange(location: selectionEndRange.location, length: selectionEndRange.length))
                mutable.deleteCharacters(in: selectionStartRange)
            } else if cursorMarkerRange.location != NSNotFound {
                selectedRange = NSRange(location: cursorMarkerRange.location, length: 0)
                mutable.deleteCharacters(in: cursorMarkerRange)
            }

            selectedRange.location = min(selectedRange.location, mutable.length)
            selectedRange.length = min(selectedRange.length, max(0, mutable.length - selectedRange.location))
            return (mutable as String, selectedRange)
        }
    }

    public static let defaultTemplates: [Template] = [
        Template(
            key: "table",
            template: """
            | {{select}}Column 1{{/select}} | Column 2 | Column 3 |
            | --- | --- | --- |
            |  |  |  |
            """
        ),
        Template(
            key: "mermaid",
            template: """
            ```mermaid
            graph LR
                A[{{select}}Start{{/select}}] --> B[Process]
                B --> C[Done]
            ```
            """
        ),
        Template(
            key: "task",
            template: """
            - [ ] {{select}}Task{{/select}}
            - [ ] Next task
            """
        ),
    ]

    public static func edit(
        for text: String,
        selectedRange: NSRange,
        templates: [Template] = defaultTemplates
    ) -> MarkdownTextEdit? {
        guard selectedRange.length == 0 else { return nil }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }
        guard !MarkdownDetection.isInsideCodeBlock(location: selectedRange.location, in: text) else { return nil }
        guard let command = commandBeforeCaret(in: nsText, caretLocation: selectedRange.location) else { return nil }
        guard let template = templates.first(where: { $0.key.caseInsensitiveCompare(command.key) == .orderedSame }) else {
            return nil
        }

        let selection = NSRange(
            location: command.range.location + template.selectedRange.location,
            length: template.selectedRange.length
        )
        return MarkdownTextEdit(
            range: command.range,
            replacement: template.content,
            selectedRange: selection
        )
    }

    private static func commandBeforeCaret(in text: NSString, caretLocation: Int) -> (key: String, range: NSRange)? {
        let lineRange = text.lineRange(for: NSRange(location: min(caretLocation, text.length), length: 0))
        guard caretLocation >= lineRange.location else { return nil }
        let beforeCaretRange = NSRange(location: lineRange.location, length: caretLocation - lineRange.location)
        let beforeCaret = text.substring(with: beforeCaretRange) as NSString
        guard beforeCaret.length > 1 else { return nil }

        var index = beforeCaret.length - 1
        while index >= 0 {
            let character = beforeCaret.character(at: index)
            if !isTemplateKeyCharacter(character) {
                break
            }
            index -= 1
        }

        let slashIndex = index
        guard slashIndex >= 0,
              beforeCaret.character(at: slashIndex) == ("/" as NSString).character(at: 0),
              slashIndex + 1 < beforeCaret.length else {
            return nil
        }
        if slashIndex > 0 {
            let previous = beforeCaret.character(at: slashIndex - 1)
            guard CharacterSet.whitespaces.containsUnicodeScalar(previous) else { return nil }
        }

        let keyRange = NSRange(location: slashIndex + 1, length: beforeCaret.length - slashIndex - 1)
        let key = beforeCaret.substring(with: keyRange)
        let absoluteRange = NSRange(location: lineRange.location + slashIndex, length: keyRange.length + 1)
        return (key, absoluteRange)
    }

    private static func isTemplateKeyCharacter(_ value: unichar) -> Bool {
        guard let scalar = UnicodeScalar(Int(value)) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }
}

private extension CharacterSet {
    func containsUnicodeScalar(_ value: unichar) -> Bool {
        guard let scalar = UnicodeScalar(Int(value)) else { return false }
        return contains(scalar)
    }
}
