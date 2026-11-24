//
//  MarkdownTokenCompatibility.swift
//  MarkdownEngineCore
//
//  Legacy token facade generated from the AST.
//

import Foundation

enum MarkdownTokenCompatibility {
    static func indexedMarkup(_ markup: MarkdownMarkupNode) -> MarkdownMarkupNode {
        var nextIndex = 0
        return assigningTokenIndices(to: markup, nextIndex: &nextIndex)
    }

    static func tokens(from markup: MarkdownMarkupNode) -> [MarkdownToken] {
        markup.descendants(includingSelf: true)
            .compactMap { node -> (Int, MarkdownToken)? in
                guard let tokenIndex = node.tokenIndex,
                      let kind = tokenKind(for: node.kind) else {
                    return nil
                }
                return (
                    tokenIndex,
                    MarkdownToken(
                        kind: kind,
                        range: node.range,
                        contentRange: node.contentRange ?? node.range,
                        markerRanges: node.markerRanges
                    )
                )
            }
            .sorted { lhs, rhs in lhs.0 < rhs.0 }
            .map(\.1)
    }

    private static func assigningTokenIndices(
        to node: MarkdownMarkupNode,
        nextIndex: inout Int
    ) -> MarkdownMarkupNode {
        let children = node.children.map {
            assigningTokenIndices(to: $0, nextIndex: &nextIndex)
        }
        let tokenIndex: Int?
        if tokenKind(for: node.kind) != nil {
            tokenIndex = nextIndex
            nextIndex += 1
        } else {
            tokenIndex = nil
        }
        return MarkdownMarkupNode(
            kind: node.kind,
            range: node.range,
            sourceRange: node.sourceRange,
            contentRange: node.contentRange,
            markerRanges: node.markerRanges,
            tokenIndex: tokenIndex,
            children: children
        )
    }

    private static func tokenKind(for kind: MarkdownMarkupKind) -> MarkdownTokenKind? {
        switch kind {
        case .heading:
            return .heading
        case .yamlFrontMatter:
            return .yamlFrontMatter
        case .tocMarker:
            return .tocMarker
        case .pageBreak:
            return .pageBreak
        case .blockQuote:
            return .blockQuote
        case .callout:
            return .callout
        case .thematicBreak:
            return .horizontalRule
        case .htmlBlock:
            return .htmlBlock
        case .codeBlock:
            return .codeBlock
        case .mermaidBlock:
            return .mermaidBlock
        case .listItem(_, _, _, let checked):
            return checked == nil ? .listItem : .taskListItem
        case .table:
            return .table
        case .link:
            return .link
        case .wikiLink:
            return .wikiLink
        case .image:
            return .image
        case .htmlImage:
            return .image
        case .htmlMedia:
            return .htmlMedia
        case .imageEmbed:
            return .imageEmbed
        case .inlineCode:
            return .inlineCode
        case .emphasis:
            return .italic
        case .strong:
            return .bold
        case .strongEmphasis:
            return .boldItalic
        case .strikethrough:
            return .strikethrough
        case .underline:
            return .underline
        case .highlight:
            return .highlight
        case .subscriptText:
            return .subscriptText
        case .superscriptText:
            return .superscriptText
        case .htmlInline:
            return .htmlInline
        case .htmlEntity:
            return .htmlEntity
        case .escapedCharacter:
            // An escaped character is literal text, not a token of its own.
            return nil
        case .emojiShortcode:
            return .emojiShortcode
        case .footnoteDefinition:
            return .footnoteDefinition
        case .footnoteReference:
            return .footnoteReference
        case .linkReferenceDefinition:
            return .linkReferenceDefinition
        case .latexBlock:
            return .blockLatex
        case .latexInline:
            return .inlineLatex
        case .document, .paragraph, .orderedList, .unorderedList, .tableHead, .tableBody, .tableRow, .tableCell:
            return nil
        }
    }
}
