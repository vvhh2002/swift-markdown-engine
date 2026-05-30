//
//  LayoutBridge.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 12.04.26.
//
//  Thin helper around TextKit 2's NSTextLayoutManager for the handful of
//  character-range queries the editor needs.

import AppKit
import MarkdownEngineCore
import MarkdownEngineTextKit2Support

/// Line height from the bridge, or a font-metric fallback when no bridge is available.
func layoutBridgeDefaultLineHeight(for font: NSFont, using bridge: LayoutBridge? = nil) -> CGFloat {
    bridge?.defaultLineHeight(for: font)
        ?? (font.ascender - font.descender + font.leading)
}

final class LayoutBridge {
    private let textLayoutManager: NSTextLayoutManager

    init(_ textLayoutManager: NSTextLayoutManager) {
        self.textLayoutManager = textLayoutManager
    }

    private var textContentStorage: NSTextContentStorage? {
        textLayoutManager.textContentManager as? NSTextContentStorage
    }

    private var geometry: MarkdownTextKit2Geometry {
        MarkdownTextKit2Geometry(textLayoutManager: textLayoutManager) { [weak self] in
            self?.documentLength ?? 0
        }
    }

    private func textRange(for range: NSRange) -> NSTextRange? {
        guard let tcs = textContentStorage else { return nil }
        return geometry.textRange(for: range, in: tcs)
    }

    func defaultLineHeight(for font: NSFont) -> CGFloat {
        font.ascender - font.descender + font.leading
    }

    func boundingRect(forCharacterRange range: NSRange, in textContainer: NSTextContainer) -> CGRect {
        geometry.contentRect(for: range) ?? .zero
    }

    func characterIndex(
        for point: CGPoint,
        in textContainer: NSTextContainer,
        fractionOfDistanceBetweenInsertionPoints fraction: inout CGFloat
    ) -> Int {
        geometry.characterIndex(
            at: point,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        ) ?? NSNotFound
    }

    func invalidateDisplay(forCharacterRange range: NSRange) {
        // In TextKit 2, invalidating layout also triggers redisplay.
        guard textRange(for: range) != nil else { return }
        textLayoutManager.textViewportLayoutController.layoutViewport()
    }

    func removeTemporaryAttribute(_ attrName: NSAttributedString.Key, forCharacterRange range: NSRange) {
        guard let textRange = textRange(for: range) else { return }
        textLayoutManager.removeRenderingAttribute(attrName, for: textRange)
    }

    var firstTextContainer: NSTextContainer? {
        textLayoutManager.textContainer
    }

    var tableLayoutWidth: CGFloat? {
        guard let width = textLayoutManager.textContainer?.size.width,
              width.isFinite,
              width > 0 else {
            return nil
        }
        return width
    }
}

extension LayoutBridge: MarkdownTextLayoutBridge {
    var documentLength: Int {
        textContentStorage?.textStorage?.length ?? 0
    }

    var viewportBounds: CGRect {
        textLayoutManager.textContainer?.textView?.visibleRect ?? .zero
    }

    func ensureLayout(for characterRange: NSRange) {
        geometry.ensureLayout(for: characterRange)
    }

    func visibleCharacterRange(in viewport: CGRect) -> NSRange? {
        guard documentLength > 0 else { return nil }
        return geometry.visibleCharacterRange(in: contentViewport(from: viewport))
    }

    func caretRect(for characterRange: NSRange) -> CGRect? {
        contentRect(for: characterRange)
    }

    func contentRect(for characterRange: NSRange) -> CGRect? {
        let rect = geometry.contentRect(for: characterRange) ?? .zero
        return rect == .zero ? nil : rect
    }

    func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment] {
        let fragments = geometry.lineFragments(for: characterRange)
        if !fragments.isEmpty {
            return fragments
        }
        guard let rect = contentRect(for: characterRange) else { return [] }
        return [MarkdownLineFragment(characterRange: characterRange, usedRect: rect, typographicBounds: rect)]
    }

    func characterIndex(at contentPoint: CGPoint) -> Int? {
        var fraction: CGFloat = 0
        let index = geometry.characterIndex(
            at: contentPoint,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        ) ?? NSNotFound
        return index == NSNotFound ? nil : index
    }

    func nearestCaretIndex(at contentPoint: CGPoint) -> Int? {
        geometry.characterIndex(at: contentPoint)
    }

    func segmentUnionRect(for characterRange: NSRange) -> CGRect? {
        contentRect(for: characterRange)
    }

    func visibleDisplayRange(in viewport: CGRect) -> NSRange? {
        visibleCharacterRange(in: viewport)
    }

    func clampedDisplayRange(_ range: NSRange) -> NSRange {
        geometry.clamped(range)
    }

    private func contentViewport(from viewport: CGRect) -> CGRect {
        guard let textView = textLayoutManager.textContainer?.textView else {
            return viewport
        }
        return viewport.offsetBy(
            dx: -textView.textContainerOrigin.x,
            dy: -textView.textContainerOrigin.y
        )
    }
}
