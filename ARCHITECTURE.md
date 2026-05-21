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
│   ├── StylingPlan/                         # StyledRangePlan + MarkdownStylePlanner + EditorRenderPipeline
│   └── EditingRules/                        # platform-neutral list helpers
├── MarkdownEngineTextKit2Support/           # reusable Apple TextKit 2 geometry helpers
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
├── MarkdownEngine/                          # unified SwiftUI facade selecting AppKit/UIKit by platform
├── MarkdownEngineCodeBlocks/                # AppKit/UIKit HighlighterSwift bridges
├── MarkdownEngineLatex/                     # AppKit/UIKit SwiftMath bridges
└── MarkdownEngineDiagrams/                  # AppKit/UIKit Mermaid placeholder renderers
```

## Core boundary

`MarkdownEngineCore` must not import `AppKit` or `UIKit`. Tests scan the
core source tree to enforce that boundary. Core APIs return semantic values:

- `MarkdownToken` and `MarkdownDetection` describe parsed structure.
- `MarkdownDocumentQuery` and `MarkdownParsedDocumentSnapshot` provide the
  parsed-document snapshots used by platform visual hit-testing, debug
  overlays, spelling suppression, and source-reveal logic.
- `WikiLinkService` converts `[[Name|id]]` storage into `[[Name]]` display
  and back without touching text-storage classes.
- `MarkdownDocumentModel`, `MarkdownDocumentOutline`, and
  `MarkdownInternalLinkTarget` expose stable block/inline identity, heading
  outline data, TOC marker ranges, and platform-neutral heading-anchor links.
- `MarkdownStylePlanner` returns `[StyledRangePlan]`, where each plan says
  which `NSRange` should receive semantic styles such as `.font(.heading)`,
  `.link`, `.codeBlockBackground`, or `.imageAttachment(.taskCheckbox)`.
- `EditorRenderPipeline` wraps semantic style planning into `EditorRenderPlan`
  values that carry source/display text, parsed document state, invalidation,
  scoped storage ranges, display application ranges, and optional semantic
  render extension layers.
- `SyntaxHighlightingService` returns `SyntaxHighlightSpan` token kinds,
  leaving colors to platform themes.
- `MarkdownCompletionProvider` returns platform-neutral completion candidates
  that AppKit can feed into native text completions and UIKit hosts can present
  in a custom candidate surface.
- `CaretRevealPlanner` owns platform-neutral selection reveal range and scroll
  target decisions. AppKit/UIKit provide native caret rectangles and perform
  the actual scroll.
- `MarkdownTextLayoutBridge`, `MarkdownViewportLayoutCoordinator`,
  `MarkdownTextSelectionNavigator`, `MarkdownElementOverlayCoordinator`, and
  `MarkdownInputCompositionSession` define the shared geometry, viewport,
  vertical-key movement, rendered-element overlay, and IME range-normalization
  contracts. Platform adapters provide native text view geometry and apply the
  resulting ranges/rects.

Core never returns `NSColor`, `UIColor`, `NSFont`, `UIFont`, `NSImage`, or
`UIImage`.

`MarkdownEngineTextKit2Support` is the narrow Apple-platform support target
that is allowed to import AppKit/UIKit TextKit 2 APIs. It contains reusable
`NSTextLayoutManager` helpers shared by the AppKit and UIKit adapters; Core
depends on none of those platform classes.

## Target editor architecture

The long-term editor direction is model-first, not text-view-first. Native text
views remain the platform input and layout adapters, but they should not be the
single source of truth for document state. The core editor should own the
document model, selection model, command application, and render state; AppKit
and UIKit should only translate platform events into core commands and apply
render patches back to `NSTextView` / `UITextView`.

The target data flow is:

```text
MarkdownEditorView
  -> PlatformAdapter(AppKit/UIKit)
    -> EditorController(input, paste, IME, pointer, menu)
      -> EditorSession / EditorViewModel
        -> TransactionEngine
          -> MarkdownDocumentModel + EditorSelection + History
        -> RenderPipeline
          -> RenderPlan / RenderPatch
            -> AppKit/UIKit applier
