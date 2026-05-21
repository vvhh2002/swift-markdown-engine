//
//  MarkdownTextKit2Geometry.swift
//  MarkdownEngineTextKit2Support
//
//  Reusable TextKit 2 geometry helpers for AppKit/UIKit adapters.
//

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

import CoreGraphics
import Foundation
import MarkdownEngineCore

public struct MarkdownTextKit2Geometry {
    public var textLayoutManager: NSTextLayoutManager
    public var documentLength: () -> Int

    public init(
        textLayoutManager: NSTextLayoutManager,
        documentLength: @escaping () -> Int
    ) {
        self.textLayoutManager = textLayoutManager
        self.documentLength = documentLength
    }

    public var textContentStorage: NSTextContentStorage? {
        textLayoutManager.textContentManager as? NSTextContentStorage
    }

    public func ensureLayout(for characterRange: NSRange) {
        guard let textContentStorage else {
            textLayoutManager.textViewportLayoutController.layoutViewport()
            return
        }
        guard let textRange = textRange(for: characterRange, in: textContentStorage) else {
            textLayoutManager.textViewportLayoutController.layoutViewport()
            return
        }
        textLayoutManager.ensureLayout(for: textRange)
    }

    public func visibleCharacterRange(in viewport: CGRect) -> NSRange? {
        guard let textContentStorage,
              viewport.width > 0,
              viewport.height > 0 else {
            return nil
        }
        let documentLength = documentLength()
        guard documentLength > 0 else {
            return nil
        }
        let viewportController = textLayoutManager.textViewportLayoutController
        viewportController.layoutViewport()
        if let viewportRange = viewportController.viewportRange,
           let range = NSRange(markdownTextRange: viewportRange, in: textContentStorage),
           range.location > 0 || range.length < documentLength {
            let upper = min(documentLength, NSMaxRange(range))
            let lower = min(max(0, range.location), upper)
            return NSRange(location: lower, length: max(0, upper - lower))
        }

        var lowerBound: Int?
        var upperBound: Int?
        textLayoutManager.markdownEnumerateTextLayoutFragments(
            in: textContentStorage.documentRange,
            options: [.ensuresLayout]
        ) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.maxY < viewport.minY {
                return true
            }
            if lowerBound != nil, frame.minY > viewport.maxY {
                return false
            }
            guard frame.intersects(viewport),
                  let fragmentRange = NSRange(markdownTextRange: fragment.rangeInElement, in: textContentStorage) else {
                return true
            }
            lowerBound = min(lowerBound ?? fragmentRange.location, fragmentRange.location)
            upperBound = max(upperBound ?? NSMaxRange(fragmentRange), NSMaxRange(fragmentRange))
            return true
        }

