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

    private let baseURL: URL?
    private let dataLoader: DataLoader
    private let cacheLock = NSLock()
    private var cache: [String: NSImage] = [:]

    public init(
        baseURL: URL? = nil,
        dataLoader: @escaping DataLoader = { url in try? Data(contentsOf: url) }
    ) {
        self.baseURL = baseURL
        self.dataLoader = dataLoader
    }

    public func image(for reference: EmbeddedImageRequest) -> NSImage? {
        image(forSource: reference.name)
    }

    public func image(for reference: MarkdownImageRequest) -> NSImage? {
        image(forSource: reference.source)
    }

    public func fingerprint() -> AnyHashable {
        ObjectIdentifier(self)
    }

    private func image(forSource source: String) -> NSImage? {
        guard let url = Self.makeURL(from: source, baseURL: baseURL) else {
            return nil
        }

        let cacheKey = url.absoluteString
        cacheLock.lock()
        if let cached = cache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let data = dataLoader(url),
              let image = NSImage(data: data) else {
            return nil
        }

        cacheLock.lock()
        cache[cacheKey] = image
        cacheLock.unlock()
        return image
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
}