```

The desired layers are:

- **Abstract data model:** `MarkdownDocumentModel`, the markup tree, display
  state, and stable block/inline identity should become the single source of
  truth for editing. `NSTextStorage` and `UITextView.textStorage` are derived
  render targets, not authoritative storage.
- **Editor session / view model:** a platform-neutral `EditorSession` should own
  `documentId`, source text, parsed document, display state, active markup,
  virtual selection, composition state, and current render state.
- **Command and transaction system:** user actions should become typed
  `EditorCommand` values, which produce `EditorTransaction` results. Existing
  `MarkdownTextEdit` values are the first operation type; `EditorSession` also
  accepts ordered operation batches so one user command can commit multiple
  model edits, inverse operations, and render invalidations as a single undoable
  transaction.
- **Virtual selection model:** selection should be represented in model
  coordinates first, with storage/display/platform ranges derived through
  `MarkdownDisplayState` mappings. Toolbar state, inline-link state, code-block
  state, and menu availability should come from this virtual selection.
- **Rendering pipeline:** `MarkdownStylePlanner` is the single semantic style
  source. Platform appliers consume a render plan or render patch and update
  only affected ranges where possible. Platform-specific style passes that
  remain outside the base planner should be expressed as explicit render
  extensions.
- **Parsed document ownership:** Core owns parsed-document caching and
  snapshots. Platform adapters may pass a current `MarkdownParsedDocument` into
  rendering, selection, table, and token-helper APIs, but they must not keep
  their own parsed-document caches or rebuild markup on hot paths when a
  snapshot is available.
- **IME composition boundary:** marked text / composition state should live at
  the platform-adapter boundary. Intermediate composition updates should not
  commit document transactions; only committed text should enter the transaction
  engine.

This target does not require a custom glyph renderer initially. The pragmatic
path is to keep TextKit / `UITextView` for text layout while moving ownership of
state, commands, history, and render diffing into the core engine. A lower-level
CoreText/Metal renderer should only be considered after the model-first editing
loop is stable.

### Migration plan

1. Introduce `EditorSession` in `MarkdownEngineCore` and move parsed-document
   cache, `MarkdownDisplayState`, active-token state, source/display text sync,
   and selection snapshots out of AppKit/UIKit coordinators.
2. Define `EditorCommand`, `EditorOperation`, `EditorTransaction`, and
   `TransactionResult`. Adapt existing `MarkdownTextEdit` outputs into replace
   operations first, then support ordered operation batches for compound
   commands.
3. Route typing, paste, delete, formatting, table/list actions, inline
   replacement, and bus requests through `EditorSession.dispatch(_:)` instead
   of directly mutating `NSTextStorage` or `UITextView.textStorage`.
4. Promote virtual selection to a first-class core model. Platform delegates
   should report native selection changes, then the session should derive
   storage/display ranges, active inline state, and command availability.
5. Convert styling to render plans/patches. Keep `MarkdownStylePlanner` as the
   semantic source, remove duplicate legacy source-mode styling where possible,
   and make UIKit avoid full attributed-string replacement on selection-only
   changes.
6. Add a composition state for IME. Platform adapters may restyle marked ranges
   for visual correctness, but composition should remain outside committed
   transaction history until the input method commits.
7. Decouple undo/redo from platform undo managers. The transaction engine should
   own inverse operations and history; AppKit/UIKit undo managers should call
   into core history instead of being the authoritative source.

### Migration status

- Phases 1-4 are in place through `EditorSession`, `EditorState`,
  `EditorSelection`, `EditorCommand`, `EditorOperation`, and
  `EditorTransaction`. `EditorSession` supports both single-operation commands
  and ordered operation batches committed as one undoable transaction.
  Insertion-only formatting edits, such as wrapping selected text with Markdown
  markers, are normalized into operation batches automatically. Platform
  coordinators still contain adapter logic, but they now mirror text,
  selection, display state, and command edits through the core session.
  `EditorViewSnapshot` exposes the core-owned view model, and
  `MarkdownDocumentModel` exposes stable block/inline node identity plus an
  identity index for render and selection reconciliation.
- Phase 5 is in place for the main styling path. AppKit and UIKit consume
  `EditorRenderPlan`; `AppKitRenderAdapter` and `UIKitRenderAdapter` own
  TextStorage attribute application, find-highlight overlays, and display-text
  projection. Display text is patched through adapter-owned minimal replacement
  ranges, UIKit applies only the display ranges derived from scoped storage
  ranges or `EditorRenderInvalidation` when the text itself is unchanged, and
  AppKit session results derive paragraph restyle candidates from
  `EditorRenderPatch` instead of restyling the whole document by default.
  AppKit WYSIWYG typing and selection restyles now default to scoped paragraph
  work for ordinary edits; whole-document styling is reserved for structural
  display refreshes such as code-fence or active source-block projection
  changes. `EditorRenderExtension` can add semantic overlay/layout/attribute
  layers to a render plan without giving platform code ownership of document
  state.
- Phase 6 is in place through `EditorCompositionState`; IME marked text updates
  stay outside committed transaction history until committed input is applied.
  The core command model supports begin, update, commit, cancel, and clear
  composition flows.
- Phase 7 is in place at the core boundary. `EditorSession` owns undo and redo
  stacks, clears redo on new document transactions, exposes `undo()` / `redo()`,
  and AppKit/UIKit keyboard undo paths call into core history before falling
  back to platform undo managers.
- Platform document writes are now model-first. AppKit and UIKit translate
  native typing, paste, list/table/formatting commands, task-checkbox toggles,
  and inline replacement requests into `MarkdownTextEdit` commands and dispatch
  them through `EditorSession`; the session turns eligible edits into operation
  batches. Platform text controls are render targets that receive the resulting
  display state through `AppKitRenderAdapter` or `UIKitRenderAdapter`.
- Parsed-document reuse is in place for the editor hot paths. `EditorSession`
  exposes the current parsed document through `EditorState` and
  `EditorViewSnapshot`; selection context, task checkbox availability, table
  toolbar state, and tokenizer image/reference helpers accept that document
  instead of reparsing source text. The small global parsed-document memo is a
  fallback for adjacent token-to-document calls, not a platform cache.
- Architecture tests now enforce both the core import boundary and the platform
  write boundary: non-adapter AppKit/UIKit files must not directly call
  `textStorage.replaceCharacters`, assign document text into native text views,
  mutate TextStorage attributes directly, own parsed-document caches, or call
  `MarkdownParsedDocument.parse` directly. Core tests also cover operation
  batches, inverse-operation ordering, undo/redo restoration, invalid-batch
  rollback, insertion-only formatting edits being split into operation batches,
  stable document identity, render extensions, core-owned snapshots, typed
  formatting commands, caret reveal planning, and IME lifecycle commands.

The model-first architecture checkpoint is complete. Remaining work is
production hardening: profiling large documents, migrating additional optional
visual refinements into render extensions where they become cross-platform, and
adding more edge-case tests for specialized overlapping operation batches.

## AppKit adapter

`MarkdownEngineAppKit` keeps the production macOS implementation:
`NativeTextViewWrapper`, `NativeTextView`, TextKit 2 layout fragments,
image/LaTeX/Mermaid drawing, and macOS-specific editing workarounds.

The styling path now starts with `EditorRenderPipeline`, then
`MarkdownStyleApplierAppKit` converts the semantic plan into
`NSAttributedString` attributes. `AppKitRenderAdapter` applies those attributes
to `NSTextStorage` for either full rebuilds or paragraph-scoped restyles. The
older AppKit-specific passes still run afterward where they need precise
TextKit behavior, custom drawing attributes, or platform services such as
`NSImage`, `LatexRenderer`, and `MermaidDiagramRenderer`.

TextKit 2 layout fragments, blockquote drawing, Writing Tools, and AppKit
caret/window workarounds are bounded platform adapter capabilities. They may
consume semantic attributes, render layers, native geometry, and Core-owned
document/query snapshots, but they must not become document storage, Markdown
parsing, or style-decision owners.

Document-changing AppKit operations are routed through `EditorSession` before
the view changes. `NativeTextViewCoordinator` owns the adapter boundary:
normal typing, source/WYSIWYG storage edits, paste via `NativeTextView`, context
menu commands, list shortcuts, task-checkbox toggles, and inline replacements
all produce core edits first; `AppKitRenderAdapter` then projects the resulting
display text and attributes into `NSTextView`.

## UIKit adapter

`MarkdownEngineUIKit` is a first iPadOS/iOS adapter built around `UITextView`.
It supports live semantic styling through the core render pipeline, headings,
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
`UIKitRenderAdapter` applies attributed output to `UITextView.textStorage`,
using the display application ranges from `EditorRenderPlan` whenever the text
content is unchanged. UIKit document edits follow the same model-first rule as
AppKit: delegate typing, paste, formatting/edit-menu actions, task-checkbox
toggles, and inline replacements dispatch core transactions before
`UIKitRenderAdapter` projects the new display state into `UITextView`.

The UIKit adapter now constructs `UITextView` on its default TextKit 2 path and
routes layout geometry through a reusable `MarkdownTextLayoutBridge` instead of
direct `NSLayoutManager` glyph APIs. The completed migration is documented in
[`docs/UIKIT_TEXTKIT2_MIGRATION.md`](docs/UIKIT_TEXTKIT2_MIGRATION.md).
AppKit and UIKit share the TextKit 2 range conversion, visible-range,
content-rect, line-fragment, and hit-testing implementation through
`MarkdownEngineTextKit2Support`; viewport math, IME composition range handling,
and rendered-element debug boxes are coordinated in Core and consumed by both
platform adapters. Core also owns the vertical selection-navigation primitive;
UIKit uses it for hardware-keyboard repeat handling, while AppKit keeps native
`NSTextView` movement unless a platform-specific path needs to override it.

`MarkdownEngineCodeBlocks` now builds platform bridges conditionally: the
existing AppKit bridge keeps the macOS `SyntaxHighlighter` API, while UIKit
gets a HighlighterSwift-backed `SyntaxHighlightingService` for iPadOS code
token spans.

`MarkdownEngineLatex` follows the same platform-conditional shape: the macOS
bridge returns `NSImage` render results, while UIKit gets a SwiftMath-backed
renderer that returns `UIImage` attachments for iPadOS.

`MarkdownEngineDiagrams` provides lightweight AppKit/UIKit Mermaid placeholder
renderers. Real Mermaid rendering remains an embedder service behind
`MermaidDiagramRenderer`.

It intentionally does not yet attempt parity with macOS-only features such as
Writing Tools handling, AppKit caret workarounds, drag-select autoscroll boost,
TextKit 2 custom drawing fragments, macOS-level image/LaTeX layout fidelity,
or pixel-perfect code block overlay placement.

## Products

```swift
.library(name: "MarkdownEngineCore", targets: ["MarkdownEngineCore"])
.library(name: "MarkdownEngineAppKit", targets: ["MarkdownEngineAppKit"])
.library(name: "MarkdownEngineUIKit", targets: ["MarkdownEngineUIKit"])
.library(name: "MarkdownEngine", targets: ["MarkdownEngine"]) // unified SwiftUI facade
.library(name: "MarkdownEngineCodeBlocks", targets: ["MarkdownEngineCodeBlocks"])
.library(name: "MarkdownEngineLatex", targets: ["MarkdownEngineLatex"])
.library(name: "MarkdownEngineDiagrams", targets: ["MarkdownEngineDiagrams"])
```

`MarkdownEngine` is the unified SwiftUI import surface. It selects the AppKit
adapter on macOS and the UIKit adapter on iOS/iPadOS. New shared code should
depend on `MarkdownEngineCore`; platform-specific code should depend on the
relevant adapter; optional high-friction services should live in opt-in bridge
products.
