//
//  MarkdownDisplayState.swift
//  MarkdownEngineCore
//
//  Display/storage mapping for WYSIWYG-style Markdown editing.
//

import Foundation

/// How the editor projects Markdown storage text into editable display text.
public enum MarkdownEditingMode: Sendable, Equatable {
    /// Keep Markdown source visible, with the existing wiki-link storage/display
    /// shortening (`[[Name|id]]` -> `[[Name]]`).
    case source
    /// Hide Markdown syntax markers and expose a semantic display string that
    /// can be mapped back to Markdown storage.
    case wysiwyg
}

/// Atomic display objects that occupy one character in the editable display
/// string but map back to a larger Markdown source range.
public enum MarkdownDisplayAtomRole: Sendable, Equatable {
    case taskCheckbox(checked: Bool)
    case embeddedImage(EmbeddedImageRequest)
    case markdownImage(MarkdownImageRequest)
    case mermaidDiagram(MermaidDiagramRequest)
    case latexBlock
    case latexInline
    case horizontalRule
}

public enum MarkdownDisplaySegmentKind: Sendable, Equatable {
    case text
    case atom(MarkdownDisplayAtomRole)
}

/// A visible display range and the Markdown storage range that produced it.
public struct MarkdownDisplaySegment: Sendable, Equatable {
    public let displayRange: NSRange
    public let storageRange: NSRange
    public let kind: MarkdownDisplaySegmentKind
    public let blockID: MarkdownBlockID?

    public init(
        displayRange: NSRange,
        storageRange: NSRange,
        kind: MarkdownDisplaySegmentKind,
        blockID: MarkdownBlockID? = nil
    ) {
        self.displayRange = displayRange
        self.storageRange = storageRange
        self.kind = kind
        self.blockID = blockID
    }
}

public enum MarkdownRangeEdge: Sendable, Equatable {
    case start
    case end
}

