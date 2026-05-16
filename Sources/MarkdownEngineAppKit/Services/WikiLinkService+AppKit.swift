//
//  WikiLinkService+AppKit.swift
//  MarkdownEngineAppKit
//
//  AppKit-specific adapters for the core wiki-link transformer.
//

import AppKit
import Foundation
import MarkdownEngineCore

public extension WikiLinkService {
    /// Convert display form `[[Name]]` back into storage form `[[Name|<id>]]`,
    /// preferring ids read from the live text storage's `.wikiLinkID`
    /// attribute and falling back to `existingMetadata`.
    static func makeStorageState(
        from displayText: String,
        existingMetadata: [RangeKey: LinkMetadata],
        textStorage: NSTextStorage?
    ) -> (storage: String, metadata: [RangeKey: LinkMetadata]) {
        makeStorageState(
            from: displayText,
            existingMetadata: existingMetadata,
            storedIdentifierProvider: { contentRange in
                guard contentRange.length > 0 else { return nil }
                return textStorage?.attribute(.wikiLinkID, at: contentRange.location, effectiveRange: nil) as? String
            }
        )
    }

    /// Resolve a clicked link's opaque id by reading the `.wikiLinkID`
    /// attribute under the caret, falling back to the link's display string
    /// if the attribute is missing.
    static func resolveIdentifier(link: Any, textView: NSTextView, at charIndex: Int) -> String? {
        if let idAttr = textView.textStorage?.attribute(.wikiLinkID, at: charIndex, effectiveRange: nil) as? String {
            return idAttr
        }
        if let name = link as? String {
            return name
        }
        return nil
    }
}
