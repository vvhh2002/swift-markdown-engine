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

    public init(
        altText: String,
        source: String,
        title: String? = nil,
        referenceID: String? = nil
    ) {
        self.altText = altText
        self.source = source
        self.title = title
        self.referenceID = referenceID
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
