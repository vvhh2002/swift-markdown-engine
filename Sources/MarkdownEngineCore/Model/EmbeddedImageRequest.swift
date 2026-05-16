//
//  EmbeddedImageRequest.swift
//  MarkdownEngineCore
//

import CoreGraphics
import Foundation

/// Platform-neutral description of an `![[...]]` image embed reference.
public struct EmbeddedImageRequest: Sendable, Equatable {
    /// Display name of the embed (the part before any `|`).
    public let name: String
    /// Optional explicit identifier supplied as `![[name|id]]`.
    public let id: String?
    /// Optional explicit width supplied as `![[name|...|width]]`.
    public let requestedWidth: CGFloat?

    public init(name: String, id: String? = nil, requestedWidth: CGFloat? = nil) {
        self.name = name
        self.id = id
        self.requestedWidth = requestedWidth
    }
}
