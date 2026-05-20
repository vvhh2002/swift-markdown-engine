//
//  MarkdownLineNumberRulerView.swift
//  MarkdownEngineAppKit
//
//  Lightweight line-number gutter backed by the editor's TextKit 2 layout
//  bridge. Disabled by default through `TextLayoutPolicy`.
//

import AppKit
import MarkdownEngineCore

final class MarkdownLineNumberRulerView: NSRulerView {
    private weak var textView: NativeTextView?

    init(scrollView: NSScrollView, textView: NativeTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = max(28, textView.configuration.coreConfiguration.textLayout.lineNumberGutterWidth)
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    func apply(configuration: MarkdownEditorConfiguration) {
        ruleThickness = max(28, configuration.textLayout.lineNumberGutterWidth)
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let bridge = textView.layoutBridge,
              let textStorage = textView.textStorage else {
            return
        }

        NSColor.clear.setFill()
        NSBezierPath(rect: bounds).fill()

        let visibleRange = bridge.visibleCharacterRange(in: textView.visibleRect)
            ?? NSRange(location: 0, length: min(textStorage.length, 1))
        let fragments = bridge.lineFragments(for: visibleRange)
        guard !fragments.isEmpty else { return }

        let nsText = textView.string as NSString
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .right
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: max(9, textView.baseFont.pointSize * 0.72), weight: .regular),
            .foregroundColor: textView.configuration.theme.mutedText,
            .paragraphStyle: paragraphStyle
        ]

        for fragment in fragments {
            let lineNumber = nsText.markdownLineNumber(at: fragment.characterRange.location)
            let lineRect = fragment.usedRect.offsetBy(
                dx: textView.textContainerOrigin.x,
                dy: textView.textContainerOrigin.y
            )
            let drawRect = NSRect(
                x: 2,
                y: lineRect.minY + 1,
                width: max(1, ruleThickness - 8),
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
