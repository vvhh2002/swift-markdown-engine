//
//  UIKitMermaidPlaceholderRenderer.swift
//  MarkdownEngineDiagrams
//
//  Lightweight UIKit Mermaid fallback renderer.
//

#if canImport(UIKit)
import Foundation
import MarkdownEngineCore
import MarkdownEngineUIKit
import UIKit

public struct UIKitMermaidPlaceholderRenderer: MermaidDiagramRenderer {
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

    public func render(diagram: MermaidDiagramRequest, theme: UIKitTheme) -> UIKitMermaidRenderResult? {
        let text = placeholderText(for: diagram)
        let padding = CGSize(width: 18, height: 14)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = .left
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: theme.mutedText,
            .paragraphStyle: paragraph
        ]
        let maxTextWidth = max(80, maxWidth - padding.width * 2)
        let textBounds = (text as NSString).boundingRect(
            with: CGSize(width: maxTextWidth, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        let size = CGSize(
            width: min(maxWidth, max(240, ceil(textBounds.width) + padding.width * 2)),
            height: max(minHeight, ceil(textBounds.height) + padding.height * 2)
        )

        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let bounds = CGRect(origin: .zero, size: size)
            theme.codeBlockBackground.setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 6).fill()
            UIColor.separator.setStroke()
            UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 6).stroke()

            (text as NSString).draw(
                with: bounds.insetBy(dx: padding.width, dy: padding.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attributes,
                context: nil
            )
        }

        return UIKitMermaidRenderResult(image: image, size: size)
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
