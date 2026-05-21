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

    public init(
        items: [MarkdownOutlineItem],
        marker: MarkdownTOCMarker
    ) {
        self.items = items
        self.marker = marker
    }
}