/// The editable text shown to a user, plus enough mapping information to turn
/// edits in display coordinates back into Markdown storage coordinates.
public struct MarkdownDisplayState: Sendable, Equatable {
    public let mode: MarkdownEditingMode
    public let storage: String
    public let display: String
    public let segments: [MarkdownDisplaySegment]
    public let wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata]
    public let activeTokenIndices: Set<Int>
    public let documentModel: MarkdownDocumentModel

    public init(
        mode: MarkdownEditingMode,
        storage: String,
        display: String,
        segments: [MarkdownDisplaySegment],
        wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:],
        activeTokenIndices: Set<Int> = [],
        documentModel: MarkdownDocumentModel? = nil
    ) {
        self.mode = mode
        self.storage = storage
        self.display = display
        self.segments = segments
        self.wikiLinkMetadata = wikiLinkMetadata
        self.activeTokenIndices = activeTokenIndices
        self.documentModel = documentModel ?? MarkdownDocumentModel.build(from: storage)
    }

    public func storageLocation(forDisplayLocation location: Int, edge: MarkdownRangeEdge) -> Int {
        let displayLength = (display as NSString).length
        let clamped = max(0, min(location, displayLength))
        guard !segments.isEmpty else {
            return max(0, min(clamped, (storage as NSString).length))
        }

        if clamped == 0 {
            return segments.first?.storageRange.location ?? 0
        }
        if clamped == displayLength {
            return segments.last.map { NSMaxRange($0.storageRange) } ?? (storage as NSString).length
        }

        for segment in segments {
            let displayStart = segment.displayRange.location
            let displayEnd = NSMaxRange(segment.displayRange)

            if clamped < displayStart {
                return segment.storageRange.location
            }

            if clamped >= displayStart && clamped <= displayEnd {
                switch segment.kind {
                case .text:
                    let offset = clamped - displayStart
                    return segment.storageRange.location + min(offset, segment.storageRange.length)
                case .atom:
                    if clamped == displayStart {
                        return edge == .start ? segment.storageRange.location : NSMaxRange(segment.storageRange)
                    }
                    return NSMaxRange(segment.storageRange)
                }
            }
        }

        return (storage as NSString).length
    }

    public func storageRange(forDisplayRange displayRange: NSRange) -> NSRange {
        if displayRange.length > 0,
           let contained = storageRangeForDisplayRangeContainedInSingleSegment(displayRange) {
            return contained
        }
        let start = storageLocation(forDisplayLocation: displayRange.location, edge: .start)
        let end = storageLocation(forDisplayLocation: NSMaxRange(displayRange), edge: .end)
        return NSRange(location: min(start, end), length: abs(end - start))
    }

    private func storageRangeForDisplayRangeContainedInSingleSegment(_ displayRange: NSRange) -> NSRange? {
        guard displayRange.location != NSNotFound else { return nil }
        for segment in segments {
            let segmentStart = segment.displayRange.location
            let segmentEnd = NSMaxRange(segment.displayRange)
            guard displayRange.location >= segmentStart,
                  NSMaxRange(displayRange) <= segmentEnd else { continue }

            switch segment.kind {
            case .text:
                let offset = displayRange.location - segmentStart
                return NSRange(
                    location: segment.storageRange.location + offset,
                    length: min(displayRange.length, segment.storageRange.length - offset)
                )
            case .atom:
                return segment.storageRange
            }
        }
        return nil
    }

    public func displayLocation(forStorageLocation location: Int, edge: MarkdownRangeEdge) -> Int {
        let storageLength = (storage as NSString).length
        let clamped = max(0, min(location, storageLength))
        guard !segments.isEmpty else {
            return max(0, min(clamped, (display as NSString).length))
        }

        if clamped <= segments[0].storageRange.location {
            return segments[0].displayRange.location
        }

        for segment in segments {
            let storageStart = segment.storageRange.location
            let storageEnd = NSMaxRange(segment.storageRange)

            if clamped < storageStart {
                return segment.displayRange.location
            }

            if clamped >= storageStart && clamped <= storageEnd {
                switch segment.kind {
                case .text:
                    let offset = clamped - storageStart
                    return segment.displayRange.location + min(offset, segment.displayRange.length)
                case .atom:
                    if clamped == storageStart {
                        return edge == .start ? segment.displayRange.location : NSMaxRange(segment.displayRange)
                    }
                    return NSMaxRange(segment.displayRange)
                }
            }
        }

        return segments.last.map { NSMaxRange($0.displayRange) } ?? (display as NSString).length
    }

    public func displayRange(forStorageRange storageRange: NSRange) -> NSRange {
        let start = displayLocation(forStorageLocation: storageRange.location, edge: .start)
        let end = displayLocation(forStorageLocation: NSMaxRange(storageRange), edge: .end)
        return NSRange(location: min(start, end), length: abs(end - start))
    }

    public func displayRanges(intersectingStorageRange storageRange: NSRange) -> [NSRange] {
        guard storageRange.location != NSNotFound else { return [] }
        var ranges: [NSRange] = []

        for segment in segments {
            let intersection = NSIntersectionRange(segment.storageRange, storageRange)
            guard intersection.length > 0 else { continue }

            switch segment.kind {
            case .text:
                let offset = intersection.location - segment.storageRange.location
                ranges.append(NSRange(
                    location: segment.displayRange.location + offset,
                    length: min(intersection.length, segment.displayRange.length - offset)
                ))
            case .atom:
                ranges.append(segment.displayRange)
            }
        }

        return ranges
    }

    public func mergedDisplayRange(intersectingStorageRange storageRange: NSRange) -> NSRange? {
        let ranges = displayRanges(intersectingStorageRange: storageRange)
        guard let first = ranges.first else { return nil }
        var lower = first.location
        var upper = NSMaxRange(first)
        for range in ranges.dropFirst() {
            lower = min(lower, range.location)
            upper = max(upper, NSMaxRange(range))
        }
        return NSRange(location: lower, length: upper - lower)
    }

    public func storageRange(forBlockID blockID: MarkdownBlockID) -> NSRange? {
        documentModel.sourceMapping.sourceRange(for: blockID)
    }

    public func displayRanges(forBlockID blockID: MarkdownBlockID) -> [NSRange] {
        let directRanges = displaySegments(forBlockID: blockID).map(\.displayRange)
        if !directRanges.isEmpty {
            return directRanges
        }
        guard let storageRange = storageRange(forBlockID: blockID) else { return [] }
        return displayRanges(intersectingStorageRange: storageRange)
    }

    public func displaySegments(forBlockID blockID: MarkdownBlockID) -> [MarkdownDisplaySegment] {
        segments.filter { $0.blockID == blockID }
    }

    public func block(containingDisplayLocation location: Int) -> BlockNode? {
        if let blockID = blockID(containingDisplayLocation: location) {
            return documentModel.block(for: blockID)
        }
        return nil
    }

    public func blockID(containingDisplayLocation location: Int) -> MarkdownBlockID? {
        let displayLength = (display as NSString).length
        let clamped = max(0, min(location, displayLength))
        for segment in segments {
            let start = segment.displayRange.location
            let end = NSMaxRange(segment.displayRange)
            if clamped >= start && (clamped < end || (clamped == end && segment.displayRange.length == 0)) {
                return segment.blockID
            }
        }
        let storageLocation = storageLocation(forDisplayLocation: clamped, edge: .start)
        return documentModel.block(containingStorageLocation: storageLocation)?.id
    }
}

