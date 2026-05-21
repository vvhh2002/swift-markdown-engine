# MarkdownEngine

[![Swift 5.9](https://img.shields.io/badge/Swift-5.9+-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms macOS 14+ / iOS 16+](https://img.shields.io/badge/Platforms-macOS%2014%2B%20%2F%20iOS%2016%2B-lightgrey)](https://developer.apple.com/)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-yellow.svg)](LICENSE)
[![CI](https://github.com/nodes-app/swift-markdown-engine/actions/workflows/ci.yml/badge.svg)](https://github.com/nodes-app/swift-markdown-engine/actions/workflows/ci.yml)



<video src="https://github.com/user-attachments/assets/b61ed622-0e9a-4e91-9de5-9cd6c53752e5"
       autoplay loop muted playsinline
       width="100%">
</video>


A native Markdown editor engine split into a platform-neutral core plus
AppKit and UIKit adapters. The macOS adapter is built on TextKit 2 and bridged
to SwiftUI; the iOS/iPadOS adapter provides a TextKit 2 `UITextView` path for
live Markdown styling. Wiki-link support, fenced code blocks, semantic styling,
model-first editing transactions, and shared editing rules live in the core.

## Motivation

When we started building **[Nodes](https://nodes-web.com/#/)** a minimal, beautiful, and fast writing app for macOS, we thought the editor would be the easy part. We were wrong. None of the existing open-source options fit what we needed: a native editor we could drop straight into a Mac app. So we built it on top of TextKit 2. It [wasn't easy](https://blog.krzyzanowskim.com/2025/08/14/textkit-2-the-promised-land/), but the result holds up in production. We're sharing it because we wished something like this had existed when we started.

## Features

- **Live Markdown styling** — bold, italic, headings, lists, code, links,
  task checkboxes, horizontal rules
- **Wiki-style linking** with two-form storage / display roundtripping
  (`[[Name|<id>]]` ↔ `[[Name]]`)
- **Image embeds** — `![[Name]]` syntax, embedder supplies the bytes
- **LaTeX** — both block (`$$ … $$`) and inline (`$…$`), embedder supplies
  the renderer
- **Code blocks** with embedder-supplied syntax highlighting and overlayable
  copy buttons
- **Mermaid fenced blocks** with embedder-supplied rendering and bundled
  placeholder renderers
- **Tables** with shared editing rules, source reveal, and hierarchical
  platform toolbar/menu hooks
- **Source previews** for images, Mermaid, tables, raw HTML, and LaTeX while
  source remains visible, with labeled previews above or below code-styled
  source blocks
- **Typora sample syntax coverage** — YAML front matter, Setext headings,
  TOC/page-break markers, callouts, reference links, highlight/subscript/
  superscript, safe raw HTML/HTML entities/media placeholders, source
  previews, and heading outline links
- **TextKit 2** layout for accurate, modern text rendering
- **Model-first editing** with Core-owned transactions, undo/redo, display
  mapping, and IME composition state
- **Writing Tools** integration on macOS 15.1+
- **Comfortable bottom overscroll** so the caret never pins to the viewport
  edge while typing
- **Drag-select autoscroll boost** for long documents
- **Spelling & grammar** with code/LaTeX/wiki-link suppression

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/nodes-app/swift-markdown-engine", from: "0.1.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "MarkdownEngine", package: "swift-markdown-engine"),
        ]
    )
]
```

Or in Xcode: **File → Add Package Dependencies…** and paste the repo URL.

The package ships multiple library products — add only what you need:

| Product | Use when |
|---|---|
| `MarkdownEngineCore` | You want parser/token/style-plan/wiki-link/list-rule logic without AppKit or UIKit. |
| `MarkdownEngineAppKit` | You want the native macOS editor adapter directly. |
| `MarkdownEngineUIKit` | You want the iOS/iPadOS TextKit 2 `UITextView` adapter directly. |
| `MarkdownEngine` | You want the unified SwiftUI `MarkdownEditor` facade. Re-exports the AppKit adapter on macOS and the UIKit adapter on iOS/iPadOS. |
| `MarkdownEngineCodeBlocks` | You want the AppKit/UIKit HighlighterSwift bridges. Pulls in [HighlighterSwift](https://github.com/smittytone/HighlighterSwift) transitively. See [Customization → Code Blocks](#code-blocks). |
| `MarkdownEngineLatex` | You want the AppKit/UIKit SwiftMath bridges. Pulls in [SwiftMath](https://github.com/mgriebling/SwiftMath) transitively. See [Customization → LaTeX Rendering](#latex-rendering). |
| `MarkdownEngineDiagrams` | You want the AppKit/UIKit Mermaid placeholder renderers, or a reference for wiring your own renderer. |

## Quick Start

```swift
import SwiftUI
import MarkdownEngine

struct EditorScreen: View {
    @State private var text: String = "# Hello, *world*"

    var body: some View {
        MarkdownEditor(text: $text)
    }
}
```

That's it. See [Customization](#customization) below for syntax
highlighting, themes, wiki-link state, and more.

If you need the platform adapters directly, import `MarkdownEngineAppKit`
or `MarkdownEngineUIKit` and use `NativeTextViewWrapper` /
`NativeUITextViewWrapper`:

```swift
import SwiftUI
import MarkdownEngineAppKit

struct EditorScreen: View {
    @State private var text: String = "# Hello, *world*"

    var body: some View {
        NativeTextViewWrapper(text: $text)
    }
}
```

> **Displaying multiple editors?** Pass a stable, unique
> `documentId: "your-doc-id"` so undo history and pending replacements
> stay scoped to each editor instance.

## Customization

### Service Protocols

The engine talks to your app through service protocols, each with a
no-op default so you only implement what you actually need. AppKit and
UIKit use matching roles with platform-native image/theme types.

| Protocol | What you supply | Ready-made bridge / suggested library |
|---|---|---|
| `WikiLinkResolver` | Resolve a `[[Name]]` to a stable opaque id | (your data model) |
| `EmbeddedImageProvider` | Look up an `NSImage` / `UIImage` for `![[Name]]` | (your asset store) |
| `SyntaxHighlighter` / `SyntaxHighlightingService` | Highlight code blocks for a given language | **`HighlighterSwiftBridge`** / **`UIKitHighlighterSwiftBridge`** ([recommended](#code-blocks)) — built on [HighlighterSwift](https://github.com/smittytone/HighlighterSwift) |
| `LatexRenderer` | Render a LaTeX string to an `NSImage` / `UIImage` | **`SwiftMathBridge`** / **`UIKitSwiftMathBridge`** ([recommended](#latex-rendering)) — built on [SwiftMath](https://github.com/mgriebling/SwiftMath) |
| `MermaidDiagramRenderer` | Render Mermaid fenced blocks to an `NSImage` / `UIImage` | **`AppKitMermaidPlaceholderRenderer`** / **`UIKitMermaidPlaceholderRenderer`** provide lightweight placeholders; production apps normally supply a real renderer. |
| `MarkdownCompletionProvider` | Provide platform-neutral completion candidates | AppKit feeds native text completions; UIKit hosts can drive a custom candidate UI. |

Implement what you need and pass it through `MarkdownEditorServices`:

```swift
struct MyResolver: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        myIndex[displayName].map { WikiLinkResolution(id: $0, exists: true) }
    }
}

