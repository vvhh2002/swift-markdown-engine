//
//  UIKitHighlighterSwiftBridge.swift
//  MarkdownEngineCodeBlocks
//
//  Ready-made UIKit syntax highlighting bridge backed by HighlighterSwift.
//

#if canImport(UIKit)
import Foundation
import Highlighter
import MarkdownEngineCore
import MarkdownEngineUIKit
import UIKit

/// A UIKit/iPadOS ``SyntaxHighlightingService`` backed by HighlighterSwift.
///
/// Core syntax spans carry token kinds rather than platform colors. This bridge
/// encodes HighlighterSwift foreground colors into deterministic token-kind
/// strings; ``MarkdownStyleApplierUIKit`` decodes those strings back into
/// `UIColor` while preserving the platform-neutral Core protocol.
public final class UIKitHighlighterSwiftBridge: SyntaxHighlightingService, UIKitUserInterfaceStyleAwareSyntaxHighlighter, @unchecked Sendable {
    private let highlighter: Highlighter?
    private let lightTheme: String
    private let darkTheme: String
    private let autoSwitchAppearance: Bool
    private let cacheLock = NSLock()
    private var currentTheme: String = ""
    private var currentUserInterfaceStyle: UIUserInterfaceStyle
    private var highlightCache: [String: [SyntaxHighlightSpan]] = [:]
    private var unsupportedLanguages: Set<String> = []

    public init(
        lightTheme: String = "atom-one-light",
        darkTheme: String = "atom-one-dark",
        autoSwitchAppearance: Bool = true
    ) {
        self.highlighter = Highlighter()
        self.lightTheme = lightTheme
        self.darkTheme = darkTheme
        self.autoSwitchAppearance = autoSwitchAppearance
        self.currentUserInterfaceStyle = UITraitCollection.current.userInterfaceStyle
        applyAppearanceTheme()
    }

    public convenience init(theme: String) {
        self.init(lightTheme: theme, darkTheme: theme, autoSwitchAppearance: false)
    }

    public func clearCache() {
        cacheLock.lock()
        highlightCache.removeAll()
        unsupportedLanguages.removeAll()
        cacheLock.unlock()
    }

    public func updateUserInterfaceStyle(_ style: UIUserInterfaceStyle) {
        currentUserInterfaceStyle = style
        applyAppearanceTheme()
    }

    public func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        applyAppearanceTheme()
        guard let highlighter else { return [] }
        let normalizedLanguage = language?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let languageKey = normalizedLanguage?.isEmpty == false ? normalizedLanguage! : "auto"
        let theme = currentTheme
        let cacheKey = "\(theme)|\(languageKey)|\(code)"

        cacheLock.lock()
        if let cached = highlightCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let explicitLanguage = normalizedLanguage.flatMap { $0.isEmpty ? nil : $0 }
        cacheLock.lock()
        let skipExplicit = explicitLanguage.map { unsupportedLanguages.contains($0) } ?? false
        cacheLock.unlock()

        var highlighted: NSAttributedString?
        if let explicitLanguage, !skipExplicit {
            if highlighted == nil {
                highlighted = highlighter.highlight(code, as: explicitLanguage)
            }
            if highlighted == nil {
                cacheLock.lock()
                unsupportedLanguages.insert(explicitLanguage)
                cacheLock.unlock()
                highlighted = highlighter.highlight(code)
            }
        } else {
            highlighted = highlighter.highlight(code)
        }

        guard let highlighted else { return [] }
        let fullRange = NSRange(location: 0, length: highlighted.length)
        var spans: [SyntaxHighlightSpan] = []
        highlighted.enumerateAttribute(.foregroundColor, in: fullRange) { value, range, _ in
            guard range.length > 0, let color = value as? UIColor else { return }
            spans.append(SyntaxHighlightSpan(range: range, tokenKind: Self.tokenKind(for: color)))
        }

        cacheLock.lock()
        highlightCache[cacheKey] = spans
        cacheLock.unlock()
        return spans
    }

    private func applyAppearanceTheme() {
        guard let highlighter else { return }
        let theme = resolvedTheme()
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard currentTheme != theme else { return }
        currentTheme = theme
        highlighter.setTheme(theme)
        highlightCache.removeAll()
        unsupportedLanguages.removeAll()
    }

    private func resolvedTheme() -> String {
        guard autoSwitchAppearance else { return lightTheme }
        return currentUserInterfaceStyle == .dark ? darkTheme : lightTheme
    }

    public static func tokenKind(for color: UIColor) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "highlighter.rgba.000000FF"
        }
        return String(
            format: "highlighter.rgba.%02X%02X%02X%02X",
            Self.colorByte(red),
            Self.colorByte(green),
            Self.colorByte(blue),
            Self.colorByte(alpha)
        )
    }

    private static func colorByte(_ value: CGFloat) -> Int {
        max(0, min(255, Int((value * 255).rounded())))
    }
}
#endif