public enum MarkdownDisplayService {
    public static let objectReplacementCharacter = "\u{FFFC}"
    public static let uncheckedTaskCharacter = "\u{2610}"
    public static let checkedTaskCharacter = "\u{2611}"
    public static let emptyTableCellPlaceholder = " "

    private struct DisplayOperation {
        let storageRange: NSRange
        let replacement: String?
        let kind: MarkdownDisplaySegmentKind?
    }

    private struct DisplayOperationCollector: MarkdownMarkupVisitor {
        let mode: MarkdownEditingMode
        let sourceText: String
        let nsStorage: NSString
        let markupRoot: MarkdownMarkupNode
        let listMarkerReplacements: [String: String]
        let activeTokenIndices: Set<Int>
        var operations: [DisplayOperation] = []

        mutating func defaultVisit(_ node: MarkdownMarkupNode) {
            for child in node.children {
                visit(child)
            }
        }

        mutating func visitHeading(_ node: MarkdownMarkupNode) {
            guard !isActiveSourceRevealBlock(node) else { return }
            appendMarkerHiding(for: node)
            defaultVisit(node)
        }

        mutating func visitBlockQuote(_ node: MarkdownMarkupNode) {
            guard !isActiveSourceRevealBlock(node) else { return }
            appendMarkerHiding(for: node)
            defaultVisit(node)
        }

        mutating func visitThematicBreak(_ node: MarkdownMarkupNode) {
            guard mode == .wysiwyg,
                  !isActiveSourceRevealBlock(node) else { return }
            operations.append(DisplayOperation(
                storageRange: node.range,
                replacement: objectReplacementCharacter,
                kind: .atom(.horizontalRule)
            ))
        }

        mutating func visitCodeBlock(_ node: MarkdownMarkupNode) {
            if !isActiveSourceRevealBlock(node) {
                appendMarkerHiding(for: node)
            }
            defaultVisit(node)
        }

        mutating func visitMermaidBlock(_ node: MarkdownMarkupNode) {
            guard mode == .wysiwyg else { return }
            guard !isActiveSourceRevealBlock(node) else { return }
            guard let request = node.mermaidDiagramRequest(in: sourceText) else { return }
            operations.append(DisplayOperation(
                storageRange: node.range,
                replacement: objectReplacementCharacter,
                kind: .atom(.mermaidDiagram(request))
            ))
        }

        mutating func visitListItem(_ node: MarkdownMarkupNode) {
            guard mode == .wysiwyg,
                  case .listItem(_, _, _, let checked) = node.kind else {
                defaultVisit(node)
                return
            }

            guard !isActiveSourceRevealBlock(node) else { return }
            if let checked, let checkboxRange = node.markerRanges.last {
                if let markerRange = node.markerRanges.first {
                    let markerAndGapRange = NSRange(
                        location: markerRange.location,
                        length: max(0, checkboxRange.location - markerRange.location)
                    )
                    if markerAndGapRange.length > 0 {
                        operations.append(DisplayOperation(
                            storageRange: markerAndGapRange,
                            replacement: "",
                            kind: nil
                        ))
                    }
                }
                operations.append(DisplayOperation(
                    storageRange: checkboxRange,
                    replacement: checked ? checkedTaskCharacter : uncheckedTaskCharacter,
                    kind: .atom(.taskCheckbox(checked: checked))
                ))
            } else if let markerRange = node.markerRanges.first,
                      let replacement = listMarkerReplacements[rangeKey(markerRange)] {
                operations.append(DisplayOperation(
                    storageRange: markerRange,
                    replacement: replacement,
                    kind: nil
                ))
            }
            defaultVisit(node)
        }

        mutating func visitTable(_ node: MarkdownMarkupNode) {
            guard mode == .wysiwyg else {
                defaultVisit(node)
                return
            }
            guard !isActiveSourceRevealBlock(node) else { return }

            operations.append(contentsOf: tableDisplayOperations(for: node, in: nsStorage))
            defaultVisit(node)
        }

