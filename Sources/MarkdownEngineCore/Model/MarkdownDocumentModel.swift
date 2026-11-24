//
//  MarkdownDocumentModel.swift
//  MarkdownEngineCore
//
//  Block-aware document model derived from the platform-neutral markup tree.
//

import Foundation

public struct MarkdownDocumentNodeID: Sendable, Hashable, Equatable, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue
    }
}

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
    case yamlFrontMatter
    case tocMarker
    case pageBreak
    case blockQuote(level: Int)
    case callout(kind: MarkdownCalloutKind, level: Int)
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
    case htmlImage
    case imageEmbed
    case inlineCode
    case emphasis
    case strong
    case strongEmphasis
    case strikethrough
    case underline
    case highlight
    case subscriptText
    case superscriptText
    case htmlInline(tagName: String)
    case htmlEntity
    case htmlMedia(kind: MarkdownHTMLMediaKind)
    case emojiShortcode
    case footnoteReference(id: String)
    case latexInline
    case unsupported
}

public enum RenderedBlockKind: Sendable, Equatable {
    case markdownImage(MarkdownImageRequest)
    case embeddedImage(EmbeddedImageRequest)
    case htmlMedia(MarkdownHTMLMediaRequest)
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
    public let stableID: MarkdownDocumentNodeID
    public let kind: InlineKind
    public let range: NSRange
    public let sourceRange: MarkdownSourceRange
    public let contentRange: NSRange?
    public let markerRanges: [NSRange]
    public let children: [InlineNode]

    public init(
        id: MarkdownMarkupNodeID,
        stableID: MarkdownDocumentNodeID? = nil,
        kind: InlineKind,
        range: NSRange,
        sourceRange: MarkdownSourceRange,
        contentRange: NSRange? = nil,
        markerRanges: [NSRange] = [],
        children: [InlineNode] = []
    ) {
        self.id = id
        self.stableID = stableID ?? MarkdownDocumentNodeID("inline:\(id.location):\(id.length)")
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
    public let stableID: MarkdownDocumentNodeID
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
        stableID: MarkdownDocumentNodeID? = nil,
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
        self.stableID = stableID ?? MarkdownDocumentNodeID("block:\(id.location):\(id.length)")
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
        public let stableID: MarkdownDocumentNodeID
        public let kind: BlockKind
        public let sourceRange: MarkdownSourceRange
        public let contentRange: NSRange?
        public let markerRanges: [NSRange]

        public init(
            blockID: MarkdownBlockID,
            stableID: MarkdownDocumentNodeID? = nil,
            kind: BlockKind,
            sourceRange: MarkdownSourceRange,
            contentRange: NSRange? = nil,
            markerRanges: [NSRange] = []
        ) {
            self.blockID = blockID
            self.stableID = stableID ?? MarkdownDocumentNodeID("block:\(blockID.location):\(blockID.length)")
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

public struct MarkdownDocumentIdentityIndex: Sendable, Equatable {
    public let blocksByStableID: [MarkdownDocumentNodeID: BlockNode]
    public let inlinesByStableID: [MarkdownDocumentNodeID: InlineNode]
    public let blockStableIDsByRangeID: [MarkdownBlockID: MarkdownDocumentNodeID]

    public init(model: MarkdownDocumentModel) {
        let blocks = model.flattenedBlocks
        let inlineNodes = blocks.flatMap { $0.inlineTree.flattened() }
        self.blocksByStableID = Dictionary(uniqueKeysWithValues: blocks.map { ($0.stableID, $0) })
        self.inlinesByStableID = Dictionary(uniqueKeysWithValues: inlineNodes.map { ($0.stableID, $0) })
        self.blockStableIDsByRangeID = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0.stableID) })
    }

    public func block(for stableID: MarkdownDocumentNodeID) -> BlockNode? {
        blocksByStableID[stableID]
    }

