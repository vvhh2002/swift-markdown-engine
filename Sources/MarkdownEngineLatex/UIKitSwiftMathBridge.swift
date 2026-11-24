//
//  UIKitSwiftMathBridge.swift
//  MarkdownEngineLatex
//
//  UIKit/iPadOS LatexRenderer backed by SwiftMath.
//

#if canImport(UIKit)
import Foundation
import MarkdownEngineCore
import MarkdownEngineUIKit
import SwiftMath
import UIKit

/// A UIKit/iPadOS ``LatexRenderer`` backed by SwiftMath.
///
/// The bridge mirrors the macOS renderer's cache shape and single-letter
/// padding behavior while returning `UIImage` attachments for UITextView.
public final class UIKitSwiftMathBridge: LatexRenderer, MarkdownHTMLLatexRenderer, @unchecked Sendable {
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
        let normalizedLatex = Self.normalizedLatexSource(latex)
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

    public func renderHTML(
        latex: String,
        displayMode: Bool,
        theme: MarkdownHTMLRenderTheme
    ) throws -> String {
        let normalizedLatex = Self.normalizedLatexSource(latex)
        guard !normalizedLatex.isEmpty else {
            throw MarkdownHTMLLatexImageRendererError.emptyLatex
        }

        let fontSize: CGFloat = displayMode ? 20 : 16
        let textColor: UIColor = theme == .dark
            ? UIColor(red: 0.9, green: 0.92, blue: 0.95, alpha: 1)
            : UIColor(red: 0.14, green: 0.16, blue: 0.18, alpha: 1)
        guard let entry = renderLatex(normalizedLatex, fontSize: fontSize, textColor: textColor),
              let pngData = entry.image.pngData() else {
            throw MarkdownHTMLLatexImageRendererError.renderFailed
        }

        let encoded = pngData.base64EncodedString()
        let alt = MarkdownHTMLRenderer.escapeAttribute(normalizedLatex)
        let width = Int(ceil(entry.size.width))
        let height = Int(ceil(entry.size.height))
        let image = """
        <img class="math-image" src="data:image/png;base64,\(encoded)" alt="\(alt)" width="\(width)" height="\(height)">
        """
        if displayMode {
            return "<div class=\"math math-block\">\(image)</div>"
        }
        return "<span class=\"math math-inline\">\(image)</span>"
    }

    private static func normalizedLatexSource(_ source: String) -> String {
        var result = source.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = true
        while changed {
            changed = false
            for (prefix, suffix) in [("\\(", "\\)"), ("\\[", "\\]"), ("$$", "$$"), ("$", "$")] {
                guard result.hasPrefix(prefix),
                      result.hasSuffix(suffix),
                      result.count >= prefix.count + suffix.count else {
                    continue
                }
                result = String(result.dropFirst(prefix.count).dropLast(suffix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
                break
            }
        }
        return result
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

public enum MarkdownHTMLLatexImageRendererError: LocalizedError, Sendable {
    case emptyLatex
    case renderFailed

    public var errorDescription: String? {
        switch self {
        case .emptyLatex:
            return "The LaTeX source is empty."
        case .renderFailed:
            return "The LaTeX source could not be rendered."
        }
    }
}

public typealias MarkdownHTMLLatexImageRenderer = UIKitSwiftMathBridge
#endif
