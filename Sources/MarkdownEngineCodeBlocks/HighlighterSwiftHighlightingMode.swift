//
//  HighlighterSwiftHighlightingMode.swift
//  MarkdownEngineCodeBlocks
//
//  Controls whether HighlighterSwift work happens inline with styling or is
//  deferred onto the bridge's private queue.
//

import Foundation

public enum HighlighterSwiftHighlightingMode: Sendable, Equatable {
    /// Compute token colors during the current styling pass.
    case synchronous

    /// Return cached token colors immediately, schedule cache misses outside
    /// the current styling pass, and notify the editor when a result is ready.
    case asynchronous
}
