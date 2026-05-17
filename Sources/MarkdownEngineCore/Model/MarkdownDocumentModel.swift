//
//  MarkdownDocumentModel.swift
//  MarkdownEngineCore
//
//  Block-aware document model derived from the platform-neutral markup tree.
//

import Foundation

public struct MarkdownBlockID: Sendable, Hashable, Equatable {
    public let location: Int
    public let length: Int

    public init(_ range: NSRange) {
        self.location = range.location
        self.length = range.length
    }

    public var range: NSRange {
        NSRange(location: location, length: length)
    }
}

public enum BlockKind: Sendable, Equatable {
    case document
    case paragraph
    case heading(level: Int)
    case blockQuote(level: Int)
    case thematicBreak
    case codeBlock(language: String?)
    case mermaidBlock
    case latexBlock
    case orderedList(startIndex: Int, indentLevel: Int)
    case unorderedList(indentLevel: Int)
    case listItem(marker: String, orderedNumber: Int?, indentLevel: Int, checked: Bool?)
    case table(columns: [MarkdownTableColumn])
    case tableHead
    case tableBody
    case tableRow(index: Int)
    case tableCell(row: Int, column: Int, alignment: MarkdownTableAlignment)
    case footnoteDefinition(id: String)
    case linkReferenceDefinition(id: String)
    case htmlBlock
    case unsupported
}

public enum InlineKind: Sendable, Equatable {
    case link
    case wikiLink
    case image
    case imageEmbed
    case inlineCode
    case emphasis
    case strong
    case strongEmphasis
    case strikethrough
    case footnoteReference(id: String)
    case latexInline
    case unsupported
}

public enum RenderedBlockKind: Sendable, Equatable {
    case markdownImage(MarkdownImageRequest)
    case embeddedImage(EmbeddedImageRequest)
    case mermaidDiagram(MermaidDiagramRequest)
    case latexBlock
}

public enum RenderedBlockRuntimeState: Sendable, Equatable {
    case rendered
    case sourceExpanded
    case failedFallback
}

public struct RenderedBlockRuntime: Sendable, Equatable {
    public let kind: RenderedBlockKind
    public let state: RenderedBlockRuntimeState
    public let sourceRange: NSRange
    public let contentRange: NSRange?

    public init(
        kind: RenderedBlockKind,
        state: RenderedBlockRuntimeState,
        sourceRange: NSRange,
        contentRange: NSRange? = nil
    ) {
        self.kind = kind
        self.state = state
        self.sourceRange = sourceRange
        self.contentRange = contentRange
    }
}

public struct InlineNode: Sendable, Equatable {
    public let id: MarkdownMarkupNodeID
    public let kind: InlineKind
    public let range: NSRange
    public let sourceRange: MarkdownSourceRange
    public let contentRange: NSRange?
    public let markerRanges: [NSRange]
    public let children: [InlineNode]

    public init(
        id: MarkdownMarkupNodeID,
        kind: InlineKind,
        range: NSRange,
        sourceRange: MarkdownSourceRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        children: [InlineNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.range = range
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.markerRanges = markerRanges
        self.children = children
    }
}

public struct InlineTree: Sendable, Equatable {
    public let nodes: [InlineNode]

    public init(nodes: [InlineNode] = []) {
        self.nodes = nodes
    }

    public var isEmpty: Bool {
        nodes.isEmpty
    }

    public func flattened() -> [InlineNode] {
        nodes.flatMap { node in
            [node] + InlineTree(nodes: node.children).flattened()
        }
    }
}

public struct BlockNode: Sendable, Equatable {
    public let id: MarkdownBlockID
    public let kind: BlockKind
    public let range: NSRange
    public let sourceRange: MarkdownSourceRange
    public let contentRange: NSRange?
    public let markerRanges: [NSRange]
    public let inlineTree: InlineTree
    public let renderedRuntime: RenderedBlockRuntime?
    public let children: [BlockNode]

