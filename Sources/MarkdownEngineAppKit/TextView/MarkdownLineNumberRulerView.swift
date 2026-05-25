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
    struct DrawEntry: Equatable {
        var lineNumber: Int
        var rect: NSRect
    }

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

        backgroundColor(for: textView).setFill()
        NSBezierPath(rect: bounds).fill()
        drawSeparator()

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

        let entries = Self.drawEntries(
            for: fragments,
            text: nsText,
            textContainerOrigin: textView.textContainerOrigin,
            visibleOriginY: textView.visibleRect.minY,
            ruleThickness: ruleThickness
        )
        for entry in entries {
            "\(entry.lineNumber)".draw(in: entry.rect, withAttributes: attributes)
        }
    }

    static func drawEntries(
        for fragments: [MarkdownLineFragment],
        text: NSString,
        textContainerOrigin: NSPoint,
        visibleOriginY: CGFloat,
        ruleThickness: CGFloat
    ) -> [DrawEntry] {
        var entries: [DrawEntry] = []
        var renderedLines = Set<Int>()

        for fragment in fragments {
            let lineNumber = text.markdownLineNumber(at: fragment.characterRange.location)
            guard renderedLines.insert(lineNumber).inserted else { continue }

            let lineRect = fragment.usedRect.offsetBy(
                dx: textContainerOrigin.x,
                dy: textContainerOrigin.y - visibleOriginY
            )
            let drawRect = NSRect(
                x: 2,
                y: lineRect.minY + 1,
                width: max(1, ruleThickness - 8),
                height: max(1, lineRect.height)
            )
            entries.append(DrawEntry(lineNumber: lineNumber, rect: drawRect))
        }

        return entries
    }

    private func backgroundColor(for textView: NativeTextView) -> NSColor {
        if textView.drawsBackground,
           textView.backgroundColor != .clear {
            return textView.backgroundColor
        }
        return NSColor.textBackgroundColor
    }

    private func drawSeparator() {
        let separator = NSBezierPath()
        separator.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
        separator.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        separator.lineWidth = 1
        separator.stroke()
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
