//
//  MarkdownTextKit2Extensions.swift
//  MarkdownEngineTextKit2Support
//
//  Small TextKit 2 helper surface shared by AppKit/UIKit adapters.
//

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

import CoreGraphics
import Foundation

public struct MarkdownTextKit2CaretLocationOptions: OptionSet, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let allowOutsideFragmentFrame = MarkdownTextKit2CaretLocationOptions(rawValue: 1 << 0)
}

public extension NSRange {
    static let markdownNotFound = NSRange(location: NSNotFound, length: 0)

    var markdownIsEmpty: Bool {
        length == 0
    }

    init?(markdownTextRange textRange: NSTextRange, in textContentManager: NSTextContentManager) {
        let offset = textContentManager.offset(
            from: textContentManager.documentRange.location,
            to: textRange.location
        )
        let endOffset = textContentManager.offset(
            from: textContentManager.documentRange.location,
            to: textRange.endLocation
        )
        guard offset >= 0,
              endOffset >= offset else {
            return nil
        }
        self.init(location: offset, length: endOffset - offset)
    }

    init?(markdownTextLocation textLocation: NSTextLocation, in textContentManager: NSTextContentManager) {
        let offset = textContentManager.offset(
            from: textContentManager.documentRange.location,
            to: textLocation
        )
        guard offset >= 0 else {
            return nil
        }
        self.init(location: offset, length: 0)
    }
}

public extension NSTextRange {
    convenience init?(markdownNSRange nsRange: NSRange, in textContentManager: NSTextContentManager) {
        guard nsRange.location != NSNotFound,
              nsRange.location >= 0,
              nsRange.length >= 0,
              let start = textContentManager.location(
                textContentManager.documentRange.location,
                offsetBy: nsRange.location
              ),
              let end = textContentManager.location(start, offsetBy: nsRange.length) else {
            return nil
        }
        self.init(location: start, end: end)
    }

    func markdownLength(in textContentManager: NSTextContentManager) -> Int {
        textContentManager.offset(from: location, to: endLocation)
    }

    func markdownClamped(to limitingRange: NSTextRange) -> NSTextRange? {
        let beginLocation: NSTextLocation
        if location.compare(limitingRange.location) != .orderedDescending {
            beginLocation = limitingRange.location
        } else if location.compare(limitingRange.endLocation) != .orderedAscending {
            beginLocation = limitingRange.endLocation
        } else {
            beginLocation = location
        }

        let clampedEndLocation: NSTextLocation
        if endLocation.compare(limitingRange.location) != .orderedDescending {
            clampedEndLocation = limitingRange.location
        } else if endLocation.compare(limitingRange.endLocation) != .orderedAscending {
            clampedEndLocation = limitingRange.endLocation
        } else {
            clampedEndLocation = endLocation
        }

        return NSTextRange(location: beginLocation, end: clampedEndLocation)
    }
}

public extension NSTextContentManager {
    var markdownDocumentLength: Int {
        offset(from: documentRange.location, to: documentRange.endLocation)
    }

    func markdownLocation(at offset: Int) -> NSTextLocation? {
        location(documentRange.location, offsetBy: offset)
    }
}

public extension NSTextLineFragment {
    var markdownIsExtraLineFragment: Bool {
        characterRange.markdownIsEmpty
    }

    func markdownTextRange(in textLayoutFragment: NSTextLayoutFragment) -> NSTextRange? {
        guard let textContentManager = textLayoutFragment.textLayoutManager?.textContentManager,
              let start = textContentManager.location(
                textLayoutFragment.rangeInElement.location,
                offsetBy: characterRange.location
              ),
              let end = textContentManager.location(
                textLayoutFragment.rangeInElement.location,
                offsetBy: characterRange.location + characterRange.length
              ) else {
            return nil
        }
        return NSTextRange(location: start, end: end)
    }

    func markdownTypographicRect(in textLayoutFragment: NSTextLayoutFragment) -> CGRect {
        typographicBounds.offsetBy(
            dx: textLayoutFragment.layoutFragmentFrame.origin.x,
            dy: textLayoutFragment.layoutFragmentFrame.origin.y
        )
    }
}

public extension NSTextLayoutFragment {
    var markdownIsExtraLineFragment: Bool {
        textLineFragments.contains(where: \.markdownIsExtraLineFragment)
    }

    func markdownTextLineFragment(
        at location: NSTextLocation,
        in textContentManager: NSTextContentManager? = nil
    ) -> NSTextLineFragment? {
        guard let textContentManager = textContentManager ?? textLayoutManager?.textContentManager,
              let searchRange = NSRange(markdownTextLocation: location, in: textContentManager),
              let fragmentRange = NSRange(markdownTextLocation: rangeInElement.location, in: textContentManager) else {
            return nil
        }

        return textLineFragments.first { lineFragment in
            let absoluteLineRange = NSRange(
                location: fragmentRange.location + lineFragment.characterRange.location,
                length: lineFragment.characterRange.length
            )
            return absoluteLineRange.contains(searchRange.location)
                || (lineFragment.markdownIsExtraLineFragment && searchRange.location == NSMaxRange(absoluteLineRange))
        }
    }