    public init(
        id: MarkdownBlockID,
        kind: BlockKind,
        range: NSRange,
        sourceRange: MarkdownSourceRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        inlineTree: InlineTree = InlineTree(),
        renderedRuntime: RenderedBlockRuntime? = nil,
        children: [BlockNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.range = range
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.markerRanges = markerRanges
        self.inlineTree = inlineTree
        self.renderedRuntime = renderedRuntime
        self.children = children
    }

    public func descendants(includingSelf: Bool = false) -> [BlockNode] {
        var result = includingSelf ? [self] : []
        for child in children {
            result.append(child)
            result.append(contentsOf: child.descendants())
        }
        return result
    }
}

public struct SourceMapping: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let blockID: MarkdownBlockID
        public let kind: BlockKind
        public let sourceRange: MarkdownSourceRange
        public let contentRange: NSRange?
        public let markerRanges: [NSRange]

        public init(
            blockID: MarkdownBlockID,
            kind: BlockKind,
            sourceRange: MarkdownSourceRange,
            contentRange: NSRange? = nil,
            markerRanges: [NSRange] = []
        ) {
            self.blockID = blockID
            self.kind = kind
            self.sourceRange = sourceRange
            self.contentRange = contentRange
            self.markerRanges = markerRanges
        }
    }

    public let entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func entry(for blockID: MarkdownBlockID) -> Entry? {
        entries.first { $0.blockID == blockID }
    }

    public func sourceRange(for blockID: MarkdownBlockID) -> NSRange? {
        entry(for: blockID)?.sourceRange.nsRange
    }

    public func entries(intersecting range: NSRange) -> [Entry] {
        entries.filter { NSIntersectionRange($0.sourceRange.nsRange, range).length > 0 }
    }

    public func blockID(containingStorageLocation location: Int) -> MarkdownBlockID? {
        entries
            .filter { NSLocationInRange(location, $0.sourceRange.nsRange) }
            .sorted {
                if $0.sourceRange.nsRange.length == $1.sourceRange.nsRange.length {
                    return $0.sourceRange.nsRange.location > $1.sourceRange.nsRange.location
                }
                return $0.sourceRange.nsRange.length < $1.sourceRange.nsRange.length
            }
            .first?
            .blockID
    }
}

public struct MarkdownDocumentModel: Sendable, Equatable {
    public let source: String
    public let root: BlockNode
    public let sourceMap: MarkdownSourceMap
    public let sourceMapping: SourceMapping

    public init(
        source: String,
        root: BlockNode,
        sourceMap: MarkdownSourceMap,
        sourceMapping: SourceMapping
    ) {
        self.source = source
        self.root = root
        self.sourceMap = sourceMap
        self.sourceMapping = sourceMapping
    }

    public var blocks: [BlockNode] {
        root.children
    }

    public var flattenedBlocks: [BlockNode] {
        root.descendants(includingSelf: true)
    }

    public func block(for id: MarkdownBlockID) -> BlockNode? {
        flattenedBlocks.first { $0.id == id }
    }

    public func block(containingStorageLocation location: Int) -> BlockNode? {
        guard let id = sourceMapping.blockID(containingStorageLocation: location) else { return nil }
        return block(for: id)
    }

    public func blocks(intersectingStorageRange range: NSRange) -> [BlockNode] {
        sourceMapping.entries(intersecting: range).compactMap { block(for: $0.blockID) }
    }

    public static func build(
        from source: String,
        expandedBlockIDs: Set<MarkdownBlockID> = [],
        failedBlockIDs: Set<MarkdownBlockID> = []
    ) -> MarkdownDocumentModel {
        let markup = MarkdownMarkupParser.parse(source)
        return build(
            from: source,
            markup: markup,
            expandedBlockIDs: expandedBlockIDs,
            failedBlockIDs: failedBlockIDs
        )
    }

