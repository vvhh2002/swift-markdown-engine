//
//  UIKitSwiftMathBridge.swift
//  MarkdownEngineLatex
//
//  UIKit/iPadOS LatexRenderer backed by SwiftMath.
//

#if canImport(UIKit)
import Foundation
import MarkdownEngineUIKit
import SwiftMath
import UIKit

/// A UIKit/iPadOS ``LatexRenderer`` backed by SwiftMath.
///
/// The bridge mirrors the macOS renderer's cache shape and single-letter
/// padding behavior while returning `UIImage` attachments for UITextView.
public final class UIKitSwiftMathBridge: LatexRenderer, @unchecked Sendable {
    private struct CacheKey: Hashable {
        let latex: String
        let fontSize: CGFloat
        let colorRGBA: UInt32
    }

    private struct CacheEntry {
        let image: UIImage
        let size: CGSize
        let baselineOffset: CGFloat
    }

    private let singleLetterPaddingBottom: CGFloat
    private var cache: [CacheKey: CacheEntry] = [:]
    private let cacheLock = NSLock()

    /// - Parameter singleLetterPaddingBottom: Extra bottom padding added to
    ///   simple formulas to prevent visual clipping.
    public init(singleLetterPaddingBottom: CGFloat = 1.0) {
        self.singleLetterPaddingBottom = singleLetterPaddingBottom
    }

    public func clearCache() {
        cacheLock.lock()
        cache.removeAll()
        cacheLock.unlock()
    }

    public func render(
        latex: String,
        fontSize: CGFloat,
        theme: UIKitTheme
    ) -> UIKitLatexRenderResult? {
        let normalizedLatex = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedLatex.isEmpty else { return nil }

        let textColor = theme.bodyText.resolvedColor(with: UITraitCollection.current)
        let key = CacheKey(
            latex: normalizedLatex,
            fontSize: fontSize,
            colorRGBA: Self.colorFingerprint(textColor)
        )

        cacheLock.lock()
        if let cached = cache[key] {
            cacheLock.unlock()
            return UIKitLatexRenderResult(
                image: cached.image,
                size: cached.size,
                baselineOffset: cached.baselineOffset
            )
        }
        cacheLock.unlock()

        guard let entry = renderLatex(normalizedLatex, fontSize: fontSize, textColor: textColor) else {
            return nil
        }

        cacheLock.lock()
        cache[key] = entry
        cacheLock.unlock()

        return UIKitLatexRenderResult(
            image: entry.image,
            size: entry.size,
            baselineOffset: entry.baselineOffset
        )
    }

    private static func colorFingerprint(_ color: UIColor) -> UInt32 {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 0 }
        return (UInt32(colorByte(red)) << 24)
            | (UInt32(colorByte(green)) << 16)
            | (UInt32(colorByte(blue)) << 8)
            | UInt32(colorByte(alpha))
    }

    private static func colorByte(_ value: CGFloat) -> Int {
        max(0, min(255, Int((value * 255).rounded())))
    }

    private func renderLatex(_ latex: String, fontSize: CGFloat, textColor: UIColor) -> CacheEntry? {
        var imageRenderer = MathImage(
            latex: latex,
            fontSize: fontSize,
            textColor: textColor,
            labelMode: .text,
            textAlignment: .left
        )
        imageRenderer.font = .latinModernFont

        let paddingBottom = latex.range(of: #"^[A-Za-z]{1,3}$"#, options: .regularExpression) != nil
            ? singleLetterPaddingBottom
            : 0
        imageRenderer.contentInsets = UIEdgeInsets(top: 0, left: 0, bottom: paddingBottom, right: 0)

        let (_, image, layoutInfo) = imageRenderer.asImage()
        guard let image,
              let layoutInfo,
              image.size.width > 0,
              image.size.height > 0 else {
            return nil
        }

        return CacheEntry(
            image: image,
            size: image.size,
            baselineOffset: layoutInfo.descent + paddingBottom
        )
    }
}

/// Compatibility alias so embedders can use `SwiftMathBridge` from
/// `MarkdownEngineLatex` on either platform.
public typealias SwiftMathBridge = UIKitSwiftMathBridge
#endif