        guard let lowerBound,
              let upperBound,
              upperBound >= lowerBound else {
            return nil
        }
        let upper = min(documentLength, upperBound)
        return NSRange(location: lowerBound, length: max(0, upper - lowerBound))
    }

    public func contentRect(for characterRange: NSRange) -> CGRect? {
        guard let textContentStorage else { return nil }
        let range = clamped(characterRange)
        guard range.location != NSNotFound,
              range.length > 0,
              let textRange = textRange(for: range, in: textContentStorage) else {
            return nil
        }
        textLayoutManager.ensureLayout(for: textRange)
        return segmentUnionRect(in: textRange)
    }

    public func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment] {
        guard let textContentStorage else { return [] }
        let range = clamped(characterRange)
        guard range.location != NSNotFound,
              let targetRange = normalizedTargetRange(range),
              let textRange = textRange(for: targetRange, in: textContentStorage) else {
            return []
        }

        textLayoutManager.ensureLayout(for: textRange)

        var fragments: [MarkdownLineFragment] = []
        textLayoutManager.markdownEnumerateTextLayoutFragments(
            in: textRange,
            options: [.ensuresLayout]
        ) { layoutFragment in
            guard let fragmentRange = NSRange(markdownTextRange: layoutFragment.rangeInElement, in: textContentStorage) else {
                return true
            }
            if fragmentRange.location >= NSMaxRange(targetRange), targetRange.length > 0 {
                return false
            }

            for lineFragment in layoutFragment.textLineFragments {
                let lineRange = lineFragmentRange(
                    for: lineFragment,
                    in: layoutFragment,
                    textContentStorage: textContentStorage,
                    fallbackFragmentRange: fragmentRange
                )
                let clippedLineRange = targetRange.length == 0
                    ? lineRange
                    : NSIntersectionRange(lineRange, targetRange)
                if clippedLineRange.location != NSNotFound,
                   clippedLineRange.length > 0 || targetRange.length == 0 {
                    let usedRect = lineFragment.markdownTypographicRect(in: layoutFragment)
                    if isUsable(usedRect) {
                        fragments.append(MarkdownLineFragment(
                            characterRange: clippedLineRange,
                            usedRect: usedRect,
                            typographicBounds: usedRect
                        ))
                    }
                }
            }

            return NSMaxRange(fragmentRange) < NSMaxRange(targetRange) || targetRange.length == 0
        }

        return fragments
    }

    public func characterIndex(at contentPoint: CGPoint) -> Int? {
        guard let textContentStorage else { return nil }
        textLayoutManager.textViewportLayoutController.layoutViewport()

        if let caretLocation = textLayoutManager.markdownCaretLocation(
            interactingAt: contentPoint,
            options: [.allowOutsideFragmentFrame],
            inContainerAt: textContentStorage.documentRange.location
        ),
           let range = NSRange(markdownTextLocation: caretLocation, in: textContentStorage) {
            return min(max(0, range.location), documentLength())
        }

        guard let fragment = textLayoutManager.textLayoutFragment(for: contentPoint),
              let fragmentRange = NSRange(markdownTextRange: fragment.rangeInElement, in: textContentStorage) else {
            if let extraLineIndex = extraLineCharacterIndex(at: contentPoint, in: textContentStorage) {
                return extraLineIndex
            }
            return nil
        }

        let fragmentFrame = fragment.layoutFragmentFrame
        guard contentPoint.y >= fragmentFrame.minY,
              contentPoint.y <= fragmentFrame.maxY else {
            return nil
        }
        let localPoint = CGPoint(
            x: contentPoint.x - fragmentFrame.minX,
            y: contentPoint.y - fragmentFrame.minY
        )
        if let lineFragment = fragment.markdownTextLineFragment(verticallyContaining: contentPoint)
            ?? fragment.textLineFragments.last {
            if lineFragment.markdownIsExtraLineFragment {
                return documentLength()
            }
            let linePoint = CGPoint(
                x: localPoint.x - lineFragment.glyphOrigin.x,
                y: localPoint.y - lineFragment.typographicBounds.minY
            )
            let lineIndex = lineFragment.characterIndex(for: linePoint)
            let resolvedIndex = fragmentRange.location + lineFragment.characterRange.location + lineIndex
            return min(max(0, resolvedIndex), documentLength())
        }
        return nil
    }

    public func characterIndex(
        at contentPoint: CGPoint,
        fractionOfDistanceBetweenInsertionPoints fraction: inout CGFloat
    ) -> Int? {
        guard let textContentStorage,
              let fragment = textLayoutManager.textLayoutFragment(for: contentPoint),
              let fragmentRange = NSRange(markdownTextRange: fragment.rangeInElement, in: textContentStorage) else {
            fraction = 0
            return nil
        }

        let fragmentFrame = fragment.layoutFragmentFrame
        let localPoint = CGPoint(
            x: contentPoint.x - fragmentFrame.origin.x,
            y: contentPoint.y - fragmentFrame.origin.y
        )
        for lineFragment in fragment.textLineFragments {
            let lineBounds = lineFragment.typographicBounds
            if localPoint.y >= lineBounds.minY && localPoint.y <= lineBounds.maxY
                || lineFragment === fragment.textLineFragments.last {
                if lineFragment.markdownIsExtraLineFragment {
                    fraction = 0
                    return documentLength()
                }
                let lineLocalPoint = CGPoint(
                    x: localPoint.x - lineFragment.glyphOrigin.x,
                    y: localPoint.y - lineBounds.minY
                )
                let lineIndex = lineFragment.characterIndex(for: lineLocalPoint)
                fraction = lineFragment.fractionOfDistanceThroughGlyph(for: lineLocalPoint)
                return min(
                    max(0, fragmentRange.location + lineFragment.characterRange.location + lineIndex),
                    documentLength()
                )
            }
        }
        fraction = 0
        return nil
    }

    public func textRange(
        for range: NSRange,
        in textContentStorage: NSTextContentStorage
    ) -> NSTextRange? {
        let range = clamped(range)
        guard range.location != NSNotFound,
              let textRange = NSTextRange(markdownNSRange: range, in: textContentStorage) else {
            return nil
        }
        return textRange
    }

    public func nsRange(
        for textRange: NSTextRange,
        in textContentStorage: NSTextContentStorage
    ) -> NSRange? {
        guard let range = NSRange(markdownTextRange: textRange, in: textContentStorage) else {
            return nil
        }
        return clamped(range)
    }

    public func segmentUnionRect(in textRange: NSTextRange) -> CGRect? {
        textLayoutManager.markdownTextSegmentFrame(in: textRange, type: .standard, options: [])
    }

    public func clamped(_ range: NSRange) -> NSRange {
        guard range.location != NSNotFound else {
            return NSRange(location: NSNotFound, length: 0)
        }
        let length = documentLength()
        let location = min(max(0, range.location), length)
        let maxLength = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), maxLength))
    }

    public func normalizedTargetRange(_ range: NSRange) -> NSRange? {
        guard range.location != NSNotFound else { return nil }
        let length = documentLength()
        guard length > 0 else { return nil }
        if range.length == 0 {
            return NSRange(location: min(range.location, length - 1), length: 1)
        }
        let validRange = NSRange(location: 0, length: length)
        let targetRange = NSIntersectionRange(range, validRange)
        return targetRange.location == NSNotFound ? nil : targetRange
    }

    public func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
            && rect.width > 0
            && rect.height > 0
    }

    private func lineFragmentRange(
        for lineFragment: NSTextLineFragment,
        in layoutFragment: NSTextLayoutFragment,
        textContentStorage: NSTextContentStorage,
        fallbackFragmentRange: NSRange
    ) -> NSRange {
        if let lineTextRange = lineFragment.markdownTextRange(in: layoutFragment),
           let range = NSRange(markdownTextRange: lineTextRange, in: textContentStorage) {
            return range
        }
        return NSRange(
            location: fallbackFragmentRange.location + lineFragment.characterRange.location,
            length: lineFragment.characterRange.length
        )
    }

    private func extraLineCharacterIndex(
        at contentPoint: CGPoint,
        in textContentStorage: NSTextContentStorage
    ) -> Int? {
        guard let extraLayoutFragment = textLayoutManager.markdownExtraLineTextLayoutFragment(),
              extraLayoutFragment.layoutFragmentFrame.contains(contentPoint) else {
            return nil
        }

        let hitsExtraLine = extraLayoutFragment.markdownTextLineFragment(verticallyContaining: contentPoint) != nil
            || extraLayoutFragment.markdownTextLineFragment(at: contentPoint) != nil
            || textLayoutManager.markdownExtraLineTextLineFragment() != nil
        guard hitsExtraLine else {
            return nil
        }
        return min(textContentStorage.markdownDocumentLength, documentLength())
    }
}