        mutating func visitInline(_ node: MarkdownMarkupNode) {
            switch mode {
            case .source:
                if node.kind == .wikiLink,
                   let idTail = wikiLinkIdentifierTailRange(for: node) {
                    operations.append(DisplayOperation(storageRange: idTail, replacement: "", kind: nil))
                }

            case .wysiwyg:
                if isActiveSourceRevealInline(node) {
                    if node.kind == .wikiLink,
                       let idTail = wikiLinkIdentifierTailRange(for: node) {
                        operations.append(DisplayOperation(storageRange: idTail, replacement: "", kind: nil))
                    }
                    return
                }

                switch node.kind {
                case .image:
                    appendMarkdownImage(for: node)
                case .imageEmbed:
                    appendImageEmbed(for: node)
                case .latexBlock:
                    operations.append(DisplayOperation(
                        storageRange: node.range,
                        replacement: objectReplacementCharacter,
                        kind: .atom(.latexBlock)
                    ))
                case .latexInline:
                    operations.append(DisplayOperation(
                        storageRange: node.range,
                        replacement: objectReplacementCharacter,
                        kind: .atom(.latexInline)
                    ))
                case .link, .wikiLink, .footnoteReference:
                    operations.append(contentsOf: hiddenRangesAroundContent(for: node))
                case .emphasis, .strong, .strongEmphasis, .strikethrough, .inlineCode:
                    appendMarkerHiding(for: node)
                case .linkReferenceDefinition:
                    operations.append(DisplayOperation(storageRange: node.range, replacement: "", kind: nil))
                default:
                    break
                }
            }
        }

        private mutating func appendMarkdownImage(for node: MarkdownMarkupNode) {
            guard let request = node.markdownImageRequest(in: sourceText, markup: markupRoot) else {
                return
            }
            operations.append(DisplayOperation(
                storageRange: node.range,
                replacement: objectReplacementCharacter,
                kind: .atom(.markdownImage(request))
            ))
        }

        private mutating func appendImageEmbed(for node: MarkdownMarkupNode) {
            guard let contentRange = node.contentRange,
                  let reference = EmbeddedImageRequest(content: nsStorage.substring(with: contentRange)) else {
                return
            }
            operations.append(DisplayOperation(
                storageRange: node.range,
                replacement: objectReplacementCharacter,
                kind: .atom(.embeddedImage(reference))
            ))
        }

        private mutating func appendMarkerHiding(for node: MarkdownMarkupNode) {
            guard mode == .wysiwyg else { return }
            for markerRange in node.markerRanges {
                operations.append(DisplayOperation(storageRange: markerRange, replacement: "", kind: nil))
            }
        }

        private func isActiveSourceRevealBlock(_ node: MarkdownMarkupNode) -> Bool {
            guard mode == .wysiwyg,
                  let tokenIndex = node.tokenIndex else {
                return false
            }
            return activeTokenIndices.contains(tokenIndex)
                && node.isSourceRevealBlockWhenActive
        }

        private func isActiveSourceRevealInline(_ node: MarkdownMarkupNode) -> Bool {
            guard mode == .wysiwyg,
                  let tokenIndex = node.tokenIndex else {
                return false
            }
            return activeTokenIndices.contains(tokenIndex)
                && node.isSourceRevealInlineWhenActive
        }

    }

    public static func makeDisplayState(
        from storageText: String,
        mode: MarkdownEditingMode = .source,
        activeTokenIndices: Set<Int> = []
    ) -> MarkdownDisplayState {
        let document = MarkdownParsedDocument.parse(storageText)
        let expandedBlockIDs = Set(document.markup.descendants(includingSelf: true).compactMap { node -> MarkdownBlockID? in
            guard let tokenIndex = node.tokenIndex,
                  activeTokenIndices.contains(tokenIndex) else {
                return nil
            }
            return MarkdownBlockID(node.range)
        })
        let documentModel = MarkdownDocumentModel.build(
            from: storageText,
            markup: document.markup,
            expandedBlockIDs: expandedBlockIDs
        )
        let state = buildDisplayState(
            storageText: storageText,
            mode: mode,
            markup: document.markup,
            activeTokenIndices: activeTokenIndices,
            documentModel: documentModel
        )
        let metadata = wikiLinkMetadata(in: storageText, markup: document.markup, state: state)
        return MarkdownDisplayState(
            mode: mode,
            storage: state.storage,
            display: state.display,
            segments: state.segments,
            wikiLinkMetadata: metadata,
            activeTokenIndices: activeTokenIndices,
            documentModel: documentModel
        )
    }