    public func inline(for stableID: MarkdownDocumentNodeID) -> InlineNode? {
        inlinesByStableID[stableID]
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

    public var flattenedInlineNodes: [InlineNode] {
        flattenedBlocks.flatMap { $0.inlineTree.flattened() }
    }

    public var identityIndex: MarkdownDocumentIdentityIndex {
        MarkdownDocumentIdentityIndex(model: self)
    }

    public var outline: MarkdownDocumentOutline {
        MarkdownDocumentOutline(model: self)
    }

    public var frontMatter: MarkdownFrontMatter? {
        guard let block = flattenedBlocks.first(where: { $0.kind == .yamlFrontMatter }),
              let contentRange = block.contentRange,
              contentRange.location >= 0,
              NSMaxRange(contentRange) <= (source as NSString).length else {
            return nil
        }
        return MarkdownFrontMatter.parse(
            (source as NSString).substring(with: contentRange),
            sourceRange: block.range
        )
    }

    public func block(for id: MarkdownBlockID) -> BlockNode? {
        flattenedBlocks.first { $0.id == id }
    }

    public func block(forStableID stableID: MarkdownDocumentNodeID) -> BlockNode? {
        identityIndex.block(for: stableID)
    }

    public func inline(forStableID stableID: MarkdownDocumentNodeID) -> InlineNode? {
        identityIndex.inline(for: stableID)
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
        var builder = MarkdownDocumentModelBuilder(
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
                    stableID: $0.stableID,
                    kind: $0.kind,
                    sourceRange: $0.sourceRange,
                    contentRange: $0.contentRange,
                    markerRanges: $0.markerRanges
                )
            })
        )
    }

    public static func sourceIdentityPlaceholder(from source: String) -> MarkdownDocumentModel {
        let sourceMap = MarkdownSourceMap(text: source)
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
        let sourceRange = sourceMap.sourceRange(for: fullRange)
        let rootID = MarkdownBlockID(fullRange)
        let root = BlockNode(
            id: rootID,
            kind: .document,
            range: fullRange,
            sourceRange: sourceRange
        )
        return MarkdownDocumentModel(
            source: source,
            root: root,
            sourceMap: sourceMap,
            sourceMapping: SourceMapping(entries: [
                SourceMapping.Entry(
                    blockID: rootID,
                    kind: .document,
                    sourceRange: sourceRange
                )
            ])
        )
    }
}

private struct MarkdownDocumentModelBuilder {
    let source: String
    let markupRoot: MarkdownMarkupNode
    let expandedBlockIDs: Set<MarkdownBlockID>
    let failedBlockIDs: Set<MarkdownBlockID>
    var blockIdentityCounts: [String: Int] = [:]
    var inlineIdentityCounts: [String: Int] = [:]

