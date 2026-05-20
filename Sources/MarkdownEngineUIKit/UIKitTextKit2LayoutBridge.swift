#if canImport(UIKit)
import UIKit
import MarkdownEngineCore
import MarkdownEngineTextKit2Support

final class UIKitTextKit2LayoutBridge: MarkdownTextLayoutBridge {
    private weak var textView: NativeUITextView?

    init(textView: NativeUITextView) {
        self.textView = textView
    }

    var documentLength: Int {
        guard let textView else { return 0 }
        return (textView.textStorage.string as NSString).length
    }

    var viewportBounds: CGRect {
        textView?.bounds ?? .zero
    }

    func ensureLayout(for characterRange: NSRange) {
        guard let textView else { return }
        textView.layoutIfNeeded()
        textKit2Geometry()?.ensureLayout(for: characterRange)
    }

    func visibleCharacterRange(in viewport: CGRect) -> NSRange? {
        if let range = textKit2Geometry()?.visibleCharacterRange(in: textContainerRect(fromContentRect: viewport)) {
            return range
        }
        return uiTextInputVisibleCharacterRange(in: viewport)
    }

    func caretRect(for characterRange: NSRange) -> CGRect? {
        guard let textView else { return nil }
        let range = clamped(characterRange)
        guard let position = textView.position(from: textView.beginningOfDocument, offset: range.location) else {
            return nil
        }
        let rect = textView.caretRect(for: position)
        return isUsable(rect) ? rect : nil
    }

    func contentRect(for characterRange: NSRange) -> CGRect? {
        if let rect = textKit2Geometry()?.contentRect(for: characterRange) {
            return contentRect(fromTextContainerRect: rect)
        }
        return uiTextInputContentRect(for: characterRange)
    }