    public static func makeStorageState(
        from editedDisplayText: String,
        previousState: MarkdownDisplayState
    ) -> MarkdownDisplayState {
        guard editedDisplayText != previousState.display else { return previousState }

        let oldDisplay = previousState.display as NSString
        let newDisplay = editedDisplayText as NSString
        let oldLength = oldDisplay.length
        let newLength = newDisplay.length

        var prefix = 0
        while prefix < oldLength,
              prefix < newLength,
              oldDisplay.character(at: prefix) == newDisplay.character(at: prefix) {
            prefix += 1
        }

        var suffix = 0
        while suffix < oldLength - prefix,
              suffix < newLength - prefix,
              oldDisplay.character(at: oldLength - suffix - 1) == newDisplay.character(at: newLength - suffix - 1) {
            suffix += 1
        }

        let displayEditRange = NSRange(location: prefix, length: oldLength - prefix - suffix)
        let replacementRange = NSRange(location: prefix, length: newLength - prefix - suffix)
        let displayReplacement = newDisplay.substring(with: replacementRange)
        let replacement = storageReplacement(
            forDisplayReplacement: displayReplacement,
            replacingDisplayRange: displayEditRange,
            previousState: previousState
        )
        let storageEditRange = previousState.storageRange(forDisplayRange: displayEditRange)
        let storage = previousState.storage as NSString
        let newStorage = storage.replacingCharacters(in: storageEditRange, with: replacement)
        return makeDisplayState(
            from: newStorage,
            mode: previousState.mode,
            activeTokenIndices: previousState.activeTokenIndices
        )
    }

    private static func storageReplacement(
        forDisplayReplacement displayReplacement: String,
        replacingDisplayRange displayRange: NSRange,
        previousState: MarkdownDisplayState
    ) -> String {
        guard displayRange.length == 1,
              let segment = previousState.segments.first(where: {
                  $0.displayRange.location == displayRange.location
                      && $0.displayRange.length == displayRange.length
              }) else {
            return displayReplacement
        }

        switch segment.kind {
        case .atom(.taskCheckbox):
            if displayReplacement == checkedTaskCharacter { return "[x]" }
            if displayReplacement == uncheckedTaskCharacter { return "[ ]" }
            return displayReplacement
        case .text, .atom:
            return displayReplacement
        }
    }

    private static func normalizedBulletMarkerText(
        for markerRange: NSRange,
        indentLevel: Int,
        in storage: NSString
    ) -> String {
        guard isValid(markerRange, in: storage) else { return "• " }
        let markerText = storage.substring(with: markerRange)
        let suffix = String(markerText.dropFirst())
        let markers = ["•", "◦", "▪"]
        let marker = markers[max(0, indentLevel) % markers.count]
        return suffix.isEmpty ? "\(marker) " : "\(marker)\(suffix)"
    }

    private static func buildDisplayState(
        storageText: String,
        mode: MarkdownEditingMode,
        markup: MarkdownMarkupNode,
        activeTokenIndices: Set<Int>,
        documentModel: MarkdownDocumentModel
    ) -> MarkdownDisplayState {
        let nsStorage = storageText as NSString
        let listMarkerReplacements = listMarkerDisplayReplacements(in: storageText, markup: markup)
        var collector = DisplayOperationCollector(
            mode: mode,
            sourceText: storageText,
            nsStorage: nsStorage,
            markupRoot: markup,
            listMarkerReplacements: listMarkerReplacements,
            activeTokenIndices: activeTokenIndices
        )
        collector.visit(markup)
        let operations = collector.operations

        return applyOperations(
            operations,
            to: storageText,
            mode: mode,
            activeTokenIndices: activeTokenIndices,
            documentModel: documentModel
        )
    }

    private struct ListDisplayState {
        enum Kind {
            case ordered
            case unordered
        }

        let kind: Kind
        var nextNumber: Int
    }