configuration.services = MarkdownEditorServices(
    wikiLinks: MyResolver()
    // images, syntaxHighlighter, latex, diagrams, completions omitted -> no-op defaults
)
```

Each protocol and its no-op default are documented in DocC.

### Code Blocks

**Recommended path: depend on the `MarkdownEngineCodeBlocks` product
and use the bundled HighlighterSwift bridge for your platform.** Rolling your own
`SyntaxHighlighter` has subtle footguns the bridge already handles —
line-height metrics across light/dark themes, appearance-change
observation, layout-pass timing, font name extraction from the theme,
and CSS-theme-derived background colors. Use the bundle unless you
specifically need a non-HighlighterSwift library.

```swift
import MarkdownEngineCodeBlocks

var configuration = MarkdownEditorConfiguration.default
#if os(macOS)
configuration.services = MarkdownEditorServices(
    syntaxHighlighter: HighlighterSwiftBridge(mode: .asynchronous)
)
#else
configuration.services = MarkdownEditorServices(
    syntaxHighlighter: UIKitHighlighterSwiftBridge(mode: .asynchronous)
)
#endif
```

The AppKit bridge auto-switches between `atom-one-light` and
`atom-one-dark` with system appearance. The UIKit bridge accepts the
same light/dark theme names and is updated from the host `UITextView`
trait collection so iPadOS color-appearance changes restyle code blocks.
Both bridges support synchronous highlighting or asynchronous cache-fill
highlighting. In async mode the first styling pass returns plain code-block
text, HighlighterSwift fills the bridge cache outside that pass, and the
editor restyles after the cache is populated. Different theme names or a
pinned single theme are configurable via init params — see DocC.

Need a different highlighter library entirely? Implement
`SyntaxHighlighter` (AppKit) or `SyntaxHighlightingService` (UIKit)
yourself (see [Service Protocols](#service-protocols) above for the
declaration) and reference the bundled bridge in
`Sources/MarkdownEngineCodeBlocks/` as a working example.

### LaTeX Rendering

**Recommended path: depend on the `MarkdownEngineLatex` product and use
the bundled SwiftMath bridge for your platform.** Hand-rolling a `LatexRenderer` has
real footguns the bridge already handles — appearance-aware text color,
zero-sized output guards (`lockFocus` crashes on 0×0 images),
window-vs-NSApp appearance distinction, single-letter padding, and an
internal cache keyed by (latex, font size, appearance, theme color).

```swift
import MarkdownEngineLatex

var configuration = MarkdownEditorConfiguration.default
#if os(macOS)
configuration.services = MarkdownEditorServices(
    latex: SwiftMathBridge()
)
#else
configuration.services = MarkdownEditorServices(
    latex: UIKitSwiftMathBridge()
)
#endif
```

The bridge uses the Latin Modern math font and tints formulas with
`MarkdownEditorTheme.latexLightModeText` / `latexDarkModeText`. Pass
`singleLetterPaddingBottom:` to override the engine's matching default.

### Mermaid Rendering

Core parses Mermaid fenced blocks and emits semantic attachment plans, but the
engine does not bundle a JavaScript Mermaid renderer. For development or
fallback UI, depend on `MarkdownEngineDiagrams` and wire the placeholder
renderer for your platform:

```swift
import MarkdownEngineDiagrams

