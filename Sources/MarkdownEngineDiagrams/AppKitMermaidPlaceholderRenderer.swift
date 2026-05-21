//
//  AppKitMermaidPlaceholderRenderer.swift
//  MarkdownEngineDiagrams
//
//  Lightweight AppKit Mermaid fallback renderer.
//

#if canImport(AppKit)
import AppKit
import Foundation
import MarkdownEngineAppKit
import MarkdownEngineCore

public struct AppKitMermaidPlaceholderRenderer: MermaidDiagramRenderer {
    public let maxWidth: CGFloat
    public let minHeight: CGFloat
    public let fontSize: CGFloat
    public let previewLineLimit: Int

    public init(
        maxWidth: CGFloat = 560,
        minHeight: CGFloat = 120,
        fontSize: CGFloat = 12,
        previewLineLimit: Int = 6
    ) {
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.fontSize = fontSize
        self.previewLineLimit = previewLineLimit
    }

    public func render(diagram: MermaidDiagramRequest, theme: MarkdownEditorTheme) -> MermaidRenderResult? {
        guard Thread.isMainThread else {
            var result: MermaidRenderResult?
            DispatchQueue.main.sync {
                result = render(diagram: diagram, theme: theme)
            }
            return result
        }

        let text = placeholderText(for: diagram)
        let padding = CGSize(width: 18, height: 14)
        let font = NSFont.userFixedPitchFont(ofSize: fontSize)
            ?? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = .left

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: theme.mutedText,
            .paragraphStyle: paragraph
        ]
        let maxTextWidth = max(80, maxWidth - padding.width * 2)
        let textBounds = (text as NSString).boundingRect(
            with: CGSize(width: maxTextWidth, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )
        let size = CGSize(
            width: min(maxWidth, max(240, ceil(textBounds.width) + padding.width * 2)),
            height: max(minHeight, ceil(textBounds.height) + padding.height * 2)
        )

        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let bounds = CGRect(origin: .zero, size: size)
        NSColor.textBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6).stroke()

        (text as NSString).draw(
            with: bounds.insetBy(dx: padding.width, dy: padding.height),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )

        return MermaidRenderResult(image: image, size: size)
    }

    private func placeholderText(for diagram: MermaidDiagramRequest) -> String {
        let preview = diagram.source
            .split(whereSeparator: \.isNewline)
            .prefix(max(1, previewLineLimit))
            .joined(separator: "\n")
        return "Mermaid diagram\n\(preview)"
    }
}
#endif
