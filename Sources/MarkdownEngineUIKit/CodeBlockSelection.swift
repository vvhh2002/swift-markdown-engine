//
//  CodeBlockSelection.swift
//  MarkdownEngineUIKit
//
//  UIKit-facing code block overlay model.
//

#if canImport(UIKit)
import Foundation
import CoreGraphics

/// Position and content of a single fenced code block currently visible in
/// the editor.
public struct CodeBlockSelection: Identifiable, Sendable {
    /// Index of the source token, stable for as long as the block exists.
    public let id: Int
    /// Frame of the rendered code block in the text view's coordinate space.
    public let rect: CGRect
    /// Language tag declared after the opening fence.
    public let language: String?
    /// Plain text content of the block, suitable for putting on the pasteboard.
    public let code: String

    public init(id: Int, rect: CGRect, language: String?, code: String) {
        self.id = id
        self.rect = rect
        self.language = language
        self.code = code
    }
}
#endif