    public static func build(
        from source: String,
        markup: MarkdownMarkupNode,
        expandedBlockIDs: Set<MarkdownBlockID> = [],
        failedBlockIDs: Set<MarkdownBlockID> = []
    ) -> MarkdownDocumentModel {
        let sourceMap = MarkdownSourceMap(text: source)
        let builder = MarkdownDocumentModelBuilder(
            source: source,
            markupRoot: markup,
            expandedBlockIDs: expandedBlockIDs,
            failedBlockIDs: failedBlockIDs
        )
        let root = builder.blockNode(from: markup) ?? BlockNode(
            id: MarkdownBlockID(markup.range),
            kind: .document,
            range: markup.range,
            sourceRange: markup.sourceRange
        )
        return MarkdownDocumentModel(
            source: source,
            root: root,
            sourceMap: sourceMap,
            sourceMapping: SourceMapping(entries: root.descendants(includingSelf: true).map {
                SourceMapping.Entry(
                    blockID: $0.id,
                    kind: $0.kind,
                    sourceRange: $0.sourceRange,
                    contentRange: $0.contentRange,
                    markerRanges: $0.markerRanges
                )
            })
        )
    }
}

private struct MarkdownDocumentModelBuilder {
    let source: String
    let markupRoot: MarkdownMarkupNode
    let expandedBlockIDs: Set<MarkdownBlockID>
    let failedBlockIDs: Set<MarkdownBlockID>

    func blockNode(from node: MarkdownMarkupNode) -> BlockNode? {
        guard let kind = blockKind(for: node) else { return nil }
        let id = MarkdownBlockID(node.range)
        let blockChildren = node.children.compactMap(blockNode)
        let inlineTree = InlineTree(nodes: node.children.compactMap(inlineNode))
        return BlockNode(
            id: id,
            kind: kind,
            range: node.range,
            sourceRange: node.sourceRange,
            contentRange: node.contentRange,
            markerRanges: node.markerRanges,
            inlineTree: inlineTree,
            renderedRuntime: renderedRuntime(for: node, blockID: id),
            children: blockChildren
        )
    }

    private func blockKind(for node: MarkdownMarkupNode) -> BlockKind? {
        if node.kind == .paragraph, isHTMLBlockParagraph(node) {
            return .htmlBlock
        }
        return BlockKind(markupKind: node.kind)
    }

    private func inlineNode(from node: MarkdownMarkupNode) -> InlineNode? {
        guard let kind = InlineKind(markupKind: node.kind) else { return nil }
        return InlineNode(
            id: node.markupID,
            kind: kind,
            range: node.range,
            sourceRange: node.sourceRange,
            contentRange: node.contentRange,
            markerRanges: node.markerRanges,
            children: node.children.compactMap(inlineNode)
        )
    }

    private func renderedRuntime(
        for node: MarkdownMarkupNode,
        blockID: MarkdownBlockID
    ) -> RenderedBlockRuntime? {
        let state = runtimeState(for: blockID)
        switch node.kind {
        case .mermaidBlock:
            guard let request = node.mermaidDiagramRequest(in: source) else { return nil }
            return RenderedBlockRuntime(
                kind: .mermaidDiagram(request),
                state: state,
                sourceRange: node.range,
                contentRange: node.contentRange
            )
        case .latexBlock:
            return RenderedBlockRuntime(
                kind: .latexBlock,
                state: state,
                sourceRange: node.range,
                contentRange: node.contentRange
            )
        case .paragraph:
            return standaloneRenderedInlineRuntime(in: node, state: state)
        default:
            return nil
        }
    }

    private func standaloneRenderedInlineRuntime(
        in node: MarkdownMarkupNode,
        state: RenderedBlockRuntimeState
    ) -> RenderedBlockRuntime? {
        let nsText = source as NSString
        let candidates = node.children.filter { child in
            switch child.kind {
            case .image, .imageEmbed:
                return child.standaloneParagraphRange(in: nsText) != nil
            default:
                return false
            }
        }
        guard candidates.count == 1, let candidate = candidates.first else { return nil }

        switch candidate.kind {
        case .image:
            guard let request = candidate.markdownImageRequest(in: source, markup: markupRoot) else { return nil }
            return RenderedBlockRuntime(
                kind: .markdownImage(request),
                state: state,
                sourceRange: node.range,
                contentRange: candidate.contentRange
            )
        case .imageEmbed:
            guard let contentRange = candidate.contentRange,
                  let request = EmbeddedImageRequest(content: nsText.substring(with: contentRange)) else {
                return nil
            }
            return RenderedBlockRuntime(
                kind: .embeddedImage(request),
                state: state,
                sourceRange: node.range,
                contentRange: candidate.contentRange
            )
        default:
            return nil
        }
    }

