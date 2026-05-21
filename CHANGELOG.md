# Changelog

All notable changes to swift-markdown-engine are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- **Breaking**: The editor's enclosing scroll view no longer applies a
  hard-coded `top: 55.4` content inset. The default is now `0` on every
  edge, matching the most common embedding case where the editor fills
  its container exactly. Embedders that previously relied on the engine
  reserving header space (e.g. for a translucent toolbar) must opt in
  explicitly:

  ```swift
  var config = MarkdownEditorConfiguration.default
  config.safeAreaInsets = SafeAreaInsets(top: 55.4)
  ```

  UIKit embedders set the same platform-neutral knob through
  `config.core.safeAreaInsets`.
- Improved editor responsiveness for ordinary typing and selection changes.
  AppKit and UIKit now keep parsed-document ownership in Core, reuse
  `MarkdownParsedDocument` snapshots across selection-derived state, table
  toolbar state, and token helper queries, and avoid platform-owned parsed
  document caches.
- AppKit WYSIWYG input now defaults to scoped restyling for normal edits
  instead of falling back to whole-document styling unless a structural display
  refresh is required.

### Added
- `SafeAreaInsets` struct exposing `top` / `leading` / `trailing` / `bottom`
  inset knobs. AppKit exposes it as
  `MarkdownEditorConfiguration.safeAreaInsets`; UIKit exposes it through
  `MarkdownEditorConfiguration.core.safeAreaInsets`.
- `MarkdownEngineDiagrams` product with AppKit/UIKit Mermaid placeholder
  renderers.
- `MarkdownCompletionProvider` and no-op completion service for platform
  completion hooks.

### Fixed
- `NativeTextViewWrapper` now applies its initial styling pass even when
  the bound text starts at its final value (e.g. supplied as a SwiftUI
  `@State` initializer). Previously the editor would render the raw
  Markdown source until the user clicked into the document, because the
  coordinator's `lastSyncedText` already matched the bound text at first
  `updateNSView`. The early-return now also requires `didInitialFormatting`
  to be true, which only flips after the first styling pass completes.
- Selection context, task checkbox availability, table availability, and
  legacy tokenizer image/reference helpers no longer force repeat Markdown
  parses when a current parsed document is already available.
- The parsed-document memo no longer compares full token arrays on the
  token-backed parse path; it now reuses recently parsed documents by source
  text.

### Added
- Initial public API surface:
  - `NativeTextViewWrapper` — SwiftUI bridge for the AppKit-backed editor
  - `NativeUITextViewWrapper` — SwiftUI bridge for the UIKit-backed editor
  - `MarkdownEditor` — unified SwiftUI facade that selects AppKit or UIKit by
    platform
  - `MarkdownEditorConfiguration` — every spacing / sizing / behavior knob
  - `MarkdownEditorTheme` — color palette, defaults to system colors
  - `MarkdownEditorServices` — container for editor services
  - Service protocols: `WikiLinkResolver`, `EmbeddedImageProvider`,
    `SyntaxHighlighter` / `SyntaxHighlightingService`, `LatexRenderer`,
    `MermaidDiagramRenderer`, `MarkdownCompletionProvider`
  - No-op default implementations: `NoOpWikiLinkResolver`,
    `NoOpEmbeddedImageProvider`, `PlainTextSyntaxHighlighter`,
    `NoOpSyntaxHighlightingService`, `NoOpLatexRenderer`,
    `NoOpMermaidDiagramRenderer`, `NoOpMarkdownCompletionProvider`
  - `WikiLinkService` — bidirectional storage / display roundtrip helper
  - `PasteboardImageReader` — pasteboard image inspection helpers
  - Selection / replacement value types: `WikiLinkSelection`,
    `InlineSelectionState`, `InlineReplacementRequest`, `CodeBlockSelection`
  - `CodeBlockButton` — drop-in copy button overlay
- DocC documentation catalog with landing page and topic groups
- Triple-slash documentation comments on the full public API surface

[Unreleased]: https://github.com/nodes-app/swift-markdown-engine/compare/HEAD