    func markdownTextLineFragment(at point: CGPoint) -> NSTextLineFragment? {
        textLineFragments.first { lineFragment in
            lineFragment.markdownTypographicRect(in: self).contains(point)
        }
    }

    func markdownTextLineFragment(verticallyContaining point: CGPoint) -> NSTextLineFragment? {
        let localY = point.y - layoutFragmentFrame.origin.y
        return textLineFragments.first { lineFragment in
            let bounds = lineFragment.typographicBounds
            return localY >= bounds.minY && localY <= bounds.maxY
        }
    }
}

public extension NSTextLayoutManager {
    func markdownExtraLineTextLayoutFragment() -> NSTextLayoutFragment? {
        var extraTextLayoutFragment: NSTextLayoutFragment?
        enumerateTextLayoutFragments(from: nil, options: .reverse) { textLayoutFragment in
            if textLayoutFragment.state.rawValue > NSTextLayoutFragment.State.estimatedUsageBounds.rawValue,
               textLayoutFragment.markdownIsExtraLineFragment {
                extraTextLayoutFragment = textLayoutFragment
            }
            return false
        }
        return extraTextLayoutFragment
    }

    func markdownExtraLineTextLineFragment() -> NSTextLineFragment? {
        guard let textLayoutFragment = markdownExtraLineTextLayoutFragment() else {
            return nil
        }
        return textLayoutFragment.textLineFragments.last(where: \.markdownIsExtraLineFragment)
    }

    func markdownTextLineFragment(at location: NSTextLocation) -> NSTextLineFragment? {
        textLayoutFragment(for: location)?.markdownTextLineFragment(at: location)
    }

    func markdownTextLineFragment(at point: CGPoint) -> NSTextLineFragment? {
        textLayoutFragment(for: point)?.markdownTextLineFragment(at: point)
    }

    func markdownCaretLocation(
        interactingAt point: CGPoint,
        options: MarkdownTextKit2CaretLocationOptions = [],
        inContainerAt containerLocation: NSTextLocation
    ) -> NSTextLocation? {
        guard let lineFragmentRange = lineFragmentRange(for: point, inContainerAt: containerLocation) else {
            return nil
        }

        if !options.contains(.allowOutsideFragmentFrame),
           let layoutFragmentFrame = textLayoutFragment(for: point)?.layoutFragmentFrame,
           !layoutFragmentFrame.contains(point) {
            return nil
        }

        var distance = CGFloat.infinity
        var caretLocation: NSTextLocation?
        enumerateCaretOffsetsInLineFragment(at: lineFragmentRange.location) { caretOffset, location, leadingEdge, stop in
            guard leadingEdge else { return }
            let localDistance = abs(caretOffset - point.x)
            if localDistance < distance {
                distance = localDistance
                caretLocation = location
            } else if localDistance > distance {
                stop.pointee = true
            }
        }
        return caretLocation
    }

    func markdownTypographicBounds(in textRange: NSTextRange) -> CGRect? {
        markdownTextSegmentFrame(
            in: textRange,
            type: .standard,
            options: [.upstreamAffinity, .rangeNotRequired]
        )
    }

    func markdownTextSegmentFrame(
        at location: NSTextLocation,
        type: NSTextLayoutManager.SegmentType,
        options: SegmentOptions = [.upstreamAffinity]
    ) -> CGRect? {
        markdownTextSegmentFrame(
            in: NSTextRange(location: location),
            type: type,
            options: options
        )
    }

    func markdownTextSegmentFrame(
        in textRange: NSTextRange,
        type: NSTextLayoutManager.SegmentType,
        options: SegmentOptions = [.upstreamAffinity, .rangeNotRequired]
    ) -> CGRect? {
        var result = CGRect.null
        enumerateTextSegments(in: textRange, type: type, options: options) { _, rect, _, _ in
            guard rect.isFiniteAndPositive else {
                return true
            }
            result = result.isNull ? rect : result.union(rect)
            return true
        }
        return result.isNull ? nil : result
    }

    func markdownTextSegmentFrames(
        in textRange: NSTextRange,
        type: NSTextLayoutManager.SegmentType,
        options: SegmentOptions = [.upstreamAffinity, .rangeNotRequired]
    ) -> [CGRect] {
        var result: [CGRect] = []
        enumerateTextSegments(in: textRange, type: type, options: options) { _, rect, _, _ in
            guard rect.isFiniteAndPositive else {
                return true
            }
            result.append(rect)
            return true
        }
        return result
    }

    @discardableResult
    func markdownEnumerateTextLayoutFragments(
        in range: NSTextRange,
        options: NSTextLayoutFragment.EnumerationOptions = [],
        using block: (NSTextLayoutFragment) -> Bool
    ) -> NSTextLocation? {
        enumerateTextLayoutFragments(from: range.location, options: options) { layoutFragment in
            guard layoutFragment.rangeInElement.location.compare(range.endLocation) != .orderedDescending else {
                return false
            }
            return block(layoutFragment)
        }
    }
}

private extension CGRect {
    var isFiniteAndPositive: Bool {
        !isNull
            && !isInfinite
            && origin.x.isFinite
            && origin.y.isFinite
            && width.isFinite
            && height.isFinite
            && width > 0
            && height > 0
    }
}
