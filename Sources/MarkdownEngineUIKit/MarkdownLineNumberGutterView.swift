#if canImport(UIKit)
import UIKit

final class MarkdownLineNumberGutterView: UIView {
    weak var textView: NativeUITextView?

    override func draw(_ rect: CGRect) {
        guard let textView,
              let context = UIGraphicsGetCurrentContext() else {
            return
        }

        context.clear(rect)
        let visibleRect = CGRect(origin: textView.contentOffset, size: textView.bounds.size)
        let bridge = textView.markdownLayoutBridge
        let visibleRange = bridge.visibleCharacterRange(in: visibleRect)
            ?? NSRange(location: 0, length: min((textView.textStorage.string as NSString).length, 1))
        let fragments = bridge.lineFragments(for: visibleRange)
        guard !fragments.isEmpty else { return }

        let nsText = textView.textStorage.string as NSString
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: max(9, textView.baseMarkdownFont.pointSize * 0.72), weight: .regular),
            .foregroundColor: textView.markdownConfiguration.theme.mutedText,
            .paragraphStyle: paragraph
        ]

        for fragment in fragments {
            let lineNumber = nsText.markdownLineNumber(at: fragment.characterRange.location)
            let lineRect = fragment.usedRect.offsetBy(dx: -textView.contentOffset.x, dy: -textView.contentOffset.y)
            let drawRect = CGRect(
                x: 2,
                y: lineRect.minY + 1,
                width: max(1, bounds.width - 8),
                height: max(1, lineRect.height)
            )
            "\(lineNumber)".draw(in: drawRect, withAttributes: attributes)
        }
    }
}

private extension NSString {
    func markdownLineNumber(at location: Int) -> Int {
        let clampedLocation = min(max(0, location), length)
        var line = 1
        var index = 0
        while index < clampedLocation {
            if character(at: index) == 0x0A {
                line += 1
            }
            index += 1
        }
        return line
    }
}
#endif
