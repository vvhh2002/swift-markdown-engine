//
//  TableSelection.swift
//  MarkdownEngineUIKit
//
//  UIKit-facing table toolbar overlay model.
//

#if canImport(UIKit)
import CoreGraphics
import MarkdownEngineCore

/// Position and editing state for the table containing the current selection.
public struct TableSelection: Identifiable, Sendable, Equatable {
    public let id: Int
    public let rect: CGRect
    public let context: MarkdownTableEditContext

    public var columnCount: Int { context.columnCount }
    public var bodyRowCount: Int { context.bodyRowCount }
    public var selectedColumnIndex: Int { context.selectedColumnIndex }
    public var currentColumnAlignment: MarkdownTableAlignment { context.currentColumnAlignment }
    public var availability: MarkdownTableEditAvailability { context.availability }

    public init(id: Int, rect: CGRect, context: MarkdownTableEditContext) {
        self.id = id
        self.rect = rect
        self.context = context
    }
}
#endif
