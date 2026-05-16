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

    public init?(content: String) {
        let parts = content
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard let name = parts.first, !name.isEmpty else { return nil }

        var parsedID: String?
        var parsedWidth: CGFloat?
        for part in parts.dropFirst() where !part.isEmpty {
            if parsedID == nil, UUID(uuidString: part) != nil {
                parsedID = part
                continue
            }
            if parsedWidth == nil, let value = Double(part), value > 0 {
                parsedWidth = CGFloat(value)
            }
        }

        self.init(name: name, id: parsedID, requestedWidth: parsedWidth)
    }
}