    private static func listMarkerDisplayReplacements(
        in storageText: String,
        markup: MarkdownMarkupNode
    ) -> [String: String] {
        let nsStorage = storageText as NSString
        let listItems = markup
            .descendants(includingSelf: true)
            .compactMap { node -> DisplayListItem? in
                guard case .listItem(_, let orderedNumber, let indentLevel, let checked) = node.kind,
                      checked == nil,
                      let markerRange = node.markerRanges.first else { return nil }
                return DisplayListItem(
                    range: node.range,
                    markerRange: markerRange,
                    orderedNumber: orderedNumber,
                    indentLevel: indentLevel
                )
            }
            .sorted { $0.range.location < $1.range.location }

        var replacements: [String: String] = [:]
        var statesByIndent: [Int: ListDisplayState] = [:]
        var previousRange: NSRange?

        for item in listItems {
            if let previousRange {
                let gapLocation = NSMaxRange(previousRange)
                let gapLength = item.range.location - gapLocation
                if gapLength > 0 {
                    let gapRange = NSRange(location: gapLocation, length: gapLength)
                    if !rangeContainsOnlyWhitespace(gapRange, in: nsStorage) {
                        statesByIndent.removeAll()
                    }
                }
            }

            statesByIndent = statesByIndent.filter { indent, _ in indent <= item.indentLevel }

            if let orderedNumber = item.orderedNumber {
                let number: Int
                if let state = statesByIndent[item.indentLevel], state.kind == .ordered {
                    number = state.nextNumber
                } else {
                    number = orderedNumber
                }
                replacements[rangeKey(item.markerRange)] = orderedMarkerText(
                    number: number,
                    markerRange: item.markerRange,
                    in: nsStorage
                )
                statesByIndent[item.indentLevel] = ListDisplayState(kind: .ordered, nextNumber: number + 1)
            } else {
                replacements[rangeKey(item.markerRange)] = normalizedBulletMarkerText(
                    for: item.markerRange,
                    indentLevel: item.indentLevel,
                    in: nsStorage
                )
                statesByIndent[item.indentLevel] = ListDisplayState(kind: .unordered, nextNumber: 1)
            }

            previousRange = item.range
        }

        return replacements
    }

    private struct DisplayListItem {
        let range: NSRange
        let markerRange: NSRange
        let orderedNumber: Int?
        let indentLevel: Int
    }