    private func runtimeState(for blockID: MarkdownBlockID) -> RenderedBlockRuntimeState {
        if failedBlockIDs.contains(blockID) { return .failedFallback }
        if expandedBlockIDs.contains(blockID) { return .sourceExpanded }
        return .rendered
    }

    private func isHTMLBlockParagraph(_ node: MarkdownMarkupNode) -> Bool {
        guard node.kind == .paragraph, node.children.isEmpty else { return false }
        let nsText = source as NSString
        guard node.range.location != NSNotFound,
              NSMaxRange(node.range) <= nsText.length else {
            return false
        }
        let trimmed = nsText.substring(with: node.range)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("<") else { return false }
        return trimmed.range(
            of: #"^</?[A-Za-z][A-Za-z0-9-]*(\s[^>]*)?>|^<!--"#,
            options: .regularExpression
        ) != nil
    }
}

private extension BlockKind {
    init?(markupKind: MarkdownMarkupKind) {
        switch markupKind {
        case .document:
            self = .document
        case .paragraph:
            self = .paragraph
        case .heading(let level):
            self = .heading(level: level)
        case .blockQuote(let level):
            self = .blockQuote(level: level)
        case .thematicBreak:
            self = .thematicBreak
        case .codeBlock(let language):
            self = .codeBlock(language: language)
        case .mermaidBlock:
            self = .mermaidBlock
        case .latexBlock:
            self = .latexBlock
        case .orderedList(let startIndex, let indentLevel):
            self = .orderedList(startIndex: startIndex, indentLevel: indentLevel)
        case .unorderedList(let indentLevel):
            self = .unorderedList(indentLevel: indentLevel)
        case .listItem(let marker, let orderedNumber, let indentLevel, let checked):
            self = .listItem(
                marker: marker,
                orderedNumber: orderedNumber,
                indentLevel: indentLevel,
                checked: checked
            )
        case .table(let columns):
            self = .table(columns: columns)
        case .tableHead:
            self = .tableHead
        case .tableBody:
            self = .tableBody
        case .tableRow(let index):
            self = .tableRow(index: index)
        case .tableCell(let row, let column, let alignment):
            self = .tableCell(row: row, column: column, alignment: alignment)
        case .footnoteDefinition(let id):
            self = .footnoteDefinition(id: id)
        case .linkReferenceDefinition(let id):
            self = .linkReferenceDefinition(id: id)
        case .link, .wikiLink, .image, .imageEmbed, .inlineCode, .emphasis, .strong,
             .strongEmphasis, .strikethrough, .footnoteReference, .latexInline:
            return nil
        }
    }
}

private extension InlineKind {
    init?(markupKind: MarkdownMarkupKind) {
        switch markupKind {
        case .link:
            self = .link
        case .wikiLink:
            self = .wikiLink
        case .image:
            self = .image
        case .imageEmbed:
            self = .imageEmbed
        case .inlineCode:
            self = .inlineCode
        case .emphasis:
            self = .emphasis
        case .strong:
            self = .strong
        case .strongEmphasis:
            self = .strongEmphasis
        case .strikethrough:
            self = .strikethrough
        case .footnoteReference(let id):
            self = .footnoteReference(id: id)
        case .latexInline:
            self = .latexInline
        case .document, .paragraph, .heading, .blockQuote, .thematicBreak, .codeBlock,
             .mermaidBlock, .orderedList, .unorderedList, .listItem, .table, .tableHead,
             .tableBody, .tableRow, .tableCell, .footnoteDefinition, .linkReferenceDefinition,
             .latexBlock:
            return nil
        }
    }
}
