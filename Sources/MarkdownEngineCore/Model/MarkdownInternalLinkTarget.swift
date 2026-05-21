//
//  MarkdownInternalLinkTarget.swift
//  MarkdownEngineCore
//
//  Platform-neutral URL representation for heading-anchor navigation.
//

import Foundation

public enum MarkdownInternalLinkTarget {
    public static let scheme = "markdownengine-heading"

    public static func url(for destination: String) -> URL? {
        guard let fragment = fragment(from: destination) else { return nil }
        let encoded = fragment.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? fragment
        return URL(string: "\(scheme)://\(encoded)")
    }

    public static func destination(from url: URL) -> String? {
        guard url.scheme == scheme,
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        let decoded = host.removingPercentEncoding ?? host
        return decoded.isEmpty ? nil : "#\(decoded)"
    }

    public static func fragment(from destination: String) -> String? {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#"), trimmed.count > 1 else { return nil }
        let rawFragment = String(trimmed.dropFirst())
        let decoded = rawFragment.removingPercentEncoding ?? rawFragment
        let fragment = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return fragment.isEmpty ? nil : fragment
    }
}