    mutating func blockNode(from node: MarkdownMarkupNode) -> BlockNode? {
        guard let kind = blockKind(for: node) else { return nil }
        let id = MarkdownBlockID(node.range)
        let stableID = nextStableID(prefix: "block", kindKey: String(describing: kind), node: node)
        var blockChildren: [BlockNode] = []
        for child in node.children {
            if let childBlock = blockNode(from: child) {
                blockChildren.append(childBlock)
            }
        }
        var inlineNodes: [InlineNode] = []
        for child in node.children {
            if let childInline = inlineNode(from: child) {
                inlineNodes.append(childInline)
            }
        }
        return BlockNode(
            id: id,
            stableID: stableID,
            kind: kind,
            range: node.range,
            sourceRange: node.sourceRange,
            contentRange: node.contentRange,
            markerRanges: node.markerRanges,
            inlineTree: InlineTree(nodes: inlineNodes),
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

    private mutating func inlineNode(from node: MarkdownMarkupNode) -> InlineNode? {
        guard let kind = InlineKind(markupKind: node.kind) else { return nil }
        let stableID = nextStableID(prefix: "inline", kindKey: String(describing: kind), node: node)
        var children: [InlineNode] = []
        for child in node.children {
            if let childInline = inlineNode(from: child) {
                children.append(childInline)
            }
        }
        return InlineNode(
            id: node.markupID,
            stableID: stableID,
            kind: kind,
            range: node.range,
            sourceRange: node.sourceRange,
            contentRange: node.contentRange,
            markerRanges: node.markerRanges,
            children: children
        )
    }

    private mutating func nextStableID(
        prefix: String,
        kindKey: String,
        node: MarkdownMarkupNode
    ) -> MarkdownDocumentNodeID {
        let sourceFragment = sourceFragment(for: node.range)
        let base = "\(prefix):\(stableHash(kindKey)):\(stableHash(sourceFragment))"
        let occurrence: Int
        if prefix == "block" {
            occurrence = blockIdentityCounts[base, default: 0]
            blockIdentityCounts[base] = occurrence + 1
        } else {
            occurrence = inlineIdentityCounts[base, default: 0]
            inlineIdentityCounts[base] = occurrence + 1
        }
        return MarkdownDocumentNodeID("\(base):\(occurrence)")
    }

    private func sourceFragment(for range: NSRange) -> String {
        let nsText = source as NSString
        guard range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              NSMaxRange(range) <= nsText.length else {
            return ""
        }
        return nsText.substring(with: range)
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
            case .image, .htmlImage, .imageEmbed, .htmlMedia:
                return child.standaloneParagraphRange(in: nsText) != nil
            default:
                return false
            }
        }
        guard candidates.count == 1, let candidate = candidates.first else { return nil }

        switch candidate.kind {
        case .image, .htmlImage:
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
        case .htmlMedia:
            guard let request = candidate.htmlMediaRequest(in: source) else { return nil }
            return RenderedBlockRuntime(
                kind: .htmlMedia(request),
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

private func stableHash(_ text: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 1_099_511_628_211
    }
    return String(hash, radix: 16)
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
        case .yamlFrontMatter:
            self = .yamlFrontMatter
        case .tocMarker:
            self = .tocMarker
        case .pageBreak:
            self = .pageBreak
        case .blockQuote(let level):
            self = .blockQuote(level: level)
        case .callout(let kind, let level):
            self = .callout(kind: kind, level: level)
        case .thematicBreak:
            self = .thematicBreak
        case .codeBlock(let language):
            self = .codeBlock(language: language)
        case .mermaidBlock:
            self = .mermaidBlock
        case .latexBlock:
            self = .latexBlock
        case .htmlBlock:
            self = .htmlBlock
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
        case .link, .wikiLink, .image, .htmlImage, .imageEmbed, .inlineCode, .emphasis, .strong,
             .strongEmphasis, .strikethrough, .underline, .highlight, .subscriptText, .superscriptText,
             .htmlInline, .htmlEntity, .escapedCharacter, .htmlMedia, .emojiShortcode, .footnoteReference, .latexInline:
            return nil
        }
    }
}

private extension InlineKind {
    init?(markupKind: MarkdownMarkupKind) {
        switch markupKind {
        case .escapedCharacter:
            // An escaped character is ordinary text to the document model.
            return nil
        case .link:
            self = .link
        case .wikiLink:
            self = .wikiLink
        case .image:
            self = .image
        case .htmlImage:
            self = .htmlImage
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
        case .underline:
            self = .underline
        case .highlight:
            self = .highlight
        case .subscriptText:
            self = .subscriptText
        case .superscriptText:
            self = .superscriptText
        case .htmlInline(let tagName):
            self = .htmlInline(tagName: tagName)
        case .htmlEntity:
            self = .htmlEntity
        case .htmlMedia(let kind):
            self = .htmlMedia(kind: kind)
        case .emojiShortcode:
            self = .emojiShortcode
        case .footnoteReference(let id):
            self = .footnoteReference(id: id)
        case .latexInline:
            self = .latexInline
        case .document, .paragraph, .heading, .yamlFrontMatter, .tocMarker, .pageBreak,
             .blockQuote, .callout, .thematicBreak, .htmlBlock, .codeBlock, .mermaidBlock, .orderedList,
             .unorderedList, .listItem, .table, .tableHead,
             .tableBody, .tableRow, .tableCell, .footnoteDefinition, .linkReferenceDefinition,
             .latexBlock:
            return nil
        }
    }
}
