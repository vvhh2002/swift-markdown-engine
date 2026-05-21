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

extension Notification.Name {
    public static let markdownEngineUIKitHighlighterDidUpdate =
        Notification.Name("MarkdownEngineUIKitHighlighterDidUpdate")
}

private final class CachedSyntaxHighlightSpans: NSObject {
    let spans: [SyntaxHighlightSpan]

    init(_ spans: [SyntaxHighlightSpan]) {
        self.spans = spans
    }
}

/// A UIKit/iPadOS ``SyntaxHighlightingService`` backed by HighlighterSwift.
///
/// Core syntax spans carry token kinds rather than platform colors. This bridge
/// encodes HighlighterSwift foreground colors into deterministic token-kind
/// strings; ``MarkdownStyleApplierUIKit`` decodes those strings back into
/// `UIColor` while preserving the platform-neutral Core protocol.
public final class UIKitHighlighterSwiftBridge: SyntaxHighlightingService,
    UIKitUserInterfaceStyleAwareSyntaxHighlighter,
    SyntaxHighlightingAppearanceObservable,
    @unchecked Sendable {
    private let highlighter: Highlighter?
    private let lightTheme: String
    private let darkTheme: String
    private let autoSwitchAppearance: Bool
    private let mode: HighlighterSwiftHighlightingMode
    private let highlightQueue = DispatchQueue(label: "MarkdownEngine.UIKitHighlighterSwiftBridge")
    private let stateLock = NSRecursiveLock()
    private var currentTheme: String = ""
    private var currentUserInterfaceStyle: UIUserInterfaceStyle
    private let highlightCache = NSCache<NSString, CachedSyntaxHighlightSpans>()
    private var unsupportedLanguages: Set<String> = []
    private var inFlightKeys: Set<String> = []
    private var cacheGeneration = 0

    public init(
        lightTheme: String = "atom-one-light",
        darkTheme: String = "atom-one-dark",
        autoSwitchAppearance: Bool = true,
        mode: HighlighterSwiftHighlightingMode = .synchronous
    ) {
        self.highlighter = Highlighter()
        self.lightTheme = lightTheme
        self.darkTheme = darkTheme
        self.autoSwitchAppearance = autoSwitchAppearance
        self.mode = mode
        self.currentUserInterfaceStyle = UITraitCollection.current.userInterfaceStyle
        highlightCache.countLimit = 256
        highlightCache.totalCostLimit = 2_000_000
        applyAppearanceTheme()
    }

    public convenience init(
        theme: String,
        mode: HighlighterSwiftHighlightingMode = .synchronous
    ) {
        self.init(lightTheme: theme, darkTheme: theme, autoSwitchAppearance: false, mode: mode)
    }

    public func clearCache() {
        stateLock.lock()
        cacheGeneration += 1
        unsupportedLanguages.removeAll()
        inFlightKeys.removeAll()
        stateLock.unlock()
        highlightCache.removeAllObjects()
    }

    public func updateUserInterfaceStyle(_ style: UIUserInterfaceStyle) {
        stateLock.lock()
        currentUserInterfaceStyle = style
        stateLock.unlock()
        applyAppearanceTheme(invalidatesCache: true)
    }

    public var appearanceDidChangeNotification: Notification.Name? {
        mode == .asynchronous ? .markdownEngineUIKitHighlighterDidUpdate : nil
    }

    public func highlight(code: String, language: String?) -> [SyntaxHighlightSpan] {
        switch mode {
        case .synchronous:
            return highlightSynchronously(code: code, language: language)
        case .asynchronous:
            return highlightAsynchronously(code: code, language: language)
        }
    }

    private func highlightSynchronously(code: String, language: String?) -> [SyntaxHighlightSpan] {
        let theme = resolvedTheme()
        let normalizedLanguage = language?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let languageKey = normalizedLanguage?.isEmpty == false ? normalizedLanguage! : "auto"
        let cacheKey = "\(theme)|\(languageKey)|\(code)"
        let cacheKeyObject = cacheKey as NSString

        stateLock.lock()
        if let cached = highlightCache.object(forKey: cacheKeyObject) {
            stateLock.unlock()
            return cached.spans
        }
        stateLock.unlock()

        let explicitLanguage = normalizedLanguage.flatMap { $0.isEmpty ? nil : $0 }
        let spans = computeHighlight(code: code, explicitLanguage: explicitLanguage, theme: theme)

        stateLock.lock()
        highlightCache.setObject(CachedSyntaxHighlightSpans(spans), forKey: cacheKeyObject, cost: code.utf16.count)
        stateLock.unlock()
        return spans
    }

    private func highlightAsynchronously(code: String, language: String?) -> [SyntaxHighlightSpan] {
        let theme = resolvedTheme()
        let normalizedLanguage = language?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let languageKey = normalizedLanguage?.isEmpty == false ? normalizedLanguage! : "auto"
        let cacheKey = "\(theme)|\(languageKey)|\(code)"
        let cacheKeyObject = cacheKey as NSString

        stateLock.lock()
        if let cached = highlightCache.object(forKey: cacheKeyObject) {
            stateLock.unlock()
            return cached.spans
        }
        if inFlightKeys.contains(cacheKey) {
            stateLock.unlock()
            return []
        }
        inFlightKeys.insert(cacheKey)
        let generation = cacheGeneration
        stateLock.unlock()

        let explicitLanguage = normalizedLanguage.flatMap { $0.isEmpty ? nil : $0 }
        highlightQueue.async { [weak self] in
            guard let self else { return }
            let spans = self.computeHighlight(code: code, explicitLanguage: explicitLanguage, theme: theme)

            var shouldNotify = false
            self.stateLock.lock()
            self.inFlightKeys.remove(cacheKey)
            if self.cacheGeneration == generation {
                self.highlightCache.setObject(
                    CachedSyntaxHighlightSpans(spans),
                    forKey: cacheKeyObject,
                    cost: code.utf16.count
                )
                shouldNotify = true
            }
            self.stateLock.unlock()

            if shouldNotify {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: .markdownEngineUIKitHighlighterDidUpdate,
                        object: nil
                    )
                }
            }
        }

        return []
    }

    private func computeHighlight(
        code: String,
        explicitLanguage: String?,
        theme: String
    ) -> [SyntaxHighlightSpan] {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let highlighter else { return [] }
        applyThemeIfNeeded(theme, invalidatesCache: false)

        let skipExplicit = explicitLanguage.map { unsupportedLanguages.contains($0) } ?? false
        var highlighted: NSAttributedString?
        if let explicitLanguage, !skipExplicit {
            highlighted = highlighter.highlight(code, as: explicitLanguage)
            if highlighted == nil {
                unsupportedLanguages.insert(explicitLanguage)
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
        return spans
    }

    private func applyAppearanceTheme(invalidatesCache: Bool = true) {
        let theme = resolvedTheme()
        stateLock.lock()
        defer { stateLock.unlock() }
        applyThemeIfNeeded(theme, invalidatesCache: invalidatesCache)
    }

    private func applyThemeIfNeeded(_ theme: String, invalidatesCache: Bool) {
        guard let highlighter else { return }
        guard currentTheme != theme else { return }
        currentTheme = theme
        highlighter.setTheme(theme)
        if invalidatesCache {
            cacheGeneration += 1
            unsupportedLanguages.removeAll()
            inFlightKeys.removeAll()
            highlightCache.removeAllObjects()
        }
    }

    private func resolvedTheme() -> String {
        guard autoSwitchAppearance else { return lightTheme }
        stateLock.lock()
        let style = currentUserInterfaceStyle
        stateLock.unlock()
        return style == .dark ? darkTheme : lightTheme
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