    func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment] {
        let fragments = textKit2Geometry()?.lineFragments(for: characterRange) ?? []
        if !fragments.isEmpty {
            return fragments.map(contentLineFragment(fromTextContainerLineFragment:))
        }
        return paragraphLineFragments(for: characterRange)
    }

    func characterIndex(at contentPoint: CGPoint) -> Int? {
        if let textView,
           shouldUseTextInputForSelectionNavigation(at: contentPoint, in: textView) {
            return uiTextInputCharacterIndex(at: contentPoint)
                ?? textKit2Geometry()?.characterIndex(at: textContainerPoint(fromContentPoint: contentPoint))
        }
        let textKit2Index = textKit2Geometry()?.characterIndex(at: textContainerPoint(fromContentPoint: contentPoint))
        let textInputIndex = uiTextInputCharacterIndex(at: contentPoint)
        if let textKit2Index,
           let textInputIndex,
           shouldPreferTextInputHitTest(textKit2Index: textKit2Index, textInputIndex: textInputIndex) {
            return textInputIndex
        }
        return textKit2Index ?? textInputIndex
    }

    private var textContainerContentOffset: CGPoint {
        guard let textView else { return .zero }
        return CGPoint(
            x: textView.textContainerInset.left,
            y: textView.textContainerInset.top
        )
    }

    private func textContainerPoint(fromContentPoint point: CGPoint) -> CGPoint {
        let offset = textContainerContentOffset
        return CGPoint(x: point.x - offset.x, y: point.y - offset.y)
    }

    private func textContainerRect(fromContentRect rect: CGRect) -> CGRect {
        let offset = textContainerContentOffset
        return rect.offsetBy(dx: -offset.x, dy: -offset.y)
    }

    private func contentRect(fromTextContainerRect rect: CGRect) -> CGRect {
        let offset = textContainerContentOffset
        return rect.offsetBy(dx: offset.x, dy: offset.y)
    }

    private func contentLineFragment(
        fromTextContainerLineFragment fragment: MarkdownLineFragment
    ) -> MarkdownLineFragment {
        MarkdownLineFragment(
            characterRange: fragment.characterRange,
            usedRect: contentRect(fromTextContainerRect: fragment.usedRect),
            typographicBounds: contentRect(fromTextContainerRect: fragment.typographicBounds)
        )
    }

    private func textKit2Geometry() -> MarkdownTextKit2Geometry? {
        guard let textView,
              let textLayoutManager = textView.textLayoutManager else {
            return nil
        }
        return MarkdownTextKit2Geometry(textLayoutManager: textLayoutManager) { [weak self] in
            self?.documentLength ?? 0
        }
    }

    private func uiTextInputVisibleCharacterRange(in viewport: CGRect) -> NSRange? {
        guard let textView else { return nil }
        textView.layoutIfNeeded()

        let x = max(
            viewport.minX + textView.textContainerInset.left + 1,
            textView.textContainerInset.left + 1
        )
        let startPoint = CGPoint(x: x, y: max(viewport.minY + 1, 0))
        let endPoint = CGPoint(x: x, y: max(viewport.maxY - 1, startPoint.y))

        guard let start = uiTextInputCharacterIndex(at: startPoint),
              let end = uiTextInputCharacterIndex(at: endPoint) else {
            return nil
        }
        let lower = min(start, end)
        let upper = max(start, end)
        return NSRange(location: lower, length: max(0, min(documentLength, upper + 1) - lower))
    }

    private func uiTextInputContentRect(for characterRange: NSRange) -> CGRect? {
        guard let textView else { return nil }
        let range = clamped(characterRange)
        guard range.location != NSNotFound else { return nil }

        ensureLayout(for: range)
        if range.length > 0,
           let textRange = uiTextRange(for: range, in: textView) {
            var union = CGRect.null
            for selectionRect in textView.selectionRects(for: textRange) {
                let rect = selectionRect.rect
                guard isUsable(rect) else { continue }
                union = union.isNull ? rect : union.union(rect)
            }
            if !union.isNull {
                return union
            }
        }

        return caretRect(for: NSRange(location: range.location, length: 0))
    }

    private func paragraphLineFragments(for characterRange: NSRange) -> [MarkdownLineFragment] {
        guard let textView else { return [] }
        let nsText = textView.textStorage.string as NSString
        let range = clamped(characterRange)
        guard range.location != NSNotFound,
              range.location <= nsText.length else {
            return []
        }
        if nsText.length == 0 {
            return []
        }

        let validRange = NSRange(location: 0, length: nsText.length)
        let targetRange = range.length == 0
            ? NSRange(location: min(range.location, nsText.length), length: 0)
            : NSIntersectionRange(range, validRange)
        guard targetRange.location != NSNotFound else { return [] }

        var fragments: [MarkdownLineFragment] = []
        var cursor = targetRange.location
        let end = targetRange.length == 0 ? targetRange.location : NSMaxRange(targetRange)

        repeat {
            let paragraphRange = nsText.paragraphRange(for: NSRange(location: min(cursor, nsText.length), length: 0))
            let lineRange: NSRange
            if targetRange.length == 0 {
                lineRange = NSRange(location: targetRange.location, length: 0)
            } else {
                lineRange = NSIntersectionRange(paragraphRange, targetRange)
            }
            if let rect = contentRect(for: lineRange), isUsable(rect) {
                fragments.append(MarkdownLineFragment(
                    characterRange: lineRange,
                    usedRect: rect,
                    typographicBounds: rect
                ))
            }

            let next = max(NSMaxRange(paragraphRange), cursor + 1)
            if targetRange.length == 0 || next <= cursor {
                break
            }
            cursor = next
        } while cursor < end

        return fragments
    }

    private func uiTextInputCharacterIndex(at contentPoint: CGPoint) -> Int? {
        guard let textView,
              let position = textView.closestPosition(to: contentPoint) else {
            return nil
        }
        let offset = textView.offset(from: textView.beginningOfDocument, to: position)
        return min(max(0, offset), documentLength)
    }

    private func uiTextRange(for range: NSRange, in textView: NativeUITextView) -> UITextRange? {
        guard range.location != NSNotFound,
              let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length) else {
            return nil
        }
        return textView.textRange(from: start, to: end)
    }

    private func shouldPreferTextInputHitTest(textKit2Index: Int, textInputIndex: Int) -> Bool {
        let length = max(documentLength, 1)
        let suspiciousJumpThreshold = max(24, min(120, length / 6))
        return abs(textKit2Index - textInputIndex) > suspiciousJumpThreshold
    }

    private func shouldUseTextInputForSelectionNavigation(
        at contentPoint: CGPoint,
        in textView: NativeUITextView
    ) -> Bool {
        guard textView.selectedRange.length == 0,
              textView.markedTextRange == nil,
              let caretRect = caretRect(for: textView.selectedRange) else {
            return false
        }

        let lineAdvance = max(textView.baseMarkdownFont.lineHeight, textView.font?.lineHeight ?? 0, 1)
        let horizontalTolerance = max(3, caretRect.width + 3)
        let verticalTolerance = max(4, lineAdvance * 0.35)
        let horizontalDelta = abs(contentPoint.x - caretRect.midX)
        let verticalDelta = abs(abs(contentPoint.y - caretRect.midY) - lineAdvance)
        return horizontalDelta <= horizontalTolerance && verticalDelta <= verticalTolerance
    }

    private func clamped(_ range: NSRange) -> NSRange {
        guard range.location != NSNotFound else {
            return NSRange(location: NSNotFound, length: 0)
        }
        let length = documentLength
        let location = min(max(0, range.location), length)
        let maxLength = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), maxLength))
    }

    private func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
            && rect.width > 0
            && rect.height > 0
    }
}
#endif
