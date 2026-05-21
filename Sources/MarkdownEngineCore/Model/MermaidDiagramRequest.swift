//
//  MermaidDiagramRequest.swift
//  MarkdownEngineCore
//
//  Platform-neutral Mermaid diagram payload.
//

import Foundation

public enum MarkdownDiagramKind: Sendable, Equatable, Hashable {
    case mermaid
    case flowchart
    case sequence
    case custom(String)

    public init(language: String) {
        switch language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mermaid", "mmd":
            self = .mermaid
        case "flow", "flowchart":
            self = .flowchart
        case "sequence", "seq":
            self = .sequence
        case let normalized where !normalized.isEmpty:
            self = .custom(normalized)
        default:
            self = .mermaid
        }
    }
}

public struct MermaidDiagramRequest: Sendable, Equatable, Hashable {
    public let source: String
    public let language: String
    public let kind: MarkdownDiagramKind

    public init(source: String, language: String = "mermaid", kind: MarkdownDiagramKind? = nil) {
        self.source = source
        self.language = language
        self.kind = kind ?? MarkdownDiagramKind(language: language)
    }
}

public typealias MarkdownDiagramRequest = MermaidDiagramRequest
