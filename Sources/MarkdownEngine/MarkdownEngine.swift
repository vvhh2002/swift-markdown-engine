//
//  MarkdownEngine.swift
//  MarkdownEngine
//
//  Compatibility module preserving the original macOS import surface.
//

@_exported import MarkdownEngineCore

#if canImport(AppKit)
@_exported import MarkdownEngineAppKit
#elseif canImport(UIKit)
@_exported import MarkdownEngineUIKit
#endif
