//
//  MarkdownTextSelectionNavigator.swift
//  MarkdownEngineCore
//
//  Shared selection movement decisions for native adapter key handling.
//

import CoreGraphics
import Foundation

public enum MarkdownSelectionNavigationDirection: Sendable, Equatable {
    case up
    case down

    public var verticalSign: CGFloat {
        switch self {
        case .up:
            return -1
        case .down:
            return 1
        }
    }
}

public struct MarkdownSelectionNavigationResult: Sendable, Equatable {
    public var selection: NSRange
    public var targetPoint: CGPoint
    public var caretRect: CGRect

    public init(selection: NSRange, targetPoint: CGPoint, caretRect: CGRect) {
        self.selection = selection
        self.targetPoint = targetPoint
        self.caretRect = caretRect
    }
}

public enum MarkdownTextSelectionNavigator {
    public static func verticalMovement(
        from selection: NSRange,
        direction: MarkdownSelectionNavigationDirection,
        lineAdvance: CGFloat,
        documentLength: Int,
        layoutBridge: MarkdownTextLayoutBridge
    ) -> MarkdownSelectionNavigationResult? {
        guard selection.location != NSNotFound,
              selection.length == 0,
              documentLength >= 0,
              let caretRect = layoutBridge.caretRect(for: selection),
              caretRect.origin.x.isFinite,
              caretRect.origin.y.isFinite,
              caretRect.width.isFinite,
              caretRect.height.isFinite else {
            return nil
        }

        let effectiveLineAdvance = max(1, lineAdvance)
        let targetPoint = CGPoint(
            x: caretRect.midX,
            y: caretRect.midY + (direction.verticalSign * effectiveLineAdvance)
        )
        guard let targetLocation = layoutBridge.characterIndex(at: targetPoint) else {
            return nil
        }
        let location = min(max(0, targetLocation), documentLength)
        return MarkdownSelectionNavigationResult(
            selection: NSRange(location: location, length: 0),
            targetPoint: targetPoint,
            caretRect: caretRect
        )
    }
}

