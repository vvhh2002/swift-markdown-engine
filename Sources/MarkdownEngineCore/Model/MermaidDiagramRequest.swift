//
//  MermaidDiagramRequest.swift
//  MarkdownEngineCore
//
//  Platform-neutral Mermaid diagram payload.
//

import Foundation

public struct MermaidDiagramRequest: Sendable, Equatable, Hashable {
    public let source: String
    public let language: String

    public init(source: String, language: String = "mermaid") {
        self.source = source
        self.language = language
    }
}
