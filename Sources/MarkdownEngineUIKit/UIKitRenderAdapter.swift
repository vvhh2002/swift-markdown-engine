#if canImport(UIKit)
import UIKit
import MarkdownEngineCore

struct UIKitRenderAdapter {
    @discardableResult
    static func applyDisplayText(_ displayText: String, to textView: UITextView) -> Bool {
        let currentText = textView.text ?? ""
        guard currentText != displayText else { return false }
        if let replacement = minimalReplacement(from: currentText, to: displayText) {
            textView.textStorage.replaceCharacters(in: replacement.range, with: replacement.text)
        } else {
            textView.text = displayText
        }
        return true
    }

    static func applyFindHighlights(
        ranges: [NSRange],
        currentIndex: Int?,
        matchColor: UIColor,
        currentColor: UIColor,
        to textStorage: NSTextStorage,
        fullRange: NSRange
    ) {
        let ranges = normalize(ranges, clippingTo: fullRange)
        guard !ranges.isEmpty else { return }

        textStorage.beginEditing()
        for (index, range) in ranges.enumerated() {
            let color = index == currentIndex ? currentColor : matchColor
            textStorage.addAttribute(.backgroundColor, value: color, range: range)
        }
        textStorage.endEditing()
    }

    static func apply(
        attributed: NSAttributedString,
        renderPlan: EditorRenderPlan,
        to textStorage: NSTextStorage,
        fullRange: NSRange
    ) {
        textStorage.beginEditing()
        if textStorage.string == attributed.string {
            let ranges = normalize(
                renderPlan.displayApplicationRanges(fallbackFullRange: fullRange),
                clippingTo: fullRange
            )
            for targetRange in ranges {
                attributed.enumerateAttributes(in: targetRange, options: []) { attributes, range, _ in
                    textStorage.setAttributes(attributes, range: range)
                }
            }
        } else {
            textStorage.setAttributedString(attributed)
        }
        textStorage.endEditing()
    }

    private static func normalize(_ ranges: [NSRange], clippingTo fullRange: NSRange) -> [NSRange] {
        let sorted = ranges
            .compactMap { range -> NSRange? in
                guard range.location != NSNotFound, range.length > 0 else { return nil }
                let clipped = NSIntersectionRange(range, fullRange)
                return clipped.length > 0 ? clipped : nil
            }
            .sorted { lhs, rhs in
                lhs.location == rhs.location ? lhs.length < rhs.length : lhs.location < rhs.location
            }
        guard !sorted.isEmpty else { return [] }

        var result: [NSRange] = []
        for range in sorted {
            guard let last = result.last else {
                result.append(range)
                continue
            }
            if range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSRange(
                    location: last.location,
                    length: max(NSMaxRange(last), NSMaxRange(range)) - last.location
                )
            } else {
                result.append(range)
            }
        }
        return result
    }

    private static func minimalReplacement(
        from currentText: String,
        to nextText: String
    ) -> (range: NSRange, text: String)? {
        let current = currentText as NSString
        let next = nextText as NSString
        guard current.length != next.length || currentText != nextText else { return nil }

        var prefix = 0
        while prefix < current.length,
              prefix < next.length,
              current.character(at: prefix) == next.character(at: prefix) {
            prefix += 1
        }

        var currentSuffix = current.length
        var nextSuffix = next.length
        while currentSuffix > prefix,
              nextSuffix > prefix,
              current.character(at: currentSuffix - 1) == next.character(at: nextSuffix - 1) {
            currentSuffix -= 1
            nextSuffix -= 1
        }

        let replacementRange = NSRange(location: prefix, length: currentSuffix - prefix)
        let replacementText = next.substring(with: NSRange(location: prefix, length: nextSuffix - prefix))
        return (replacementRange, replacementText)
    }
}
#endif
