//
//  MarkdownTOCRequest.swift
//  MarkdownEngineCore
//
//  Platform-neutral table-of-contents placeholder data.
//

import Foundation

public struct MarkdownTOCRequest: Sendable, Equatable {
    public static let placeholderText = "Table of Contents"

    public let items: [MarkdownOutlineItem]
    public let marker: MarkdownTOCMarker
    public let identity: String
    public let fingerprint: String

    public init(
        items: [MarkdownOutlineItem],
        marker: MarkdownTOCMarker,
        identity: String? = nil,
        fingerprint: String? = nil
    ) {
        self.items = items
        self.marker = marker
        self.identity = identity ?? Self.identity(for: marker)
        self.fingerprint = fingerprint ?? Self.fingerprint(for: items)
    }

    public var displayText: String {
        Self.displayText(for: items)
    }

    public static func displayText(for items: [MarkdownOutlineItem]) -> String {
        guard !items.isEmpty else { return placeholderText }
        return items.map { item in
            let indent = String(repeating: "  ", count: max(0, item.level - 1))
            return "\(indent)\(item.title)"
        }.joined(separator: "\n")
    }

    public static func identity(for marker: MarkdownTOCMarker) -> String {
        "\(marker.stableID.rawValue):\(marker.storageRange.location):\(marker.storageRange.length)"
    }

    public static func fingerprint(for items: [MarkdownOutlineItem]) -> String {
        items.map { "\($0.level)|\($0.slug)|\($0.title)" }.joined(separator: "\n")
    }
}