    private static func orderedMarkerText(number: Int, markerRange: NSRange, in storage: NSString) -> String {
        guard isValid(markerRange, in: storage) else { return "\(number). " }
        let markerText = storage.substring(with: markerRange) as NSString
        let numberRange = markerText.range(of: #"^\d+\."#, options: .regularExpression)
        guard numberRange.location != NSNotFound else { return "\(number). " }
        let suffixLocation = NSMaxRange(numberRange)
        let suffixLength = markerText.length - suffixLocation
        let suffix = suffixLength > 0
            ? markerText.substring(with: NSRange(location: suffixLocation, length: suffixLength))
            : " "
        return "\(number).\(suffix)"
    }

    private static func rangeContainsOnlyWhitespace(_ range: NSRange, in storage: NSString) -> Bool {
        guard isValid(range, in: storage) else { return false }
        return storage.substring(with: range)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    private static func rangeKey(_ range: NSRange) -> String {
        "\(range.location):\(range.length)"
    }

    private static func applyOperations(
        _ operations: [DisplayOperation],
        to storageText: String,
        mode: MarkdownEditingMode,
        activeTokenIndices: Set<Int> = [],
        documentModel: MarkdownDocumentModel
    ) -> MarkdownDisplayState {
        let nsStorage = storageText as NSString
        let storageLength = nsStorage.length
        let sorted = operations
            .filter { isValid($0.storageRange, in: nsStorage) }
            .sorted { lhs, rhs in
                if lhs.storageRange.location != rhs.storageRange.location {
                    return lhs.storageRange.location < rhs.storageRange.location
                }
                if lhs.storageRange.length == 0 || rhs.storageRange.length == 0 {
                    return lhs.storageRange.length < rhs.storageRange.length
                }
                if (lhs.replacement != nil) != (rhs.replacement != nil) {
                    return lhs.replacement != nil
                }
                return lhs.storageRange.length > rhs.storageRange.length
            }

        var display = ""
        var segments: [MarkdownDisplaySegment] = []
        var cursor = 0
        var displayLocation = 0

        func appendVisibleStorage(_ range: NSRange) {
            guard range.length > 0 else { return }
            for blockRange in blockAwareStorageRanges(intersecting: range, documentModel: documentModel) {
                guard blockRange.range.length > 0 else { continue }
                display.append(nsStorage.substring(with: blockRange.range))
                segments.append(MarkdownDisplaySegment(
                    displayRange: NSRange(location: displayLocation, length: blockRange.range.length),
                    storageRange: blockRange.range,
                    kind: .text,
                    blockID: blockRange.blockID
                ))
                displayLocation += blockRange.range.length
            }
        }

        for operation in sorted {
            if operation.storageRange.location < cursor { continue }
            if operation.storageRange.location > cursor {
                appendVisibleStorage(NSRange(
                    location: cursor,
                    length: operation.storageRange.location - cursor
                ))
            }

            if let replacement = operation.replacement, !replacement.isEmpty {
                let replacementLength = (replacement as NSString).length
                display.append(replacement)
                segments.append(MarkdownDisplaySegment(
                    displayRange: NSRange(location: displayLocation, length: replacementLength),
                    storageRange: operation.storageRange,
                    kind: operation.kind ?? .text,
                    blockID: blockID(
                        for: operation.storageRange,
                        documentModel: documentModel
                    )
                ))
                displayLocation += replacementLength
            }
            cursor = NSMaxRange(operation.storageRange)
        }

        if cursor < storageLength {
            appendVisibleStorage(NSRange(location: cursor, length: storageLength - cursor))
        }

        return MarkdownDisplayState(
            mode: mode,
            storage: storageText,
            display: display,
            segments: segments,
            activeTokenIndices: activeTokenIndices,
            documentModel: documentModel
        )
    }

    private static func blockAwareStorageRanges(
        intersecting range: NSRange,
        documentModel: MarkdownDocumentModel
    ) -> [(range: NSRange, blockID: MarkdownBlockID?)] {
        guard range.location != NSNotFound, range.length > 0 else { return [] }
        let lower = range.location
        let upper = NSMaxRange(range)
        var boundaries: Set<Int> = [lower, upper]
        for entry in documentModel.sourceMapping.entries {
            let sourceRange = entry.sourceRange.nsRange
            guard NSIntersectionRange(sourceRange, range).length > 0 else { continue }
            boundaries.insert(max(lower, sourceRange.location))
            boundaries.insert(min(upper, NSMaxRange(sourceRange)))
        }
        let sorted = boundaries.sorted()
        var result: [(range: NSRange, blockID: MarkdownBlockID?)] = []
        for index in sorted.indices.dropLast() {
            let start = sorted[index]
            let end = sorted[sorted.index(after: index)]
            guard end > start else { continue }
            let piece = NSRange(location: start, length: end - start)
            result.append((
                range: piece,
                blockID: blockID(for: piece, documentModel: documentModel)
            ))
        }
        return result
    }

    private static func blockID(
        for storageRange: NSRange,
        documentModel: MarkdownDocumentModel
    ) -> MarkdownBlockID? {
        guard storageRange.location != NSNotFound else { return nil }
        if storageRange.length == 0 {
            return documentModel.block(containingStorageLocation: storageRange.location)?.id
        }
        let location = storageRange.location
        if let block = documentModel.block(containingStorageLocation: location) {
            return block.id
        }
        let endLocation = max(storageRange.location, NSMaxRange(storageRange) - 1)
        return documentModel.block(containingStorageLocation: endLocation)?.id
    }

    private static func tableDisplayOperations(
        for table: MarkdownMarkupNode,
        in nsStorage: NSString
    ) -> [DisplayOperation] {
        var operations: [DisplayOperation] = []
        if let delimiterRange = table.markerRanges.first {
            let delimiterLineRange = nsStorage.lineRange(for: delimiterRange)
            operations.append(DisplayOperation(storageRange: delimiterLineRange, replacement: "", kind: nil))
        }

        let rows = table.descendants()
            .filter {
                if case .tableRow = $0.kind { return true }
                return false
            }
            .sorted { $0.range.location < $1.range.location }
        for row in rows {
            operations.append(contentsOf: tableRowDisplayOperations(for: row))
        }

        return operations
    }

    private static func tableDisplayOperations(
        for structure: MarkdownTableStructure,
        in nsStorage: NSString
    ) -> [DisplayOperation] {
        var operations: [DisplayOperation] = []
        let delimiterLineRange = nsStorage.lineRange(for: structure.delimiterRange)
        operations.append(DisplayOperation(storageRange: delimiterLineRange, replacement: "", kind: nil))

        for row in structure.rows {
            operations.append(contentsOf: tableRowDisplayOperations(for: row))
        }

        return operations
    }

    private static func tableRowDisplayOperations(for row: MarkdownTableRow) -> [DisplayOperation] {
        var operations: [DisplayOperation] = []
        var cursor = row.range.location

        for cell in row.cells {
            let gapRange = NSRange(location: cursor, length: max(0, cell.contentRange.location - cursor))
            if gapRange.length > 0 {
                operations.append(DisplayOperation(
                    storageRange: gapRange,
                    replacement: "\t",
                    kind: nil
                ))
            }
            if cell.contentRange.length == 0 {
                operations.append(DisplayOperation(
                    storageRange: cell.contentRange,
                    replacement: emptyTableCellPlaceholder,
                    kind: .text
                ))
            }
            cursor = NSMaxRange(cell.contentRange)
        }

        let tailRange = NSRange(location: cursor, length: max(0, NSMaxRange(row.range) - cursor))
        if tailRange.length > 0 {
            operations.append(DisplayOperation(storageRange: tailRange, replacement: "", kind: nil))
        }

        return operations
    }

    private static func tableRowDisplayOperations(for row: MarkdownMarkupNode) -> [DisplayOperation] {
        var operations: [DisplayOperation] = []
        var cursor = row.range.location
        let cells = row.children
            .filter {
                if case .tableCell = $0.kind { return true }
                return false
            }
            .sorted { $0.range.location < $1.range.location }

        for cell in cells {
            guard let contentRange = cell.contentRange else { continue }
            let gapRange = NSRange(location: cursor, length: max(0, contentRange.location - cursor))
            if gapRange.length > 0 {
                operations.append(DisplayOperation(
                    storageRange: gapRange,
                    replacement: "\t",
                    kind: nil
                ))
            }
            if contentRange.length == 0 {
                operations.append(DisplayOperation(
                    storageRange: contentRange,
                    replacement: emptyTableCellPlaceholder,
                    kind: .text
                ))
            }
            cursor = NSMaxRange(contentRange)
        }

        let tailRange = NSRange(location: cursor, length: max(0, NSMaxRange(row.range) - cursor))
        if tailRange.length > 0 {
            operations.append(DisplayOperation(storageRange: tailRange, replacement: "", kind: nil))
        }

        return operations
    }

    private static func hiddenRangesAroundContent(for node: MarkdownMarkupNode) -> [DisplayOperation] {
        guard let contentRange = node.contentRange else { return [] }
        return hiddenRangesAroundContent(range: node.range, contentRange: contentRange)
    }

    private static func hiddenRangesAroundContent(range: NSRange, contentRange: NSRange) -> [DisplayOperation] {
        let beforeLength = contentRange.location - range.location
        let afterStart = NSMaxRange(contentRange)
        let afterLength = NSMaxRange(range) - afterStart
        var operations: [DisplayOperation] = []
        if beforeLength > 0 {
            operations.append(DisplayOperation(
                storageRange: NSRange(location: range.location, length: beforeLength),
                replacement: "",
                kind: nil
            ))
        }
        if afterLength > 0 {
            operations.append(DisplayOperation(
                storageRange: NSRange(location: afterStart, length: afterLength),
                replacement: "",
                kind: nil
            ))
        }
        return operations
    }

    private static func wikiLinkIdentifierTailRange(for node: MarkdownMarkupNode) -> NSRange? {
        guard node.kind == .wikiLink,
              let contentRange = node.contentRange,
              let closingMarker = node.markerRanges.last else { return nil }
        let tailStart = NSMaxRange(contentRange)
        guard tailStart < closingMarker.location else { return nil }
        return NSRange(location: tailStart, length: closingMarker.location - tailStart)
    }

    private static func wikiLinkMetadata(
        in storageText: String,
        markup: MarkdownMarkupNode,
        state: MarkdownDisplayState
    ) -> [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] {
        let nsStorage = storageText as NSString
        var metadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:]

        for node in markup.descendants(includingSelf: true) where node.kind == .wikiLink {
            guard let displayRange = state.mergedDisplayRange(intersectingStorageRange: node.range) else {
                continue
            }
            var id: String?
            if let idTail = wikiLinkIdentifierTailRange(for: node), idTail.length > 1 {
                let raw = nsStorage.substring(with: idTail)
                if raw.hasPrefix("|") {
                    id = String(raw.dropFirst())
                }
            }
            metadata[WikiLinkService.RangeKey(displayRange)] = WikiLinkService.LinkMetadata(
                id: id,
                storageRange: node.range
            )
        }

        return metadata
    }

    private static func isValid(_ range: NSRange, in text: NSString) -> Bool {
        range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= text.length
    }
}
