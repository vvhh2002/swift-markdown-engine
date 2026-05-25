//
//  MarkdownStyler+Code.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Fenced code blocks and inline code spans.
//

import AppKit
import Foundation
import MarkdownEngineCore

extension MarkdownStyler {

    // MARK: Fenced Code Blocks

    static func styleCodeBlocks(_ ctx: StylingContext) -> [StyledRange] {
        var attrs: [StyledRange] = []
        for (idx, token) in ctx.tokens.enumerated() where token.kind == .codeBlock {
            guard ctx.includesScopedRange(token.range) else { continue }
            let isActive = ctx.activeTokenIndices.contains(idx)
            attrs.append((token.range, [
                .font: ctx.codeFont,
                .backgroundColor: ctx.codeBackgroundColor,
                .paragraphStyle: ctx.codeParagraphStyle
            ]))

            let markerAttributes: [NSAttributedString.Key: Any] = isActive
                ? [.foregroundColor: ctx.configuration.theme.mutedText, .font: ctx.codeFont]
                : [.foregroundColor: NSColor.clear, .font: ctx.hiddenMarkerFont]
            token.markerRanges.forEach { attrs.append(($0, markerAttributes)) }
        }
        return attrs
    }

    // MARK: Inline Code

    static func styleInlineCode(_ ctx: StylingContext) -> [StyledRange] {
        var attrs: [StyledRange] = []
        for (idx, token) in ctx.tokens.enumerated() where token.kind == .inlineCode {
            guard ctx.includesScopedRange(token.range) else { continue }
            let isActive = ctx.activeTokenIndices.contains(idx)
            attrs.append((token.contentRange, [
                .font: ctx.codeFont,
                .foregroundColor: ctx.configuration.theme.inlineCodeText,
                .backgroundColor: ctx.configuration.theme.inlineCodeBackground
            ]))
            let inlineMarkerAttributes: [NSAttributedString.Key: Any] = isActive
                ? [
                    .foregroundColor: ctx.configuration.theme.mutedText,
                    .font: ctx.codeFont
                ]
                : [
                    .foregroundColor: ctx.configuration.theme.mutedText.withAlphaComponent(ctx.configuration.markers.inlineCodeMarkerAlpha),
                    .font: ctx.inlineMarkerFont
                ]
            token.markerRanges.forEach { attrs.append(($0, inlineMarkerAttributes)) }
        }
        return attrs
    }
}
