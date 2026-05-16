//
//  MarkdownStyler+Diagrams.swift
//  MarkdownEngineAppKit
//
//  Mermaid fenced block rendering.
//

import AppKit
import Foundation
import MarkdownEngineCore

extension MarkdownStyler {
    static func styleMermaidDiagrams(_ ctx: StylingContext) -> [StyledRange] {
        var attrs: [StyledRange] = []

        for (idx, token) in ctx.tokens.enumerated() where token.kind == .mermaidBlock {
            guard ctx.includesScopedRange(token.range) else { continue }
            let isActive = ctx.activeTokenIndices.contains(idx)
            let source = ctx.nsText.substring(with: token.contentRange)
            attrs.append((token.range, [.spellingState: 0]))

            if !isActive,
               let request = MarkdownTokenizer.mermaidDiagramRequest(from: token, in: ctx.text),
               let result = ctx.services.diagrams.render(diagram: request, theme: ctx.configuration.theme),
               token.standaloneParagraphRange(in: ctx.nsText) != nil {
                let rendered = appendRenderedStandaloneBlock(
                    for: token,
                    rawContent: source,
                    image: result.image,
                    imageBounds: CGRect(origin: .zero, size: result.size),
                    paragraphSpacingBefore: ctx.configuration.codeBlock.paragraphSpacing,
                    paragraphSpacing: ctx.configuration.codeBlock.paragraphSpacing,
                    alignment: .center,
                    mode: .collapsedSource(markerTexts: []),
                    ctx: ctx,
                    attrs: &attrs
                )
                if rendered { continue }
            }

            appendMermaidSourceAttributes(for: token, isActive: isActive, ctx: ctx, attrs: &attrs)
        }

        return attrs
    }

    private static func appendMermaidSourceAttributes(
        for token: MarkdownToken,
        isActive: Bool,
        ctx: StylingContext,
        attrs: inout [StyledRange]
    ) {
        let codeContent = ctx.nsText.substring(with: token.contentRange)
        let language = MarkdownTokenizer.extractLanguage(from: token, in: ctx.text)
        attrs.append((token.range, [
            .font: ctx.codeFont,
            .backgroundColor: ctx.codeBackgroundColor,
            .paragraphStyle: ctx.codeParagraphStyle
        ]))

        if !codeContent.isEmpty,
           ctx.shouldRunSyntaxHighlighting(for: token),
           let highlighted = ctx.services.syntaxHighlighter.highlight(code: codeContent, language: language) {
            highlighted.enumerateAttributes(in: NSRange(location: 0, length: highlighted.length)) { highlightAttrs, range, _ in
                guard let foregroundColor = highlightAttrs[.foregroundColor] else { return }
                let absoluteRange = NSRange(location: token.contentRange.location + range.location, length: range.length)
                attrs.append((absoluteRange, [.foregroundColor: foregroundColor]))
            }
        }

        let markerAttributes: [NSAttributedString.Key: Any] = isActive
            ? [.foregroundColor: ctx.configuration.theme.mutedText, .font: ctx.codeFont]
            : [.foregroundColor: NSColor.clear, .font: ctx.hiddenMarkerFont]
        token.markerRanges.forEach { attrs.append(($0, markerAttributes)) }
    }
}
