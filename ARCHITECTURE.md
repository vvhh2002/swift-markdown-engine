# Architecture

MarkdownEngine is split into a platform-neutral core plus native platform
adapters. Core owns Markdown parsing, semantic style decisions, storage
transforms, and shared editing rules. Platform targets translate those
semantic decisions into AppKit/UIKit attributes and native editor behavior.

## Source layout

```bash
Sources/
├── MarkdownEngineCore/                      # no AppKit / no UIKit
│   ├── Parser/                              # MarkdownTokenizer, MarkdownToken, MarkdownDetection
│   ├── Model/                               # shared request/value models
│   ├── Configuration/                       # pure numeric/style configuration
│   ├── Services/                            # semantic service protocols
│   ├── StylingPlan/                         # StyledRangePlan + MarkdownStylePlanner
│   └── EditingRules/                        # platform-neutral list helpers
├── MarkdownEngineAppKit/                    # macOS implementation
│   ├── Configuration/                       # AppKit theme + platform services
│   ├── Styling/                             # AppKit attribute applier + legacy high-fidelity passes
│   ├── Renderer/                            # TextKit 2 layout/drawing
│   ├── Input/                               # NSTextView typing rules
│   └── TextView/                            # NativeTextViewWrapper + NSTextView stack
├── MarkdownEngineUIKit/                     # iOS/iPadOS MVP implementation
│   ├── UIKitTheme.swift
│   ├── MarkdownStyleApplierUIKit.swift
│   ├── NativeUITextView.swift
│   └── NativeUITextViewWrapper.swift
├── MarkdownEngine/                          # compatibility shim re-exporting AppKit + Core
├── MarkdownEngineCodeBlocks/                # AppKit/UIKit HighlighterSwift bridges
└── MarkdownEngineLatex/                     # AppKit/UIKit SwiftMath bridges
```

## Core boundary

`MarkdownEngineCore` must not import `AppKit` or `UIKit`. Tests scan the
core source tree to enforce that boundary. Core APIs return semantic values:

- `MarkdownToken` and `MarkdownDetection` describe parsed structure.
- `WikiLinkService` converts `[[Name|id]]` storage into `[[Name]]` display
  and back without touching text-storage classes.
- `MarkdownStylePlanner` returns `[StyledRangePlan]`, where each plan says
  which `NSRange` should receive semantic styles such as `.font(.heading)`,
  `.link`, `.codeBlockBackground`, or `.imageAttachment(.taskCheckbox)`.
- `SyntaxHighlightingService` returns `SyntaxHighlightSpan` token kinds,
  leaving colors to platform themes.

Core never returns `NSColor`, `UIColor`, `NSFont`, `UIFont`, `NSImage`, or
`UIImage`.

## AppKit adapter

`MarkdownEngineAppKit` keeps the production macOS implementation:
`NativeTextViewWrapper`, `NativeTextView`, TextKit 2 layout fragments,
image/LaTeX drawing, and macOS-specific editing workarounds.

The styling path now starts with `MarkdownStylePlanner`, then
`MarkdownStyleApplierAppKit` converts the semantic plan into
`NSAttributedString` attributes. The older AppKit-specific passes still run
afterward where they need precise TextKit behavior, custom drawing attributes,
or platform services such as `NSImage` and `LatexRenderer`.

## UIKit adapter

`MarkdownEngineUIKit` is a first iPadOS/iOS adapter built around `UITextView`.
It supports live semantic styling through the core planner, headings,
emphasis, links/wiki-links, inline/fenced code, task checkbox attributes,
basic list paragraph styling, shared typing shortcuts for Markdown pairs,
lists, horizontal rules, code fences, block-token auto-wrap, hardware-keyboard
list outdent, formatting/find bus notifications, and syntax-token color
mapping via `UIKitTheme`. It also exposes UIKit image/LaTeX provider
protocols, maps Core attachment plans to `NSTextAttachment`, and mirrors the
macOS paste pipeline for image embeds, sanitized text, and text file URLs.
Inline wiki-link/image selection state and replacement requests are shared as
Core models so UIKit can drive the same autocomplete/rename flows as AppKit.
UIKit also follows the AppKit spelling/autocorrection suppression policy while
the caret is inside code, LaTeX, links, wiki-links, or image embeds. The UIKit
edit menu exposes the same Markdown formatting groups as the macOS context
menu, backed by Core formatting rules. UIKit also exposes a SwiftUI
`CodeBlockButton` overlay view matching the macOS embedder API.

`MarkdownEngineCodeBlocks` now builds platform bridges conditionally: the
existing AppKit bridge keeps the macOS `SyntaxHighlighter` API, while UIKit
gets a HighlighterSwift-backed `SyntaxHighlightingService` for iPadOS code
token spans.

`MarkdownEngineLatex` follows the same platform-conditional shape: the macOS
bridge returns `NSImage` render results, while UIKit gets a SwiftMath-backed
renderer that returns `UIImage` attachments for iPadOS.

It intentionally does not yet attempt parity with macOS-only features such as
Writing Tools handling, AppKit caret workarounds, drag-select autoscroll boost,
TextKit 2 custom drawing fragments, macOS-level image/LaTeX layout fidelity,
or pixel-perfect code block overlay placement.

## Products

```swift
.library(name: "MarkdownEngineCore", targets: ["MarkdownEngineCore"])
.library(name: "MarkdownEngineAppKit", targets: ["MarkdownEngineAppKit"])
.library(name: "MarkdownEngineUIKit", targets: ["MarkdownEngineUIKit"])
.library(name: "MarkdownEngine", targets: ["MarkdownEngine"]) // macOS compatibility shim
.library(name: "MarkdownEngineCodeBlocks", targets: ["MarkdownEngineCodeBlocks"])
.library(name: "MarkdownEngineLatex", targets: ["MarkdownEngineLatex"])
```

`MarkdownEngine` remains the old macOS import surface by re-exporting
`MarkdownEngineAppKit` and `MarkdownEngineCore`. New shared code should depend
on `MarkdownEngineCore`; platform code should depend on the relevant adapter.
