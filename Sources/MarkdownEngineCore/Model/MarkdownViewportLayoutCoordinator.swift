//
//  MarkdownViewportLayoutCoordinator.swift
//  MarkdownEngineCore
//
//  Platform-neutral viewport math shared by native adapters.
//

import CoreGraphics
import Foundation

public struct MarkdownViewportLayoutSnapshot: Sendable, Equatable {
    public var bounds: CGRect
    public var contentSize: CGSize
    public var contentOffset: CGPoint
    public var adjustedContentInset: MarkdownViewportInsets
    public var managedCaretBottomInset: CGFloat
    public var managedKeyboardBottomInset: CGFloat
    public var lineHeight: CGFloat

    public init(
        bounds: CGRect,
        contentSize: CGSize,
        contentOffset: CGPoint,
        adjustedContentInset: MarkdownViewportInsets,
        managedCaretBottomInset: CGFloat,
        managedKeyboardBottomInset: CGFloat,
        lineHeight: CGFloat
    ) {
        self.bounds = bounds
        self.contentSize = contentSize
        self.contentOffset = contentOffset
        self.adjustedContentInset = adjustedContentInset
        self.managedCaretBottomInset = managedCaretBottomInset
        self.managedKeyboardBottomInset = managedKeyboardBottomInset
        self.lineHeight = lineHeight
    }
}

public struct MarkdownViewportInsets: Sendable, Equatable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public static let zero = MarkdownViewportInsets(top: 0, left: 0, bottom: 0, right: 0)
}

public struct MarkdownViewportInfo: Sendable, Equatable {
    public var adjustedTopInset: CGFloat
    public var visibleTopY: CGFloat
    public var visibleHeight: CGFloat
    public var minContentOffsetY: CGFloat
    public var maxContentOffsetY: CGFloat

    public init(
        adjustedTopInset: CGFloat,
        visibleTopY: CGFloat,
        visibleHeight: CGFloat,
        minContentOffsetY: CGFloat,
        maxContentOffsetY: CGFloat
    ) {
        self.adjustedTopInset = adjustedTopInset
        self.visibleTopY = visibleTopY
        self.visibleHeight = visibleHeight
        self.minContentOffsetY = minContentOffsetY
        self.maxContentOffsetY = maxContentOffsetY
    }
}

public enum MarkdownViewportLayoutCoordinator {
    public static func caretVisibleViewport(
        from snapshot: MarkdownViewportLayoutSnapshot
    ) -> MarkdownViewportInfo {
        let adjustedTopInset = snapshot.adjustedContentInset.top
        let obstructingBottomInset = max(
            0,
            snapshot.adjustedContentInset.bottom - snapshot.managedCaretBottomInset
        )
        let visibleHeight = max(
            snapshot.lineHeight,
            snapshot.bounds.height - adjustedTopInset - obstructingBottomInset
        )
        let minContentOffsetY = -adjustedTopInset
        let maxContentOffsetY = max(
            minContentOffsetY,
            snapshot.contentSize.height + snapshot.adjustedContentInset.bottom - snapshot.bounds.height
        )
        return MarkdownViewportInfo(
            adjustedTopInset: adjustedTopInset,
            visibleTopY: snapshot.contentOffset.y + adjustedTopInset,
            visibleHeight: visibleHeight,
            minContentOffsetY: minContentOffsetY,
            maxContentOffsetY: maxContentOffsetY
        )
    }

    public static func viewRect(
        forContentRect rect: CGRect,
        contentToViewOffset: CGPoint
    ) -> CGRect {
        rect.offsetBy(dx: contentToViewOffset.x, dy: contentToViewOffset.y)
    }

    public static func contentToViewOffset(
        contentOffset: CGPoint,
        contentOrigin: CGPoint = .zero
    ) -> CGPoint {
        CGPoint(
            x: contentOrigin.x - contentOffset.x,
            y: contentOrigin.y - contentOffset.y
        )
    }
}
