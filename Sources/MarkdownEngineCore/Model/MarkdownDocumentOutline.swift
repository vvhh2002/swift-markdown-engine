//
//  MarkdownDocumentOutline.swift
//  MarkdownEngineCore
//
//  Platform-neutral heading outline and internal anchor resolution.
//

import Foundation

public enum MarkdownHeadingSlugger {
    public static func slug(for title: String) -> String {
        let lowercased = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        var scalars: [Unicode.Scalar] = []
        var pendingSeparator = false

        for scalar in lowercased.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if pendingSeparator, !scalars.isEmpty {
                    scalars.append("-")
                }
                scalars.append(scalar)
                pendingSeparator = false
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar)
                || scalar.value == 45
                || scalar.value == 95 {
                pendingSeparator = true
            }
        }

        let slug = String(String.UnicodeScalarView(scalars))
        return slug.isEmpty ? "section" : slug
    }
}

public struct MarkdownOutlineItem: Sendable, Equatable {
    public let blockID: MarkdownBlockID
    public let stableID: MarkdownDocumentNodeID
    public let level: Int
    public let title: String
    public let slug: String
    public let storageRange: NSRange
    public let sourceRange: MarkdownSourceRange
    public let contentRange: NSRange
    public let displayRange: NSRange?

    public init(
        blockID: MarkdownBlockID,
        stableID: MarkdownDocumentNodeID,
        level: Int,
        title: String,
        slug: String,
        storageRange: NSRange,
        sourceRange: MarkdownSourceRange,
        contentRange: NSRange,
        displayRange: NSRange? = nil
    ) {
        self.blockID = blockID
        self.stableID = stableID
        self.level = level
        self.title = title
        self.slug = slug
        self.storageRange = storageRange
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.displayRange = displayRange
    }
}

public struct MarkdownTOCMarker: Sendable, Equatable {
    public let blockID: MarkdownBlockID
    public let stableID: MarkdownDocumentNodeID
    public let storageRange: NSRange
    public let sourceRange: MarkdownSourceRange
    public let displayRange: NSRange?

    public init(
        blockID: MarkdownBlockID,
        stableID: MarkdownDocumentNodeID,
        storageRange: NSRange,
        sourceRange: MarkdownSourceRange,
        displayRange: NSRange? = nil
    ) {
        self.blockID = blockID
        self.stableID = stableID
        self.storageRange = storageRange
        self.sourceRange = sourceRange
        self.displayRange = displayRange
    }
}

public struct MarkdownDocumentOutline: Sendable, Equatable {
    public let items: [MarkdownOutlineItem]
    public let tocMarkers: [MarkdownTOCMarker]

    public init(
        items: [MarkdownOutlineItem] = [],
        tocMarkers: [MarkdownTOCMarker] = []
    ) {
        self.items = items
        self.tocMarkers = tocMarkers
    }

    public init(
        model: MarkdownDocumentModel,
        displayState: MarkdownDisplayState? = nil
    ) {
        var slugCounts: [String: Int] = [:]
        var items: [MarkdownOutlineItem] = []
        var tocMarkers: [MarkdownTOCMarker] = []
        let nsDisplay = displayState.map { $0.display as NSString }

        for block in model.flattenedBlocks.sorted(by: { $0.range.location < $1.range.location }) {
            switch block.kind {
            case .heading(let level):
                guard let contentRange = block.contentRange,
                      Self.isValid(contentRange, in: model.source) else {
                    continue
                }
                let displayRange = displayState.map { $0.displayRange(forStorageRange: contentRange) }
                let title = Self.headingTitle(
                    for: block,
                    source: model.source,
                    displayRange: displayRange,
                    displayText: nsDisplay
                )
                let baseSlug = MarkdownHeadingSlugger.slug(for: title)
                let occurrence = slugCounts[baseSlug, default: 0]
                slugCounts[baseSlug] = occurrence + 1
                let slug = occurrence == 0 ? baseSlug : "\(baseSlug)-\(occurrence)"
                items.append(MarkdownOutlineItem(
                    blockID: block.id,
                    stableID: block.stableID,
                    level: level,
                    title: title,
                    slug: slug,
                    storageRange: block.range,
                    sourceRange: block.sourceRange,
                    contentRange: contentRange,
                    displayRange: displayRange
                ))
            case .tocMarker:
                tocMarkers.append(MarkdownTOCMarker(
                    blockID: block.id,
                    stableID: block.stableID,
                    storageRange: block.range,
                    sourceRange: block.sourceRange,
                    displayRange: displayState.flatMap { Self.displayRange(forBlock: block.id, in: $0) }
                ))
            default:
                continue
            }
        }

        self.items = items
        self.tocMarkers = tocMarkers
    }

    public func item(forSlug slug: String) -> MarkdownOutlineItem? {
        let normalized = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.first { $0.slug == normalized }
    }

    public func item(forInternalLinkDestination destination: String) -> MarkdownOutlineItem? {
        guard let fragment = Self.internalFragment(from: destination) else { return nil }
        if let direct = item(forSlug: fragment.lowercased()) {
            return direct
        }
        return item(forSlug: MarkdownHeadingSlugger.slug(for: fragment))
    }

