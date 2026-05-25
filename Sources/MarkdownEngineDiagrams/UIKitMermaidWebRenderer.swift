//
//  UIKitMermaidWebRenderer.swift
//  MarkdownEngineDiagrams
//

#if canImport(UIKit)
import Foundation
import MarkdownEngineCore
import MarkdownEngineUIKit
import UIKit
import WebKit

public final class UIKitMermaidWebRenderer: MermaidDiagramRenderer, @unchecked Sendable {
    public static let renderDidChangeNotification = Notification.Name(
        "MarkdownEngineDiagrams.UIKitMermaidWebRenderer.renderDidChange"
    )

    private let fallback: UIKitMermaidPlaceholderRenderer
    private let scale: CGFloat?
    private let cacheLock = NSLock()
    private var cache: [MermaidRenderCacheKey: CacheEntry] = [:]
    private var revision = 0

    public init(
        fallback: UIKitMermaidPlaceholderRenderer = UIKitMermaidPlaceholderRenderer(),
        scale: CGFloat? = nil
    ) {
        self.fallback = fallback
        self.scale = scale
    }

    public var renderDidChangeNotification: Notification.Name? {
        Self.renderDidChangeNotification
    }

    public func fingerprint() -> AnyHashable {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return RendererFingerprint(providerID: ObjectIdentifier(self), revision: revision)
    }

    public func render(diagram: MermaidDiagramRequest, theme: UIKitTheme) -> UIKitMermaidRenderResult? {
        let renderTheme = MermaidRenderTheme(theme: theme)
        let renderScale = scale ?? UIScreen.main.scale
        let key = MermaidRenderCacheKey(
            source: diagram.source,
            language: diagram.language,
            theme: renderTheme,
            scale: renderScale
        )

        cacheLock.lock()
        switch cache[key] {
        case .loaded(let result):
            cacheLock.unlock()
            return result
        case .loading, .failed:
            cacheLock.unlock()
            return fallback.render(diagram: diagram, theme: theme)
        case nil:
            cache[key] = .loading
            cacheLock.unlock()
            startRender(diagram: diagram, key: key, theme: renderTheme, scale: renderScale)
            return fallback.render(diagram: diagram, theme: theme)
        }
    }

    private func startRender(
        diagram: MermaidDiagramRequest,
        key: MermaidRenderCacheKey,
        theme: MermaidRenderTheme,
        scale: CGFloat
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result: UIKitMermaidRenderResult
                switch diagram.kind {
                case .mermaid, .custom:
                    let rendered = try await MermaidWebRenderer.shared.render(
                        source: diagram.source,
                        theme: theme,
                        scale: scale
                    )
                    guard let image = UIImage(data: rendered.pngData) else {
                        throw MermaidRenderError.imageDecodingFailed
                    }
                    result = UIKitMermaidRenderResult(image: image, size: rendered.size)
                case .flowchart, .sequence:
                    let svg = try MarkdownDiagramWebSVGRenderer().renderSVG(
                        request: diagram,
                        theme: MarkdownHTMLRenderTheme(mermaidTheme: theme)
                    )
                    let rendered = try await SVGSnapshotRenderer.render(svg: svg, scale: scale)
                    result = UIKitMermaidRenderResult(image: rendered.image, size: rendered.size)
                }
                self.store(.loaded(result), for: key)
            } catch {
                self.store(.failed, for: key)
            }
        }
    }

    private func store(_ entry: CacheEntry, for key: MermaidRenderCacheKey) {
        cacheLock.lock()
        cache[key] = entry
        revision += 1
        cacheLock.unlock()

        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: Self.renderDidChangeNotification,
                object: self,
                userInfo: ["key": key]
            )
        }
    }

    private enum CacheEntry {
        case loading
        case loaded(UIKitMermaidRenderResult)
        case failed
    }

    private struct RendererFingerprint: Hashable {
        let providerID: ObjectIdentifier
        let revision: Int
    }
}

private extension MermaidRenderTheme {
    init(theme: UIKitTheme) {
        self = theme.bodyText.prefersDarkMermaidTheme ? .dark : .default
    }
}

private extension MarkdownHTMLRenderTheme {
    init(mermaidTheme: MermaidRenderTheme) {
        switch mermaidTheme {
        case .default:
            self = .default
        case .dark:
            self = .dark
        }
    }
}

@MainActor
private final class SVGSnapshotRenderer: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?

    static func render(svg: String, scale: CGFloat) async throws -> (image: UIImage, size: CGSize) {
        let renderer = SVGSnapshotRenderer()
        return try await renderer.render(svg: svg, scale: scale)
    }

    private func render(svg: String, scale: CGFloat) async throws -> (image: UIImage, size: CGSize) {
        let size = Self.svgSize(svg)
        let webView = WKWebView(frame: CGRect(origin: .zero, size: size))
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html,body{margin:0;padding:0;background:transparent;overflow:hidden;}
        svg{width:\(size.width)px;height:\(size.height)px;display:block;}
        </style></head><body>\(svg)</body></html>
        """
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.continuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(origin: .zero, size: size)
        return try await withCheckedThrowingContinuation { continuation in
            webView.takeSnapshot(with: configuration) { image, error in
                if let image {
                    continuation.resume(returning: (image, size))
                } else {
                    continuation.resume(throwing: error ?? MermaidRenderError.imageDecodingFailed)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    private static func svgSize(_ svg: String) -> CGSize {
        let nsSVG = svg as NSString
        let viewBoxRegex = try! NSRegularExpression(
            pattern: #"viewBox\s*=\s*["']\s*[-0-9.]+\s+[-0-9.]+\s+([0-9.]+)\s+([0-9.]+)\s*["']"#,
            options: [.caseInsensitive]
        )
        if let match = viewBoxRegex.firstMatch(in: svg, range: NSRange(location: 0, length: nsSVG.length)),
           match.range(at: 1).location != NSNotFound,
           match.range(at: 2).location != NSNotFound,
           let width = Double(nsSVG.substring(with: match.range(at: 1))),
           let height = Double(nsSVG.substring(with: match.range(at: 2))) {
            return CGSize(width: min(max(width, 160), 900), height: min(max(height, 120), 1200))
        }
        return CGSize(width: 560, height: 320)
    }
}

private extension UIColor {
    var prefersDarkMermaidTheme: Bool {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return false
        }
        let luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
        return luminance > 0.62
    }
}
#endif
