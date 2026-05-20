//
//  AppKitSyntaxHighlightingServiceAdapter.swift
//  MarkdownEngineAppKit
//
//  Bridges the AppKit-facing SyntaxHighlighter protocol into Core's semantic
//  SyntaxHighlightingService so source and WYSIWYG render plans can share the
//  same code-block token styling path.
//

import AppKit
import Foundation
import MarkdownEngineCore

struct AppKitSyntaxHighlightingServiceAdapter: SyntaxHighlightingService {
    private let highlighter: any SyntaxHighlighter

    init(_ highlighter: any SyntaxHighlighter) {
        self.highlighter = highlighter
    }

    func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        guard let highlighted = highlighter.highlight(code: code, language: language) else {
            return []
        }

        let fullRange = NSRange(location: 0, length: highlighted.length)
        var spans: [SyntaxHighlightSpan] = []
        highlighted.enumerateAttribute(.foregroundColor, in: fullRange) { value, range, _ in
            guard range.length > 0, let color = value as? NSColor else { return }
            spans.append(SyntaxHighlightSpan(
                range: range,
                tokenKind: Self.tokenKind(for: color)
            ))
        }
        return spans
    }

    static func tokenKind(for color: NSColor) -> String {
        guard let resolved = color.usingColorSpace(.deviceRGB)
            ?? color.usingColorSpace(.sRGB) else {
            return "highlighter.rgba.000000FF"
        }
        return String(
            format: "highlighter.rgba.%02X%02X%02X%02X",
            colorByte(resolved.redComponent),
            colorByte(resolved.greenComponent),
            colorByte(resolved.blueComponent),
            colorByte(resolved.alphaComponent)
        )
    }

    static func color(from tokenKind: String) -> NSColor? {
        let prefix = "highlighter.rgba."
        guard tokenKind.hasPrefix(prefix) else { return nil }
        let hex = String(tokenKind.dropFirst(prefix.count))
        guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        return NSColor(
            calibratedRed: CGFloat((value >> 24) & 0xFF) / 255.0,
            green: CGFloat((value >> 16) & 0xFF) / 255.0,
            blue: CGFloat((value >> 8) & 0xFF) / 255.0,
            alpha: CGFloat(value & 0xFF) / 255.0
        )
    }

    private static func colorByte(_ value: CGFloat) -> Int {
        max(0, min(255, Int((value * 255).rounded())))
    }
}
