//
//  HighlighterSwiftBridge.swift
//  MarkdownEngineCodeBlocks
//
//  Ready-made SyntaxHighlighter conformance backed by HighlighterSwift.
//

#if canImport(AppKit)
import AppKit
import Foundation
import Highlighter
import MarkdownEngineAppKit

extension Notification.Name {
    /// Posted by ``HighlighterSwiftBridge`` after the macOS appearance flips and themes are re-applied; the engine subscribes via ``SyntaxHighlighter/appearanceDidChangeNotification`` to invalidate cached attributes.
    public static let markdownEngineHighlighterDidChangeAppearance =
        Notification.Name("MarkdownEngineHighlighterDidChangeAppearance")
}

/// Drop-in ``SyntaxHighlighter`` backed by HighlighterSwift.
///
/// Defaults match the Nodes app's look: opaque light/dark code-block
/// backgrounds and an `SF Mono → Menlo → system monospace` font chain.
/// Override the init params if you'd rather adopt HighlighterSwift's
/// CSS-theme-driven background/font directly.
///
/// When `autoSwitchAppearance` is `true`, the bridge observes
/// `AppleInterfaceThemeChangedNotification` and swaps `lightTheme` /
/// `darkTheme` accordingly, posting
/// ``Notification/Name/markdownEngineHighlighterDidChangeAppearance`` so
/// the engine can re-render code blocks.
public final class HighlighterSwiftBridge: SyntaxHighlighter, @unchecked Sendable {
    private let highlighter: Highlighter?
    private let lightTheme: String
    private let darkTheme: String
    private let autoSwitchAppearance: Bool
    private let mode: HighlighterSwiftHighlightingMode
    private let lightBackground: NSColor
    private let darkBackground: NSColor
    private let preferredFontNames: [String]
    private var currentTheme: String = ""

    // HighlighterSwift's JavaScriptCore bridge is expensive — cache by (theme, language, code).
    private let highlightCache = NSCache<NSString, NSAttributedString>()
    private let failedCache = NSCache<NSString, NSNumber>()
    private let highlightQueue = DispatchQueue(label: "MarkdownEngine.HighlighterSwiftBridge")
    private let stateLock = NSRecursiveLock()
    private var unsupportedLanguages: Set<String> = []
    private var inFlightKeys: Set<String> = []
    private var cacheGeneration = 0

    /// - Parameters:
    ///   - lightTheme: HighlighterSwift theme name applied in light mode.
    ///   - darkTheme: HighlighterSwift theme name applied in dark mode.
    ///   - autoSwitchAppearance: When `true`, observes the system appearance
    ///     and swaps themes automatically. Set to `false` to pin to `lightTheme`.
    ///   - mode: Use `.asynchronous` to avoid running Highlight.js during the
    ///     current styling pass. Cache misses are computed after that pass
    ///     and trigger ``Notification/Name/markdownEngineHighlighterDidChangeAppearance``.
    ///   - lightBackground: Code-block background in light mode. Pass `nil`
    ///     to use HighlighterSwift's CSS-theme background instead.
    ///   - darkBackground: Code-block background in dark mode. Pass `nil`
    ///     to use HighlighterSwift's CSS-theme background instead.
    ///   - preferredFontNames: PostScript font names tried in order before
    ///     falling back to the system monospace font.
    public init(
        lightTheme: String = "atom-one-light",
        darkTheme: String = "atom-one-dark",
        autoSwitchAppearance: Bool = true,
        mode: HighlighterSwiftHighlightingMode = .synchronous,
        lightBackground: NSColor? = NSColor(calibratedWhite: 0.95, alpha: 1.0),
        darkBackground: NSColor? = NSColor(calibratedWhite: 0.13, alpha: 1.0),
        preferredFontNames: [String] = ["SF Mono", "Menlo"]
    ) {
        self.highlighter = Highlighter()
        self.lightTheme = lightTheme
        self.darkTheme = darkTheme
        self.autoSwitchAppearance = autoSwitchAppearance
        self.mode = mode
        self.lightBackground = lightBackground ?? .clear
        self.darkBackground = darkBackground ?? .clear
        self.preferredFontNames = preferredFontNames
        highlightCache.countLimit = 256
        highlightCache.totalCostLimit = 2_000_000
        failedCache.countLimit = 256
        failedCache.totalCostLimit = 2_000_000
        applyAppearanceTheme()

        if autoSwitchAppearance {
            DistributedNotificationCenter.default.addObserver(
                forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.applyAppearanceTheme()
                NotificationCenter.default.post(
                    name: .markdownEngineHighlighterDidChangeAppearance,
                    object: nil
                )
            }
        }
    }

    /// Drops the internal highlight cache. Call after manual theme changes the bridge can't observe.
    public func clearCache() {
        stateLock.lock()
        cacheGeneration += 1
        inFlightKeys.removeAll()
        unsupportedLanguages.removeAll()
        stateLock.unlock()
        highlightCache.removeAllObjects()
        failedCache.removeAllObjects()
    }

    private func applyAppearanceTheme() {
        let theme = resolvedTheme()
        stateLock.lock()
        defer { stateLock.unlock() }
        applyThemeIfNeeded(theme, invalidatesCache: true)
    }

