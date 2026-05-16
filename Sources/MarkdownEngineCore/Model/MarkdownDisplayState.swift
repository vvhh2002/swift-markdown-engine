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

    public init(displayRange: NSRange, storageRange: NSRange, kind: MarkdownDisplaySegmentKind) {
        self.displayRange = displayRange
        self.storageRange = storageRange
        self.kind = kind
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

    public init(
        mode: MarkdownEditingMode,
        storage: String,
        display: String,
        segments: [MarkdownDisplaySegment],
        wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:]
    ) {
        self.mode = mode
        self.storage = storage
        self.display = display
        self.segments = segments
        self.wikiLinkMetadata = wikiLinkMetadata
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

    public static func makeDisplayState(
        from storageText: String,
        mode: MarkdownEditingMode = .source
    ) -> MarkdownDisplayState {
        let tokens = MarkdownTokenizer.parseTokens(in: storageText)
        let state = buildDisplayState(storageText: storageText, mode: mode, tokens: tokens)
        let metadata = wikiLinkMetadata(in: storageText, tokens: tokens, state: state)
        return MarkdownDisplayState(
            mode: mode,
            storage: state.storage,
            display: state.display,
            segments: state.segments,
            wikiLinkMetadata: metadata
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
        return makeDisplayState(from: newStorage, mode: previousState.mode)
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
        tokens: [MarkdownToken]
    ) -> MarkdownDisplayState {
        let nsStorage = storageText as NSString
        let codeTokens = tokens.filter { $0.kind.suppressesInlineParsing }
        let listMarkerReplacements = listMarkerDisplayReplacements(in: storageText, tokens: tokens)
        var operations: [DisplayOperation] = []

        for token in tokens {
            guard isValid(token.range, in: nsStorage) else { continue }

            switch mode {
            case .source:
                if token.kind == .wikiLink, let idTail = wikiLinkIdentifierTailRange(for: token) {
                    operations.append(DisplayOperation(storageRange: idTail, replacement: "", kind: nil))
                }

            case .wysiwyg:
                switch token.kind {
                case .image:
                    if !MarkdownDetection.isInsideCodeBlock(range: token.range, codeTokens: codeTokens),
                       let request = MarkdownTokenizer.markdownImageRequest(from: token, in: storageText, tokens: tokens) {
                        operations.append(DisplayOperation(
                            storageRange: token.range,
                            replacement: objectReplacementCharacter,
                            kind: .atom(.markdownImage(request))
                        ))
                    }
                case .imageEmbed:
                    if let reference = EmbeddedImageRequest(content: nsStorage.substring(with: token.contentRange)) {
                        operations.append(DisplayOperation(
                            storageRange: token.range,
                            replacement: objectReplacementCharacter,
                            kind: .atom(.embeddedImage(reference))
                        ))
                    }
                case .mermaidBlock:
                    if let request = MarkdownTokenizer.mermaidDiagramRequest(from: token, in: storageText) {
                        operations.append(DisplayOperation(
                            storageRange: token.range,
                            replacement: objectReplacementCharacter,
                            kind: .atom(.mermaidDiagram(request))
                        ))
                    }
                case .blockLatex:
                    operations.append(DisplayOperation(
                        storageRange: token.range,
                        replacement: objectReplacementCharacter,
                        kind: .atom(.latexBlock)
                    ))
                case .inlineLatex:
                    operations.append(DisplayOperation(
                        storageRange: token.range,
                        replacement: objectReplacementCharacter,
                        kind: .atom(.latexInline)
                    ))
                case .horizontalRule:
                    operations.append(DisplayOperation(
                        storageRange: token.range,
                        replacement: objectReplacementCharacter,
                        kind: .atom(.horizontalRule)
                    ))
                case .link:
                    operations.append(contentsOf: hiddenRangesAroundContent(for: token))
                case .wikiLink:
                    operations.append(contentsOf: hiddenRangesAroundContent(for: token))
                case .heading, .bold, .boldItalic, .strikethrough, .italic, .codeBlock, .blockQuote, .inlineCode:
                    operations.append(contentsOf: token.markerRanges.map {
                        DisplayOperation(storageRange: $0, replacement: "", kind: nil)
                    })
                case .table:
                    if let structure = MarkdownTokenizer.tableStructure(from: token, in: storageText) {
                        operations.append(contentsOf: tableDisplayOperations(for: structure, in: nsStorage))
                    }
                case .footnoteReference:
                    operations.append(contentsOf: hiddenRangesAroundContent(for: token))
                case .linkReferenceDefinition:
                    operations.append(DisplayOperation(storageRange: token.range, replacement: "", kind: nil))
                case .listItem:
                    if let item = MarkdownTokenizer.listItem(from: token, in: storageText),
                       let replacement = listMarkerReplacements[rangeKey(item.markerRange)] {
                        operations.append(DisplayOperation(
                            storageRange: item.markerRange,
                            replacement: replacement,
                            kind: nil
                        ))
                    }
                case .taskListItem, .footnoteDefinition:
                    break
                }
            }
        }

        if mode == .wysiwyg {
            for token in tokens where token.kind == .taskListItem {
                guard let item = MarkdownTokenizer.taskListItem(from: token, in: storageText) else { continue }
                operations.append(DisplayOperation(
                    storageRange: item.checkboxRange,
                    replacement: item.checked ? checkedTaskCharacter : uncheckedTaskCharacter,
                    kind: .atom(.taskCheckbox(checked: item.checked))
                ))
            }
        }

        return applyOperations(operations, to: storageText, mode: mode)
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
        tokens: [MarkdownToken]
    ) -> [String: String] {
        let nsStorage = storageText as NSString
        let listItems = tokens
            .compactMap { token -> MarkdownListItem? in
                guard token.kind == .listItem else { return nil }
                return MarkdownTokenizer.listItem(from: token, in: storageText)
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
        mode: MarkdownEditingMode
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
            display.append(nsStorage.substring(with: range))
            segments.append(MarkdownDisplaySegment(
                displayRange: NSRange(location: displayLocation, length: range.length),
                storageRange: range,
                kind: .text
            ))
            displayLocation += range.length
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
                    kind: operation.kind ?? .text
                ))
                displayLocation += replacementLength
            }
            cursor = NSMaxRange(operation.storageRange)
        }

        if cursor < storageLength {
            appendVisibleStorage(NSRange(location: cursor, length: storageLength - cursor))
        }

        return MarkdownDisplayState(mode: mode, storage: storageText, display: display, segments: segments)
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

        for (index, cell) in row.cells.enumerated() {
            let gapRange = NSRange(location: cursor, length: max(0, cell.contentRange.location - cursor))
            if gapRange.length > 0 {
                operations.append(DisplayOperation(
                    storageRange: gapRange,
                    replacement: index == 0 ? "" : "\t",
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

    private static func hiddenRangesAroundContent(for token: MarkdownToken) -> [DisplayOperation] {
        let beforeLength = token.contentRange.location - token.range.location
        let afterStart = NSMaxRange(token.contentRange)
        let afterLength = NSMaxRange(token.range) - afterStart
        var operations: [DisplayOperation] = []
        if beforeLength > 0 {
            operations.append(DisplayOperation(
                storageRange: NSRange(location: token.range.location, length: beforeLength),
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

    private static func wikiLinkIdentifierTailRange(for token: MarkdownToken) -> NSRange? {
        guard token.kind == .wikiLink,
              let closingMarker = token.markerRanges.last else { return nil }
        let tailStart = NSMaxRange(token.contentRange)
        guard tailStart < closingMarker.location else { return nil }
        return NSRange(location: tailStart, length: closingMarker.location - tailStart)
    }

    private static func wikiLinkMetadata(
        in storageText: String,
        tokens: [MarkdownToken],
        state: MarkdownDisplayState
    ) -> [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] {
        let nsStorage = storageText as NSString
        var metadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:]

        for token in tokens where token.kind == .wikiLink {
            guard let displayRange = state.mergedDisplayRange(intersectingStorageRange: token.range) else {
                continue
            }
            var id: String?
            if let idTail = wikiLinkIdentifierTailRange(for: token), idTail.length > 1 {
                let raw = nsStorage.substring(with: idTail)
                if raw.hasPrefix("|") {
                    id = String(raw.dropFirst())
                }
            }
            metadata[WikiLinkService.RangeKey(displayRange)] = WikiLinkService.LinkMetadata(
                id: id,
                storageRange: token.range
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