    public func item(forInternalURL url: URL) -> MarkdownOutlineItem? {
        if let destination = MarkdownInternalLinkTarget.destination(from: url) {
            return item(forInternalLinkDestination: destination)
        }
        guard let fragment = url.fragment else { return nil }
        return item(forInternalLinkDestination: "#\(fragment)")
    }

    private static func headingTitle(
        for block: BlockNode,
        source: String,
        displayRange: NSRange?,
        displayText: NSString?
    ) -> String {
        if let displayRange,
           let displayText,
           isValid(displayRange, in: displayText) {
            let title = displayText.substring(with: displayRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                return title
            }
        }

        return sourceHeadingTitle(for: block, source: source)
    }

    private static func displayRange(
        forBlock blockID: MarkdownBlockID,
        in displayState: MarkdownDisplayState
    ) -> NSRange? {
        let directRanges = displayState.displaySegments(forBlockID: blockID).map(\.displayRange)
        if let merged = mergedRange(directRanges) {
            return merged
        }
        guard let storageRange = displayState.storageRange(forBlockID: blockID) else { return nil }
        return displayState.mergedDisplayRange(intersectingStorageRange: storageRange)
    }

    private static func mergedRange(_ ranges: [NSRange]) -> NSRange? {
        guard let first = ranges.first else { return nil }
        var lower = first.location
        var upper = NSMaxRange(first)
        for range in ranges.dropFirst() {
            lower = min(lower, range.location)
            upper = max(upper, NSMaxRange(range))
        }
        return NSRange(location: lower, length: upper - lower)
    }

    private static func sourceHeadingTitle(for block: BlockNode, source: String) -> String {
        guard let contentRange = block.contentRange,
              isValid(contentRange, in: source) else {
            return ""
        }

        let nsText = source as NSString
        let hiddenRanges = mergedHiddenRanges(
            in: block,
            boundedBy: contentRange
        )
        var cursor = contentRange.location
        var fragments: [String] = []

        for hiddenRange in hiddenRanges {
            if hiddenRange.location > cursor {
                fragments.append(nsText.substring(with: NSRange(
                    location: cursor,
                    length: hiddenRange.location - cursor
                )))
            }
            cursor = max(cursor, NSMaxRange(hiddenRange))
        }

        if cursor < NSMaxRange(contentRange) {
            fragments.append(nsText.substring(with: NSRange(
                location: cursor,
                length: NSMaxRange(contentRange) - cursor
            )))
        }

        return fragments.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func mergedHiddenRanges(
        in block: BlockNode,
        boundedBy contentRange: NSRange
    ) -> [NSRange] {
        let rangesToHide = block.inlineTree
            .flattened()
            .flatMap { hiddenRanges(for: $0, boundedBy: contentRange) }
            .filter { $0.length > 0 }
            .sorted {
                if $0.location == $1.location {
                    return $0.length < $1.length
                }
                return $0.location < $1.location
            }
        guard let first = rangesToHide.first else { return [] }

        var merged = [first]
        for range in rangesToHide.dropFirst() {
            let last = merged.removeLast()
            if range.location <= NSMaxRange(last) {
                let upper = max(NSMaxRange(last), NSMaxRange(range))
                merged.append(NSRange(location: last.location, length: upper - last.location))
            } else {
                merged.append(last)
                merged.append(range)
            }
        }
        return merged
    }

    private static func hiddenRanges(
        for inline: InlineNode,
        boundedBy contentRange: NSRange
    ) -> [NSRange] {
        let fullRange = NSIntersectionRange(inline.range, contentRange)
        guard fullRange.length > 0 else { return [] }

        if let inlineContentRange = inline.contentRange {
            let visibleRange = NSIntersectionRange(inlineContentRange, contentRange)
            guard visibleRange.length > 0 else {
                return inline.markerRanges.compactMap { boundedIntersection($0, contentRange) }
            }

            var ranges: [NSRange] = []
            if visibleRange.location > fullRange.location {
                ranges.append(NSRange(
                    location: fullRange.location,
                    length: visibleRange.location - fullRange.location
                ))
            }
            if NSMaxRange(visibleRange) < NSMaxRange(fullRange) {
                ranges.append(NSRange(
                    location: NSMaxRange(visibleRange),
                    length: NSMaxRange(fullRange) - NSMaxRange(visibleRange)
                ))
            }
            return ranges
        }

        return inline.markerRanges.compactMap { boundedIntersection($0, contentRange) }
    }

    private static func boundedIntersection(_ range: NSRange, _ bounds: NSRange) -> NSRange? {
        let intersection = NSIntersectionRange(range, bounds)
        return intersection.length > 0 ? intersection : nil
    }

    private static func internalFragment(from destination: String) -> String? {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hashIndex = trimmed.firstIndex(of: "#") else { return nil }
        let fragmentStart = trimmed.index(after: hashIndex)
        guard fragmentStart < trimmed.endIndex else { return nil }
        let rawFragment = String(trimmed[fragmentStart...])
        let decoded = rawFragment.removingPercentEncoding ?? rawFragment
        let fragment = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return fragment.isEmpty ? nil : fragment
    }

    private static func isValid(_ range: NSRange, in text: String) -> Bool {
        isValid(range, in: text as NSString)
    }

    private static func isValid(_ range: NSRange, in text: NSString) -> Bool {
        range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= text.length
    }
}