    private func applyThemeIfNeeded(_ theme: String, invalidatesCache: Bool) {
        guard let highlighter else { return }
        if currentTheme != theme {
            currentTheme = theme
            highlighter.setTheme(theme)
            if invalidatesCache {
                cacheGeneration += 1
                inFlightKeys.removeAll()
                unsupportedLanguages.removeAll()
                highlightCache.removeAllObjects()
                failedCache.removeAllObjects()
            }
        }
    }

    private func resolvedTheme() -> String {
        isDarkAppearance() ? darkTheme : lightTheme
    }

    private func isDarkAppearance() -> Bool {
        guard autoSwitchAppearance else { return false }
        let appearance: NSAppearance
        if let app = NSApp {
            appearance = app.keyWindow?.effectiveAppearance ?? app.effectiveAppearance
        } else {
            appearance = NSAppearance.currentDrawing()
        }
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    // MARK: - SyntaxHighlighter

    public var appearanceDidChangeNotification: Notification.Name? {
        (autoSwitchAppearance || mode == .asynchronous)
            ? .markdownEngineHighlighterDidChangeAppearance
            : nil
    }

    public func codeFont(size: CGFloat) -> NSFont {
        for name in preferredFontNames {
            if let font = NSFont(name: name, size: size) {
                return font
            }
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    public func backgroundColor() -> NSColor {
        isDarkAppearance() ? darkBackground : lightBackground
    }

    public func highlight(code: String, language: String?) -> NSAttributedString? {
        switch mode {
        case .synchronous:
            return highlightSynchronously(code: code, language: language)
        case .asynchronous:
            return highlightAsynchronously(code: code, language: language)
        }
    }

    private func highlightSynchronously(code: String, language: String?) -> NSAttributedString? {
        let theme = resolvedTheme()
        let normalized = language?.lowercased().trimmingCharacters(in: .whitespaces)
        let langKey = (normalized?.isEmpty == false) ? normalized! : "auto"
        let cacheKey = "\(theme)|\(langKey)|\(code)" as NSString

        if let cached = highlightCache.object(forKey: cacheKey) {
            return cached
        }
        if failedCache.object(forKey: cacheKey) != nil {
            return nil
        }

        let explicit = normalized.flatMap { $0.isEmpty ? nil : $0 }
        let result = computeHighlight(code: code, explicitLanguage: explicit, theme: theme)
        if let result {
            highlightCache.setObject(result, forKey: cacheKey, cost: code.utf16.count)
            failedCache.removeObject(forKey: cacheKey)
            return result
        }
        failedCache.setObject(NSNumber(value: true), forKey: cacheKey, cost: code.utf16.count)
        return nil
    }

    private func highlightAsynchronously(code: String, language: String?) -> NSAttributedString? {
        let theme = resolvedTheme()
        let normalized = language?.lowercased().trimmingCharacters(in: .whitespaces)
        let langKey = (normalized?.isEmpty == false) ? normalized! : "auto"
        let key = "\(theme)|\(langKey)|\(code)"
        let cacheKey = key as NSString

        if let cached = highlightCache.object(forKey: cacheKey) {
            return cached
        }
        if failedCache.object(forKey: cacheKey) != nil {
            return nil
        }

        let explicit = normalized.flatMap { $0.isEmpty ? nil : $0 }
        stateLock.lock()
        if inFlightKeys.contains(key) {
            stateLock.unlock()
            return nil
        }
        inFlightKeys.insert(key)
        let generation = cacheGeneration
        stateLock.unlock()

        highlightQueue.async { [weak self] in
            guard let self else { return }
            let result = self.computeHighlight(code: code, explicitLanguage: explicit, theme: theme)

            var shouldNotify = false
            self.stateLock.lock()
            self.inFlightKeys.remove(key)
            if self.cacheGeneration == generation {
                if let result {
                    self.highlightCache.setObject(result, forKey: cacheKey, cost: code.utf16.count)
                    self.failedCache.removeObject(forKey: cacheKey)
                    shouldNotify = true
                } else {
                    self.failedCache.setObject(NSNumber(value: true), forKey: cacheKey, cost: code.utf16.count)
                }
            }
            self.stateLock.unlock()

            if shouldNotify {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: .markdownEngineHighlighterDidChangeAppearance,
                        object: nil
                    )
                }
            }
        }

        return nil
    }

    private func computeHighlight(
        code: String,
        explicitLanguage: String?,
        theme: String
    ) -> NSAttributedString? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let highlighter else { return nil }
        applyThemeIfNeeded(theme, invalidatesCache: false)

        let explicit = explicitLanguage
        let skipExplicit = explicit.map { unsupportedLanguages.contains($0) } ?? false

        var highlighted: NSAttributedString?
        if let lang = explicit, !skipExplicit {
            highlighted = highlighter.highlight(code, as: lang)
            if highlighted == nil {
                // Unknown language — remember and fall back to auto-detect.
                unsupportedLanguages.insert(lang)
                highlighted = highlighter.highlight(code)
            }
        } else {
            highlighted = highlighter.highlight(code)
        }

        // Immutable copy so the cached entry can't be mutated by callers.
        return highlighted.map { NSAttributedString(attributedString: $0) }
    }
}
#endif
