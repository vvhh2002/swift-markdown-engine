//
//  MarkdownImageRequest.swift
//  MarkdownEngineCore
//
//  Platform-neutral description of standard Markdown images.
//

import Foundation

public struct MarkdownImageRequest: Sendable, Equatable {
    public let altText: String
    public let source: String
    public let title: String?
    public let referenceID: String?
    public let frontMatter: MarkdownFrontMatter?
    public let documentURL: URL?

    public init(
        altText: String,
        source: String,
        title: String? = nil,
        referenceID: String? = nil,
        frontMatter: MarkdownFrontMatter? = nil,
        documentURL: URL? = nil
    ) {
        self.altText = altText
        self.source = source
        self.title = title
        self.referenceID = referenceID
        self.frontMatter = frontMatter
        self.documentURL = documentURL
    }

    public var typoraRootURL: String? {
        frontMatter?.typoraRootURL
    }

    public var typoraCopyImagesTo: String? {
        frontMatter?.typoraCopyImagesTo
    }

    public var typoraRootResolvedSource: String? {
        Self.sourceByApplyingTyporaRootURL(source: source, rootURL: typoraRootURL)
    }

    public var preferredSource: String {
        typoraRootResolvedSource ?? source
    }

    public var documentRelativeResolvedSource: String? {
        guard typoraRootResolvedSource == nil else { return nil }
        return Self.sourceByResolvingDocumentRelativePath(source: source, documentURL: documentURL)
    }

    public var resolvedSource: String {
        MarkdownDefaultImagePathResolver()
            .resolveImagePath(MarkdownImagePathContext(request: self))?
            .source ?? preferredSource
    }

    public func withDocumentURL(_ documentURL: URL?) -> MarkdownImageRequest {
        MarkdownImageRequest(
            altText: altText,
            source: source,
            title: title,
            referenceID: referenceID,
            frontMatter: frontMatter,
            documentURL: documentURL
        )
    }

    public static func sourceByApplyingTyporaRootURL(source: String, rootURL: String?) -> String? {
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedSource.hasPrefix("/"),
              !trimmedSource.hasPrefix("//"),
              !hasURLScheme(trimmedSource),
              let rootURL = rootURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rootURL.isEmpty else {
            return nil
        }

        let relativePath = String(trimmedSource.drop { $0 == "/" })
        guard !relativePath.isEmpty else { return nil }

        if let root = URL(string: rootURL), root.scheme != nil {
            return appendingPathComponents(relativePath, to: root).absoluteString
        }

        if rootURL.hasPrefix("/") || rootURL.hasPrefix("~") {
            let expandedRoot = (rootURL as NSString).expandingTildeInPath
            return appendingPathComponents(relativePath, to: URL(fileURLWithPath: expandedRoot)).absoluteString
        }

        return rootURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + relativePath
    }

    public static func sourceByResolvingDocumentRelativePath(source: String, documentURL: URL?) -> String? {
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let documentURL,
              !trimmedSource.isEmpty,
              !trimmedSource.hasPrefix("/"),
              !trimmedSource.hasPrefix("~"),
              !hasURLScheme(trimmedSource) else {
            return nil
        }

        let baseURL = documentURL.hasDirectoryPath ? documentURL : documentURL.deletingLastPathComponent()
        if baseURL.isFileURL {
            return URL(fileURLWithPath: trimmedSource, relativeTo: baseURL)
                .standardizedFileURL
                .absoluteString
        }

        return URL(string: trimmedSource, relativeTo: baseURL)?.absoluteURL.absoluteString
    }

    private static func appendingPathComponents(_ path: String, to baseURL: URL) -> URL {
        path.split(separator: "/").reduce(baseURL) { url, component in
            url.appendingPathComponent(String(component))
        }
    }

    private static func hasURLScheme(_ source: String) -> Bool {
        source.range(
            of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#,
            options: .regularExpression
        ) != nil
    }
}

public struct MarkdownImagePathContext: Sendable, Equatable {
    public let request: MarkdownImageRequest
    public let baseURL: URL?

    public init(request: MarkdownImageRequest, baseURL: URL? = nil) {
        self.request = request
        self.baseURL = baseURL
    }

    public var source: String { request.source }
    public var documentURL: URL? { request.documentURL }
    public var typoraRootURL: String? { request.typoraRootURL }
    public var typoraCopyImagesTo: String? { request.typoraCopyImagesTo }
}

public struct MarkdownResolvedImagePath: Sendable, Equatable {
    public let source: String
    public let url: URL

    public init(source: String, url: URL) {
        self.source = source
        self.url = url
    }
}

public protocol MarkdownImagePathResolver: Sendable {
    func resolveImagePath(_ context: MarkdownImagePathContext) -> MarkdownResolvedImagePath?
}

public struct MarkdownDefaultImagePathResolver: MarkdownImagePathResolver {
    public init() {}

    public func resolveImagePath(_ context: MarkdownImagePathContext) -> MarkdownResolvedImagePath? {
        let request = context.request
        let preferredSource = request.preferredSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preferredSource.isEmpty else { return nil }

        if let absoluteURL = URL(string: preferredSource), absoluteURL.scheme != nil {
            return MarkdownResolvedImagePath(source: absoluteURL.absoluteString, url: absoluteURL)
        }

        if let documentResolved = request.documentRelativeResolvedSource,
           let url = URL(string: documentResolved) {
            return MarkdownResolvedImagePath(source: documentResolved, url: url)
        }

        if let baseURL = context.baseURL,
           let relativeURL = URL(string: preferredSource, relativeTo: baseURL) {
            let url = relativeURL.absoluteURL
            return MarkdownResolvedImagePath(source: url.absoluteString, url: url)
        }

        let expandedPath = (preferredSource as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedPath)
        return MarkdownResolvedImagePath(source: url.absoluteString, url: url)
    }
}

public struct MarkdownLinkReferenceDefinition: Sendable, Equatable {
    public let id: String
    public let destination: String
    public let title: String?

    public init(id: String, destination: String, title: String? = nil) {
        self.id = id
        self.destination = destination
        self.title = title
    }
}
