//
//  AppKitRenderAdapter.swift
//  MarkdownEngineAppKit
//
//  Applies platform attributes derived from a core render plan to NSTextStorage.
//

import AppKit

struct AppKitRenderAdapter {
    @discardableResult
    static func applyDisplayText(_ displayText: String, to textView: NSTextView) -> Bool {
        let currentText = textView.string
        guard currentText != displayText else { return false }
        if let replacement = minimalReplacement(from: currentText, to: displayText),
           let textStorage = textView.textStorage {
            textStorage.replaceCharacters(in: replacement.range, with: replacement.text)
        } else {
            textView.string = displayText
        }
        return true
    }

    static func clearAttribute(
        _ attribute: NSAttributedString.Key,
        from textStorage: NSTextStorage?,
        in ranges: [NSRange]
    ) {
        guard let textStorage else { return }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let ranges = normalize(ranges, clippingTo: fullRange)
        guard !ranges.isEmpty else { return }

        textStorage.beginEditing()
        for range in ranges {
            textStorage.removeAttribute(attribute, range: range)
        }
        textStorage.endEditing()
    }

    static func applyFindHighlights(
        ranges: [NSRange],
        currentIndex: Int?,
        matchColor: NSColor,
        currentColor: NSColor,
        to textStorage: NSTextStorage?
    ) {
        guard let textStorage else { return }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clippedRanges = ranges.map { NSIntersectionRange($0, fullRange) }

        textStorage.beginEditing()
        textStorage.removeAttribute(.backgroundColor, range: fullRange)
        for (index, range) in clippedRanges.enumerated() where range.length > 0 {
            let color = index == currentIndex ? currentColor : matchColor
            textStorage.addAttribute(.backgroundColor, value: color, range: range)
        }
        textStorage.endEditing()
    }

    static func apply(
        styledRanges: [StyledRange],
        to textStorage: NSTextStorage?,
        targetRanges: [NSRange],
        baseAttributes: [NSAttributedString.Key: Any],
        layoutBridge: LayoutBridge? = nil
    ) {
        guard let textStorage else { return }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let ranges = normalize(targetRanges, clippingTo: fullRange)
        guard !ranges.isEmpty else { return }

        let spellingDisabledRanges = styledRanges.compactMap { range, attrs -> NSRange? in
            attrs[.spellingState] as? Int == 0 ? range : nil
        }

        for disabledRange in spellingDisabledRanges {
            layoutBridge?.removeTemporaryAttribute(.spellingState, forCharacterRange: disabledRange)
        }

        let orderedStyledRanges = styledRanges.sorted { lhs, rhs in
            if lhs.range.location == rhs.range.location {
                return lhs.range.length < rhs.range.length
            }
            return lhs.range.location < rhs.range.location
        }

        textStorage.beginEditing()
        for targetRange in ranges {
            textStorage.setAttributes(baseAttributes, range: targetRange)
            textStorage.removeAttribute(.link, range: targetRange)
            let targetEnd = NSMaxRange(targetRange)
            for (range, attrs) in orderedStyledRanges {
                if range.location >= targetEnd { break }
                if NSMaxRange(range) <= targetRange.location { continue }
                let clippedRange = NSIntersectionRange(range, targetRange)
                guard clippedRange.length > 0 else { continue }
                for (key, value) in attrs {
                    textStorage.addAttribute(key, value: value, range: clippedRange)
                }
            }
        }
        for disabledRange in spellingDisabledRanges {
            let clippedRange = NSIntersectionRange(disabledRange, fullRange)
            guard clippedRange.length > 0 else { continue }
            textStorage.addAttribute(.spellingState, value: 0, range: clippedRange)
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
