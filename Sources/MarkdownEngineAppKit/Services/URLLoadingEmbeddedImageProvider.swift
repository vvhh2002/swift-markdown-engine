//
//  URLLoadingEmbeddedImageProvider.swift
//  MarkdownEngine
//

import AppKit
import Foundation
import MarkdownEngineCore

/// Loads Markdown images from file and remote URLs for AppKit renderers.
///
/// The provider is intentionally opt-in. Embedders that want URL-backed
/// standard Markdown images can inject this into ``MarkdownEditorServices``.
public final class URLLoadingEmbeddedImageProvider: EmbeddedImageProvider, @unchecked Sendable {
    public typealias DataLoader = @Sendable (URL) -> Data?
    public typealias AsyncDataLoader = @Sendable (URL, @escaping @Sendable (Data?) -> Void) -> Void

    public static let imageDidChangeNotification = Notification.Name(
        "MarkdownEngineAppKit.URLLoadingEmbeddedImageProvider.imageDidChange"
    )

    private let baseURL: URL?
    private let pathResolver: any MarkdownImagePathResolver
    private let loadingMode: LoadingMode
    private let cacheLock = NSLock()
    private var cache: [String: CacheEntry] = [:]
    private var revision = 0

    public init(
        baseURL: URL? = nil,
        pathResolver: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver()
    ) {
        self.baseURL = baseURL
        self.pathResolver = pathResolver
        self.loadingMode = .asynchronous(Self.defaultAsyncDataLoader)
    }

    public init(
        baseURL: URL? = nil,
        pathResolver: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver(),
        asyncDataLoader: @escaping AsyncDataLoader
    ) {
        self.baseURL = baseURL
        self.pathResolver = pathResolver
        self.loadingMode = .asynchronous(asyncDataLoader)
    }

    @available(*, deprecated, message: "Use init(baseURL:asyncDataLoader:) for remote URLs to avoid blocking the main thread.")
    public init(
        baseURL: URL? = nil,
        pathResolver: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver(),
        dataLoader: @escaping DataLoader
    ) {
        self.baseURL = baseURL
        self.pathResolver = pathResolver
        self.loadingMode = .synchronous(dataLoader)
    }

    public func image(for reference: EmbeddedImageRequest) -> NSImage? {
        image(forSource: reference.name)
    }

    public func image(for reference: MarkdownImageRequest) -> NSImage? {
        if let resolved = pathResolver.resolveImagePath(MarkdownImagePathContext(
            request: reference,
            baseURL: baseURL
        )) {
            return image(forURL: resolved.url)
        }
        return image(forSource: reference.resolvedSource)
    }

    public func fingerprint() -> AnyHashable {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return ProviderFingerprint(providerID: ObjectIdentifier(self), revision: revision)
    }

    public var imageDidChangeNotification: Notification.Name? {
        Self.imageDidChangeNotification
    }

    private func image(forSource source: String) -> NSImage? {
        guard let url = Self.makeURL(from: source, baseURL: baseURL) else {
            return nil
        }
        return image(forURL: url)
    }

    private func image(forURL url: URL) -> NSImage? {
        let cacheKey = url.absoluteString
        cacheLock.lock()
        if let cached = cache[cacheKey]?.image {
            cacheLock.unlock()
            return cached
        }
        if cache[cacheKey]?.isLoading == true {
            cacheLock.unlock()
            return nil
        }
        if !url.isFileURL, loadingMode.isAsynchronous {
            cache[cacheKey] = .loading
            cacheLock.unlock()
            startAsynchronousLoad(url: url, cacheKey: cacheKey)
            cacheLock.lock()
            let image = cache[cacheKey]?.image
            cacheLock.unlock()
            return image
        }
        cacheLock.unlock()

        guard let data = synchronousData(for: url),
              let image = NSImage(data: data) else {
            return nil
        }

        cacheLock.lock()
        cache[cacheKey] = .loaded(image)
        revision += 1
        cacheLock.unlock()
        return image
    }

    private func synchronousData(for url: URL) -> Data? {
        switch loadingMode {
        case .synchronous(let dataLoader):
            return dataLoader(url)
        case .asynchronous:
            return try? Data(contentsOf: url)
        }
    }

    private func startAsynchronousLoad(url: URL, cacheKey: String) {
        guard case .asynchronous(let asyncDataLoader) = loadingMode else { return }
        asyncDataLoader(url) { [weak self] data in
            guard let self else { return }
            guard let data,
                  let image = NSImage(data: data) else {
                self.cacheLock.lock()
                self.cache[cacheKey] = .failed
                self.cacheLock.unlock()
                return
            }

            self.cacheLock.lock()
            self.cache[cacheKey] = .loaded(image)
            self.revision += 1
            self.cacheLock.unlock()

            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: Self.imageDidChangeNotification,
                    object: self,
                    userInfo: ["url": url]
                )
            }
        }
    }

    private static let defaultAsyncDataLoader: AsyncDataLoader = { url, completion in
        let task = URLSession.shared.dataTask(with: url) { data, response, error in
            guard error == nil else {
                completion(nil)
                return
            }
            if let httpResponse = response as? HTTPURLResponse,
               !(200..<300).contains(httpResponse.statusCode) {
                completion(nil)
                return
            }
            completion(data)
        }
        task.resume()
    }

    static func makeURL(from source: String, baseURL: URL?) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let absoluteURL = URL(string: trimmed), absoluteURL.scheme != nil {
            return absoluteURL
        }

        if let baseURL,
           let relativeURL = URL(string: trimmed, relativeTo: baseURL) {
            return relativeURL.absoluteURL
        }

        let expandedPath = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expandedPath)
    }

    private enum LoadingMode {
        case synchronous(DataLoader)
        case asynchronous(AsyncDataLoader)

        var isAsynchronous: Bool {
            if case .asynchronous = self { return true }
            return false
        }
    }

    private enum CacheEntry {
        case loading
        case loaded(NSImage)
        case failed

        var image: NSImage? {
            if case .loaded(let image) = self { return image }
            return nil
        }

        var isLoading: Bool {
            if case .loading = self { return true }
            return false
        }
    }

    private struct ProviderFingerprint: Hashable {
        let providerID: ObjectIdentifier
        let revision: Int
    }
}