var configuration = MarkdownEditorConfiguration.default
#if os(macOS)
configuration.services = MarkdownEditorServices(
    diagrams: AppKitMermaidPlaceholderRenderer()
)
#else
configuration.services = MarkdownEditorServices(
    diagrams: UIKitMermaidPlaceholderRenderer()
)
#endif
```

Production apps should implement `MermaidDiagramRenderer` with their own
rendering service and pass that implementation through `MarkdownEditorServices`.

### Theming

On macOS, editor colors read from `MarkdownEditorTheme`:

```swift
var theme = MarkdownEditorTheme.default
theme.bodyText = .labelColor
theme.findMatchHighlight = NSColor(named: "MyAccent")!

var configuration = MarkdownEditorConfiguration.default
configuration.theme = theme
```

Defaults map to `NSColor` dynamic system colors, so light/dark mode
keeps working without extra code.

On iOS/iPadOS, use `UIKitTheme`:

```swift
var theme = UIKitTheme.default
theme.bodyText = .label
theme.findMatchHighlight = .systemYellow

var configuration = MarkdownEditorConfiguration.default
configuration.theme = theme
```

### Tuning

On macOS, `MarkdownEditorConfiguration` exposes spacing, sizing, and behavior
knobs directly:

```swift
var configuration = MarkdownEditorConfiguration.default
configuration.codeBlock.fontSizeScale = 0.9
configuration.headings.fontMultipliers = [2.4, 1.8, 1.4, 1.1, 0.9, 0.75]
configuration.overscroll.percent = 0.4
configuration.lists.helpersEnabled = false
```

On iOS/iPadOS, platform-neutral knobs live under `configuration.core`:

```swift
var configuration = MarkdownEditorConfiguration.default
configuration.core.codeBlock.fontSizeScale = 0.9
configuration.core.headings.fontMultipliers = [2.4, 1.8, 1.4, 1.1, 0.9, 0.75]
configuration.core.overscroll.percent = 0.4
configuration.core.lists.helpersEnabled = false
```

### Wiki-Links & Replacement State

Two optional bindings on `MarkdownEditor` and the native wrappers let
you observe wiki-link state and push inline replacements programmatically.
Pass only what you need — each is independent and defaults to a no-op:

```swift
MarkdownEditor(
    text: $text,
    isWikiLinkActive: $isWikiLinkActive,
    pendingInlineReplacement: $pendingReplacement
)
```

- `isWikiLinkActive` — the wrapper sets this to `true` while the caret
  sits inside a `[[Name]]` link, so you can present a contextual UI.
- `pendingInlineReplacement` — assign a non-nil value to push a
  replacement (e.g. an autocomplete result); the engine consumes it
  and clears the binding.

## Demo

A runnable SwiftUI demo lives in [`Demo/`](Demo/MarkdownEngineDemo.xcodeproj).
Open it in Xcode and hit **Run** — the demo references the package via
a local path, so any engine edit rebuilds into the demo on the next run.

> If you're seeing a "missing package product" error, it's almost always
> stale package cache. Use **File → Packages → Reset Package Caches**
> once and rebuild.

## Documentation

Full API documentation is available via DocC. In Xcode, use
**Product → Build Documentation** (`⇧⌃⌘D`).

Implementation planning:

- [Typora sample feature implementation plan](docs/TYPORA_SAMPLE_FEATURE_PLAN.md)
- [UIKit TextKit 2 migration](docs/UIKIT_TEXTKIT2_MIGRATION.md)

For local CLI preview, temporarily add the Swift DocC plugin as described in
[CONTRIBUTING.md](CONTRIBUTING.md), then run:

```bash
swift package --disable-sandbox preview-documentation --target MarkdownEngine
```

Once the package is hosted on Swift Package Index, the docs will live at
`https://swiftpackageindex.com/nodes-app/swift-markdown-engine/documentation`.

## Requirements & Status

- macOS 14 or later (15.1+ for Apple Writing Tools integration)
- iOS/iPadOS 16 or later
- Swift 5.9 / Xcode 15 or later

MarkdownEngine is currently **pre-1.0**. The public API may change between
minor releases as it stabilizes. Production use is fine — pin a specific
version (`0.x.y`) in your `Package.swift`.

## Contributing

Bug reports, ideas, and pull requests are welcome.

- [ARCHITECTURE.md](ARCHITECTURE.md) — codemap and pipeline guide for
  contributors
- [CONTRIBUTING.md](CONTRIBUTING.md) — setup, PR process, and design
  constraints

## License

MarkdownEngine is released under the Apache 2.0 License. See [LICENSE](LICENSE)
for the full text.

---
Built by small team from Germany. Day-to-day on [Instagram](https://www.instagram.com/nodes.app).
