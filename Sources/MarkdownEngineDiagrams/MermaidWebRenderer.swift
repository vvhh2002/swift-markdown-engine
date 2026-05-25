//
//  MermaidWebRenderer.swift
//  MarkdownEngineDiagrams
//
//  Offline WKWebView-backed Mermaid renderer.
//

import CoreGraphics
import Foundation
import WebKit

public enum MermaidRenderTheme: String, Sendable, Hashable {
    case `default`
    case dark
}

public enum MermaidRenderError: LocalizedError, Sendable {
    case missingResources
    case rendererUnavailable
    case unexpectedResult
    case imageDecodingFailed
    case timeout
    case rendererFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingResources:
            return "Bundled Mermaid renderer resources are missing."
        case .rendererUnavailable:
            return "The Mermaid renderer is unavailable."
        case .unexpectedResult:
            return "The Mermaid renderer returned an unexpected result."
        case .imageDecodingFailed:
            return "The Mermaid renderer produced image data that could not be decoded."
        case .timeout:
            return "Timed out while rendering the Mermaid diagram."
        case .rendererFailed(let message):
            return message
        }
    }
}

public struct MermaidRenderCacheKey: Sendable, Hashable {
    public let source: String
    public let language: String
    public let theme: MermaidRenderTheme
    public let scale: Int

    public init(
        source: String,
        language: String,
        theme: MermaidRenderTheme,
        scale: CGFloat
    ) {
        self.source = source
        self.language = language
        self.theme = theme
        self.scale = Int((max(1, scale) * 100).rounded())
    }
}

public struct MermaidWebRenderResult: Sendable {
    public let svg: String
    public let pngData: Data
    public let size: CGSize

    public init(svg: String, pngData: Data, size: CGSize) {
        self.svg = svg
        self.pngData = pngData
        self.size = size
    }
}

@MainActor
public final class MermaidWebRenderer: NSObject, WKNavigationDelegate {
    public static let shared = MermaidWebRenderer()

    private var webView: WKWebView?
    private var isReady = false
    private var isLoading = false
    private var loadContinuations: [CheckedContinuation<Void, Error>] = []

    public override init() {
        super.init()
    }

    public func render(
        source: String,
        theme: MermaidRenderTheme = .default,
        scale: CGFloat = 2
    ) async throws -> MermaidWebRenderResult {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MermaidRenderError.unexpectedResult
        }

        try await ensureRendererLoaded()

        guard let webView else {
            throw MermaidRenderError.rendererUnavailable
        }

        let result = try await webView.callAsyncJavaScript(
            """
            return await window.mermaidRenderer.render(source, themeName, scale);
            """,
            arguments: [
                "source": source,
                "themeName": theme.rawValue,
                "scale": Double(max(1, scale))
            ],
            in: nil,
            contentWorld: .page
        )

