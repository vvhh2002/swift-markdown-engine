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

    private struct LogicalLineFragment {
        var lineNumber: Int
        var firstRect: NSRect
        var lastRect: NSRect
    }

    private struct LineNumberLookup {
        private let values: [Int: Int]

        init(text: NSString, locations: [Int]) {
            let targets = Array(Set(locations.map { min(max(0, $0), text.length) })).sorted()
            var nextValues: [Int: Int] = [:]
            nextValues.reserveCapacity(targets.count)
            var lineNumber = 1
            var cursor = 0
            for target in targets {
                while cursor < target {
                    if text.character(at: cursor) == 0x0A {
                        lineNumber += 1
                    }
                    cursor += 1
                }
                nextValues[target] = lineNumber
            }
            values = nextValues
        }

        func lineNumber(at location: Int, textLength: Int) -> Int {
            let clamped = min(max(0, location), textLength)
            return values[clamped] ?? 1
        }
    }

    private weak var textView: NativeTextView?

    override var isOpaque: Bool { false }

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
        let diagnosticsActive = textView.isSourcePasteDiagnosticsActive
        let totalStart = CFAbsoluteTimeGetCurrent()
        if diagnosticsActive {
            textView.markSourcePasteDiagnostics("lineNumber.draw.begin")
        }

        let backgroundColor = backgroundColor(for: textView)
        if backgroundColor.alphaComponent > 0 {
            backgroundColor.setFill()
            NSBezierPath(rect: bounds).fill()
        }
        drawSeparator()

        let visibleStart = CFAbsoluteTimeGetCurrent()
        let visibleRange = bridge.visibleCharacterRange(in: textView.visibleRect)
            ?? NSRange(location: 0, length: min(textStorage.length, 1))
        let visibleMS = (CFAbsoluteTimeGetCurrent() - visibleStart) * 1_000
        let fragmentsStart = CFAbsoluteTimeGetCurrent()
        let fragments = bridge.lineFragments(for: visibleRange)
        let fragmentsMS = (CFAbsoluteTimeGetCurrent() - fragmentsStart) * 1_000
        guard !fragments.isEmpty else {
            let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
            if diagnosticsActive || totalMS > 20 {
                markdownEditorLogger.debug(
                    "Source paste line number draw empty. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), visibleMS=\(visibleMS, privacy: .public), fragmentsMS=\(fragmentsMS, privacy: .public), textLength=\(textStorage.length, privacy: .public), visibleRange=(\(visibleRange.location, privacy: .public), \(visibleRange.length, privacy: .public))"
                )
                if diagnosticsActive {
                    textView.markSourcePasteDiagnostics("lineNumber.draw.empty")
                }
            }
            return
        }

        let nsText = textView.string as NSString
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .right
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: max(9, textView.baseFont.pointSize * 0.72), weight: .regular),
            .foregroundColor: textView.configuration.theme.mutedText,
            .paragraphStyle: paragraphStyle
        ]

        let entriesStart = CFAbsoluteTimeGetCurrent()
        let entries = Self.drawEntries(
            for: fragments,
            text: nsText,
            visibleRange: visibleRange,
            textContainerOrigin: textView.textContainerOrigin,
            visibleOriginY: textView.visibleRect.minY,
            ruleThickness: ruleThickness
        )
        let entriesMS = (CFAbsoluteTimeGetCurrent() - entriesStart) * 1_000
        let totalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
        if diagnosticsActive || totalMS > 20 || entriesMS > 8 || fragments.count > 80 {
            markdownEditorLogger.debug(
                "Line number ruler drawEntries. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), visibleMS=\(visibleMS, privacy: .public), fragmentsMS=\(fragmentsMS, privacy: .public), entriesMS=\(entriesMS, privacy: .public), textLength=\(textStorage.length, privacy: .public), visibleRange=(\(visibleRange.location, privacy: .public), \(visibleRange.length, privacy: .public)), fragments=\(fragments.count, privacy: .public), entries=\(entries.count, privacy: .public)"
            )
        }
        let labelsStart = CFAbsoluteTimeGetCurrent()
        for entry in entries {
            "\(entry.lineNumber)".draw(in: entry.rect, withAttributes: attributes)
        }
        let labelsMS = (CFAbsoluteTimeGetCurrent() - labelsStart) * 1_000
        let finalMS = (CFAbsoluteTimeGetCurrent() - totalStart) * 1_000
        if diagnosticsActive || finalMS > 20 || labelsMS > 8 {
            markdownEditorLogger.debug(
                "Line number ruler labels drawn. active=\(diagnosticsActive, privacy: .public), totalMS=\(finalMS, privacy: .public), labelsMS=\(labelsMS, privacy: .public), entries=\(entries.count, privacy: .public)"
            )
            if diagnosticsActive {
                textView.markSourcePasteDiagnostics("lineNumber.draw.end")
            }
        }
    }

    static func drawEntries(
        for fragments: [MarkdownLineFragment],
        text: NSString,
        visibleRange: NSRange? = nil,
        textContainerOrigin: NSPoint,
        visibleOriginY: CGFloat,
        ruleThickness: CGFloat
    ) -> [DrawEntry] {
        var logicalLines: [LogicalLineFragment] = []
        var lineLookupLocations = fragments.map(\.characterRange.location)
        if let visibleRange {
            lineLookupLocations.append(visibleRange.location)
            lineLookupLocations.append(NSMaxRange(visibleRange))
        }
        let lineLookup = LineNumberLookup(text: text, locations: lineLookupLocations)

        for fragment in fragments.sorted(by: {
            if $0.usedRect.minY == $1.usedRect.minY {
                return $0.characterRange.location < $1.characterRange.location
            }
            return $0.usedRect.minY < $1.usedRect.minY
        }) {
            let lineNumber = lineLookup.lineNumber(
                at: fragment.characterRange.location,
                textLength: text.length
            )
            let lineRect = fragment.usedRect.offsetBy(
                dx: textContainerOrigin.x,
                dy: textContainerOrigin.y - visibleOriginY
            )
            if let existingIndex = logicalLines.firstIndex(where: { $0.lineNumber == lineNumber }) {
                if lineRect.minY > logicalLines[existingIndex].lastRect.minY {
                    logicalLines[existingIndex].lastRect = lineRect
                }
                continue
            }
            logicalLines.append(LogicalLineFragment(
                lineNumber: lineNumber,
                firstRect: lineRect,
                lastRect: lineRect
            ))
        }

        guard !logicalLines.isEmpty else { return [] }

        var entries: [DrawEntry] = []
        let defaultStep = inferredLineStep(from: logicalLines)
        if let visibleRange {
            let firstVisibleLine = lineLookup.lineNumber(
                at: visibleRange.location,
                textLength: text.length
            )
            if let first = logicalLines.first, firstVisibleLine < first.lineNumber {
                let step = defaultStep
                for lineNumber in firstVisibleLine..<first.lineNumber {
                    let offset = CGFloat(first.lineNumber - lineNumber)
                    let lineRect = NSRect(
                        x: first.firstRect.minX,
                        y: first.firstRect.minY - step * offset,
                        width: first.firstRect.width,
                        height: first.firstRect.height
                    )
                    entries.append(drawEntry(
                        lineNumber: lineNumber,
                        lineRect: lineRect,
                        ruleThickness: ruleThickness
                    ))
                }
            }
        }

        for index in logicalLines.indices {
            let current = logicalLines[index]
            entries.append(drawEntry(
                lineNumber: current.lineNumber,
                lineRect: current.firstRect,
                ruleThickness: ruleThickness
            ))

            guard logicalLines.indices.contains(index + 1) else { continue }
            let next = logicalLines[index + 1]
            let missingLineCount = max(0, next.lineNumber - current.lineNumber - 1)
            guard missingLineCount > 0 else { continue }

            let step = max(
                1,
                (next.firstRect.minY - current.lastRect.minY) / CGFloat(missingLineCount + 1)
            )
            for missingOffset in 1...missingLineCount {
                let lineNumber = current.lineNumber + missingOffset
                let lineRect = NSRect(
                    x: current.firstRect.minX,
                    y: current.lastRect.minY + step * CGFloat(missingOffset),
                    width: current.firstRect.width,
                    height: current.firstRect.height
                )
                entries.append(drawEntry(
                    lineNumber: lineNumber,
                    lineRect: lineRect,
                    ruleThickness: ruleThickness
                ))
            }
        }

        if let visibleRange,
           let last = logicalLines.last {
            let lastVisibleLocation = min(text.length, NSMaxRange(visibleRange))
            let lastVisibleLine = lineLookup.lineNumber(
                at: lastVisibleLocation,
                textLength: text.length
            )
            if lastVisibleLine > last.lineNumber {
                for offset in 1...(lastVisibleLine - last.lineNumber) {
                    let lineNumber = last.lineNumber + offset
                    let lineRect = NSRect(
                        x: last.firstRect.minX,
                        y: last.lastRect.minY + defaultStep * CGFloat(offset),
                        width: last.firstRect.width,
                        height: last.firstRect.height
                    )
                    entries.append(drawEntry(
                        lineNumber: lineNumber,
                        lineRect: lineRect,
                        ruleThickness: ruleThickness
                    ))
                }
            }
        }

        return entries
    }

    private func backgroundColor(for textView: NativeTextView) -> NSColor {
        if textView.drawsBackground,
           textView.backgroundColor != .clear {
            return textView.backgroundColor
        }
        return textView.configuration.theme.editorBackground
    }

    private static func inferredLineStep(from logicalLines: [LogicalLineFragment]) -> CGFloat {
        for index in logicalLines.indices where logicalLines.indices.contains(index + 1) {
            let current = logicalLines[index]
            let next = logicalLines[index + 1]
            let lineDistance = max(1, next.lineNumber - current.lineNumber)
            let step = (next.firstRect.minY - current.lastRect.minY) / CGFloat(lineDistance)
            if step.isFinite, step > 0 {
                return step
            }
        }
        return max(1, logicalLines.first?.firstRect.height ?? 1)
    }

    private static func drawEntry(
        lineNumber: Int,
        lineRect: NSRect,
        ruleThickness: CGFloat
    ) -> DrawEntry {
        DrawEntry(
            lineNumber: lineNumber,
            rect: NSRect(
                x: 2,
                y: lineRect.minY + 1,
                width: max(1, ruleThickness - 8),
                height: max(1, lineRect.height)
            )
        )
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