        return try Self.decodeRenderResult(result)
    }

    public nonisolated static func renderSynchronously(
        source: String,
        theme: MermaidRenderTheme = .default,
        scale: CGFloat = 2,
        timeout: TimeInterval = 5
    ) throws -> MermaidWebRenderResult {
        let box = MermaidWebRendererSyncBox()

        Task { @MainActor in
            do {
                let rendered = try await MermaidWebRenderer.shared.render(
                    source: source,
                    theme: theme,
                    scale: scale
                )
                box.complete(.success(rendered))
            } catch {
                box.complete(.failure(error))
            }
        }

        guard box.wait(timeout: timeout) else {
            throw MermaidRenderError.timeout
        }

        return try box.result().get()
    }

    private func ensureRendererLoaded() async throws {
        if isReady {
            return
        }

        if isLoading {
            try await withCheckedThrowingContinuation { continuation in
                loadContinuations.append(continuation)
            }
            return
        }

        if webView == nil {
            webView = makeWebView()
        }

        guard let webView,
              let htmlURL = MermaidRendererResources.htmlURL else {
            throw MermaidRenderError.missingResources
        }

        try await withCheckedThrowingContinuation { continuation in
            isLoading = true
            loadContinuations.append(continuation)
            let directoryURL = htmlURL.deletingLastPathComponent()
            webView.loadFileURL(htmlURL, allowingReadAccessTo: directoryURL)
        }
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        return webView
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        finishLoading(with: .success(()))
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoading(with: .failure(error))
    }

    public func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        finishLoading(with: .failure(error))
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        if url.isFileURL || url.scheme == "about" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    private func finishLoading(with result: Result<Void, Error>) {
        isLoading = false
        let continuations = loadContinuations
        loadContinuations.removeAll()

        for continuation in continuations {
            switch result {
            case .success:
                continuation.resume()
            case .failure(let error):
                continuation.resume(throwing: error)
            }
        }
    }

    private static func decodeRenderResult(_ result: Any?) throws -> MermaidWebRenderResult {
        let payload: [String: Any]?
        if let dictionary = result as? [String: Any] {
            payload = dictionary
        } else if let dictionary = result as? NSDictionary {
            payload = dictionary as? [String: Any]
        } else {
            payload = nil
        }

        guard let payload,
              let svg = payload["svg"] as? String,
              svg.contains("<svg"),
              let dataURL = payload["pngDataURL"] as? String,
              let width = numericValue(payload["width"]),
              let height = numericValue(payload["height"]) else {
            throw MermaidRenderError.unexpectedResult
        }

        return MermaidWebRenderResult(
            svg: svg,
            pngData: try pngData(from: dataURL),
            size: CGSize(width: width, height: height)
        )
    }

    private static func numericValue(_ value: Any?) -> CGFloat? {
        switch value {
        case let number as NSNumber:
            return CGFloat(truncating: number)
        case let double as Double:
            return CGFloat(double)
        case let int as Int:
            return CGFloat(int)
        case let string as String:
            guard let double = Double(string) else { return nil }
            return CGFloat(double)
        default:
            return nil
        }
    }

    private static func pngData(from dataURL: String) throws -> Data {
        guard let commaIndex = dataURL.firstIndex(of: ",") else {
            throw MermaidRenderError.unexpectedResult
        }

        let metadata = dataURL[..<commaIndex].lowercased()
        guard metadata.contains("image/png"), metadata.contains("base64") else {
            throw MermaidRenderError.unexpectedResult
        }

        let base64 = String(dataURL[dataURL.index(after: commaIndex)...])
        guard let data = Data(base64Encoded: base64), !data.isEmpty else {
            throw MermaidRenderError.imageDecodingFailed
        }
        return data
    }
}

private final class MermaidWebRendererSyncBox: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var storedResult: Result<MermaidWebRenderResult, Error>?

    func complete(_ result: Result<MermaidWebRenderResult, Error>) {
        lock.lock()
        storedResult = result
        lock.unlock()
        semaphore.signal()
    }

    func wait(timeout: TimeInterval) -> Bool {
        if Thread.isMainThread {
            let deadline = Date(timeIntervalSinceNow: timeout)
            while Date() < deadline {
                lock.lock()
                let isComplete = storedResult != nil
                lock.unlock()
                if isComplete {
                    return true
                }
                RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            }
            return false
        }

        return semaphore.wait(timeout: .now() + timeout) == .success
    }

    func result() -> Result<MermaidWebRenderResult, Error> {
        lock.lock()
        defer { lock.unlock() }
        return storedResult ?? .failure(MermaidRenderError.timeout)
    }
}

private enum MermaidRendererResources {
    static var htmlURL: URL? {
        Bundle.module.url(
            forResource: "mermaid-renderer",
            withExtension: "html",
            subdirectory: "MermaidRenderer"
        ) ?? Bundle.module.url(forResource: "mermaid-renderer", withExtension: "html")
    }
}
