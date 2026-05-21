# Typora Sample Feature Implementation Plan

本计划面向 `fixtures/sample` 与 `fixtures/sample/typora` 中的 Typora 参考/样本文档，目标是让 `swift-markdown-engine` 能覆盖样本中属于编辑引擎职责的 Markdown/Typora 行为，并为 macOS 与 iOS/iPadOS 建立自动化验证。

## 样本来源

已扫描的样本包括：

- `fixtures/sample/Markdown test.md`
- `fixtures/sample/markdown格式测试.md`
- `fixtures/sample/typora/Markdown Reference.md`
- `fixtures/sample/typora/Table Editing.md`
- `fixtures/sample/typora/Use Images in Typora.md`
- `fixtures/sample/typora/Draw Diagrams With Markdown.md`
- `fixtures/sample/typora/Quick Start.md`
- `fixtures/sample/typora/Code Fences Language Support.md`
- `fixtures/sample/typora/Custom Font.md`
- `fixtures/sample/typora/Custom Shortcut Keys.md`
- `fixtures/sample/typora/Custom Themes.md`
- `fixtures/sample/typora/Auto Save, Version Control and Recovery.md`
- `fixtures/sample/typora/Install and Use Pandoc.md`
- `fixtures/sample/typora/Use Typora From Shell or cmd.md`
- `fixtures/sample/typora/Change Log.md`

Legal, privacy, credits, shell integration, Pandoc export, auto-save/version-control, publishing, and application preference documents are useful product references, but they are not direct engine feature requirements unless called out below.

## Scope Rules

`MarkdownEngineCore` owns:

- Syntax recognition and range-correct parsing.
- WYSIWYG storage/display mapping.
- Semantic style and attachment plans.
- Editing rules that are independent of AppKit/UIKit.
- Fixture-level no-crash and range-validity guarantees.

AppKit/UIKit adapters own:

- Mapping semantic plans to platform attributes.
- Attachments, overlays, toolbars, edit menus, and text-view behavior.
- Image/LaTeX/diagram renderer integration through services.
- Platform parity tests for source reveal, selection, paste, keyboard, and rendering.

Host apps own:

- File open/save, auto save, version recovery, quick open, shell integration.
- Pandoc/import/export pipelines.
- Theme installation UI and global preferences.
- Image upload services and cloud credentials.
- Publishing and license/privacy/product pages.

## Current Coverage Snapshot

Already substantially implemented and covered by tests:

- ATX headings, paragraphs, block quotes, thematic breaks.
- Emphasis, strong, strong-emphasis, strikethrough, inline code.
- Ordered/unordered lists, nested lists, task lists.
- Fenced code blocks, indented code blocks, syntax highlighting service hooks.
- GFM tables, alignment, basic table editing, row/column insert/delete/move/resize.
- Inline links, wiki links, standard Markdown images, image embeds.
- Footnote references and definitions.
- Block and inline LaTeX through renderer services.
- Mermaid fenced blocks through renderer services and placeholder renderers.
- Model-first transactions, display projection, undo/redo, IME composition.
- AppKit and UIKit style appliers, render adapters, selection state, and toolbar/menu hooks.

Gaps from the Typora samples:

- Setext headings (`Heading\n====`, `Heading\n----`).
- YAML front matter blocks and Typora image metadata keys.
- TOC markers: `[toc]`, `[TOC]`, `[TOCM]`, plus generated outline model.
- Reference-style links and shortcut reference links.
- Internal heading anchors and slug generation.
- Autolinks: `<https://...>`, `<user@example.com>`, bare URLs, email addresses.
- Raw HTML block/inline passthrough and safe semantic styling.
- HTML entities and visual decoding policy.
- HTML-derived inline styles: `<u>`, `<sub>`, `<sup>`, `<s>`, `<del>`, `<mark>`.
- Typora extension syntax: `==highlight==`, `~subscript~`, `^superscript^`.
- Emoji shortcode parsing and completion (`:smile:`), with host-provided emoji catalog.
- GitHub alert/callout block quotes (`> [!NOTE]`, `> [!WARNING]`, etc.).
- Page break marker `[========]`.
- Diagram aliases beyond Mermaid: `flow`, `sequence`, `seq`.
- Math aliases: fenced `math`, `katex`, `latex`, plus `\(...\)` and `\[...\]` delimiters.
- Image root/copy metadata interpretation: `typora-root-url`, `typora-copy-images-to`.
- HTML media tags such as `<img>`, `<video>`, and `<iframe>` need a safe-display policy.

## Implementation Phases

### Phase 0: Fixture Harness

Goal: make the Typora samples executable test inputs before adding behavior.

Tasks:

- Add a Core fixture loader under `Tests/MarkdownEngineTests`.
- Load every `.md` file under `fixtures/sample` recursively.
- Parse each fixture with `MarkdownTokenizer`, `MarkdownMarkupParser`, `MarkdownParsedDocument`, and `MarkdownDisplayService`.
- Assert all token ranges and markup ranges are valid `NSRange`s inside the UTF-16 source length.
- Assert display-to-storage mappings never point outside source/display bounds.
- Add a summary helper that records counts by token/markup kind for future regression expectations.

Tests:

- `TyporaFixtureCoreTests.loadsAllTyporaFixturesWithoutCrashing`
- `TyporaFixtureCoreTests.fixtureTokensHaveValidRanges`
- `TyporaFixtureCoreTests.fixtureDisplayMappingsAreValid`

Acceptance:

- `swift test` runs the fixture harness on macOS.
- Fixture harness does not require network, renderer services, AppKit windows, or UIKit simulator.

### Phase 1: Markdown Syntax Parity

Goal: cover non-UI syntax in Core.

Tasks:

- Add `MarkdownToken.Kind` and `MarkdownMarkupKind` cases where needed for:
  - YAML front matter.
  - Setext headings.
  - TOC marker blocks.
  - Page break markers.
  - Reference links and shortcut reference links.
  - Autolinks and bare URL/email linkification.
  - Raw HTML inline/block nodes.
  - HTML entities.
  - Highlight, underline, subscript, superscript.
  - Emoji shortcode nodes.
  - Callout block quotes.
- Ensure all new syntax is ignored inside code fences, indented code, inline code, raw math, and active source reveal ranges.
- Extend `MarkdownDisplayState` so inactive WYSIWYG mode hides or atomizes markers consistently, while active selections reveal source.
- Extend `MarkdownStylePlanner` with semantic styles for new inline roles and block roles.

Core unit tests:

- `tokenizerParsesSetextHeadingsFromTyporaSamples`
- `tokenizerParsesYamlFrontMatterAndDoesNotConfuseThematicBreak`
- `tokenizerParsesTocMarkers`
- `tokenizerParsesReferenceLinksAndShortcutLinks`
- `tokenizerParsesAutolinksBareUrlsAndEmails`
- `markupParserPreservesRawHtmlBlocksAndInlineTags`
- `tokenizerParsesHtmlEntitiesWithoutBreakingRanges`
- `tokenizerParsesTyporaHighlightSubscriptSuperscript`
- `tokenizerParsesEmojiShortcodes`
- `tokenizerParsesGithubAlertCallouts`
- `tokenizerParsesPageBreakMarkers`
- `syntaxExtensionsAreIgnoredInsideCodeAndMath`
- `wysiwygDisplayStateProjectsNewTyporaInlineExtensions`
- `stylePlannerEmitsTyporaExtensionStyles`

Acceptance:

- Core tests prove tokenization, markup structure, display projection, and style plans for each new syntax family.
- Existing Markdown behavior remains green.

### Phase 2: Links, TOC, and Outline Model

Goal: make heading links and TOC markers useful to host apps.

Tasks:

- Add a platform-neutral heading slug generator with deterministic collision handling.
- Add `MarkdownDocumentOutline` or equivalent query API returning heading level, title, source range, display range, and slug.
- Resolve internal links such as `[Intro](#intro)` through the outline model.
- Treat `[toc]`, `[TOC]`, and `[TOCM]` as semantic TOC blocks. Core should expose outline data; platform adapters decide how to render or leave a placeholder.
- Add bus hooks or selection metadata needed for host apps to navigate to a heading.

Core unit tests:

- `outlineBuildsStableSlugsForAsciiAndUnicodeHeadings`
- `outlineDeduplicatesRepeatedHeadingSlugs`
- `internalHeadingLinksResolveToOutlineTargets`
- `tocMarkersGenerateOutlineRenderPlan`
- `tocDisplayProjectionUpdatesAfterHeadingEdits`

AppKit/UIKit unit tests:

- `appKitInternalHeadingLinkClickCallsNavigationHandler`
- `uiKitInternalHeadingLinkInteractionCallsNavigationHandler`
- `appKitTocPlaceholderUsesOutlineData`
- `uiKitTocPlaceholderUsesOutlineData`

Acceptance:

- Host apps can render a sidebar outline and navigate from internal links on both macOS and iOS.
- TOC markers do not corrupt source text and remain editable through source reveal.

### Phase 3: HTML and Inline Extension Rendering

Goal: support the Typora samples without turning the editor into a web view.

Tasks:

- Define a safe raw-HTML policy:
  - Preserve all raw HTML in storage.
  - Style known inline tags semantically when safe: `u`, `sub`, `sup`, `s`, `del`, `mark`, `abbr`.
  - Represent media tags (`img`, `video`, `iframe`) as placeholder attachments unless a host renderer provides richer output.
  - Never execute scripts or load iframe content inside the text editor.
- Decode common HTML entities for display only when doing so preserves storage mapping.
- Add configuration flags for optional Typora extensions:
  - `highlight`
  - `subscript`
  - `superscript`
  - `emojiShortcodes`
  - `rawHtmlStyling`

Core unit tests:

- `htmlInlineTagsProduceSemanticStylesWithoutChangingStorage`
- `htmlBlockNodesPreserveSourceAndRangeIdentity`
- `htmlEntitiesDisplayDecodedTextWithStableMapping`
- `rawHtmlMediaTagsBecomeSafePlaceholderSegments`
- `typoraExtensionFlagsCanDisableNonStandardSyntax`

AppKit unit tests:

- `appKitStyleApplierMapsUnderlineSubscriptSuperscriptHighlight`
- `appKitStyleApplierMapsHtmlEntitiesAndRawHtmlPlaceholders`
- `appKitSelectionOpensRawHtmlSourceForEditing`

UIKit unit tests:

- `uiKitStyleApplierMapsUnderlineSubscriptSuperscriptHighlight`
- `uiKitStyleApplierMapsHtmlEntitiesAndRawHtmlPlaceholders`
- `uiKitSelectionOpensRawHtmlSourceForEditing`

Acceptance:

- Raw HTML samples are preserved and editable.
- Known safe inline tags render consistently on AppKit and UIKit.
- Unsafe/unsupported HTML is represented as source or placeholders, never executed.

### Phase 4: Emoji and Completion

Goal: support Typora-style emoji shorthand while reusing the existing completion service boundary.

Tasks:

- Add `EmojiShortcodeResolver` or extend `MarkdownCompletionProvider` with typed context for emoji.
- Parse `:smile:`-style shortcodes as semantic inline nodes when enabled.
- Default no-op behavior preserves literal text.
- Host-provided resolver maps shortcode to display glyph and completion candidates.
- Add AppKit native completion integration for `:` contexts.
- Add UIKit callback/state support so hosts can render an emoji candidate surface.

Core unit tests:

- `emojiShortcodesRemainLiteralWithNoResolver`
- `emojiResolverMapsKnownShortcodesToGlyphs`
- `emojiDisplayMappingPreservesStorageRanges`
- `emojiCompletionContextIncludesPartialShortcode`

AppKit/UIKit unit tests:

- `appKitNativeTextViewUsesEmojiCompletionProvider`
- `uiKitNativeTextViewUsesEmojiCompletionProvider`
- `appKitStyleApplierDisplaysResolvedEmoji`
- `uiKitStyleApplierDisplaysResolvedEmoji`

Acceptance:

- Emoji support works without bundling a fixed catalog into Core.
- Completion behavior is testable without UI popovers.

### Phase 5: Images and Typora Front Matter Metadata

Goal: make Typora image samples render through engine services while leaving file operations to host apps.

Tasks:

- Parse YAML front matter into a lightweight `MarkdownFrontMatter` model.
- Recognize Typora image keys:
  - `typora-root-url`
  - `typora-copy-images-to`
- Add `MarkdownImagePathResolver` service or extend image request metadata so host apps can resolve:
  - relative paths against the document URL,
  - root-url-prefixed absolute paths,
  - copied image targets.
- Keep image upload/copying outside the engine; expose requests/events that host apps can implement.
- Support `<img src="...">` as a standard image request where safe.
- Represent `<video>` and `<iframe>` as safe media placeholders with source metadata.

Core unit tests:

- `frontMatterParsesTyporaImageKeys`
- `markdownImageRequestsIncludeDocumentRelativeMetadata`
- `htmlImageTagsProduceMarkdownImageRequests`
- `mediaHtmlTagsProduceSafePlaceholderRequests`
- `imagePathResolverReceivesRootUrlAndDocumentUrl`

AppKit/UIKit unit tests:

- `appKitURLImageProviderResolvesTyporaRootUrl`
- `uiKitURLImageProviderResolvesTyporaRootUrl`
- `appKitMediaPlaceholderRendersWithoutExecutingHtml`
- `uiKitMediaPlaceholderRendersWithoutExecutingHtml`

Automation:

- Paste local image fixture into macOS demo and assert source insertion.
- Paste image into iOS demo simulator and assert source insertion.
- Drag/drop remains AppKit-only unless UIKit host exposes a document picker flow.

Acceptance:

- Markdown and HTML image samples display through image services on both platforms.
- Copy/upload policy remains host-controlled.

### Phase 6: Math and Diagram Aliases

Goal: cover Typora math and diagram language aliases from the samples.

Tasks:

- Treat fenced `math`, `katex`, and `latex` blocks as LaTeX block render requests.
- Add support for `\(...\)` inline math and `\[...\]` block math.
- Decide whether `$$...$$` inside a paragraph should remain inline LaTeX or become block LaTeX based on line boundaries.
- Add a generic diagram request model for `mermaid`, `flow`, `sequence`, and `seq`, or explicitly map `flow`/`sequence` to a placeholder-rendered unsupported diagram role.
- Keep real rendering behind services:
  - Mermaid can continue through `MermaidDiagramRenderer`.
  - Flowchart/sequence can use a new `DiagramRenderer` service or no-op placeholders until a renderer product is added.

Core unit tests:

- `tokenizerParsesMathKatexLatexFenceAliases`
- `tokenizerParsesParenAndBracketLatexDelimiters`
- `displayStateProjectsLatexAliasBlocksAsAtoms`
- `tokenizerParsesFlowAndSequenceDiagramFences`
- `stylePlannerEmitsDiagramAttachmentPlansForAliases`

AppKit/UIKit unit tests:

- `appKitStyleApplierMapsLatexFenceAliases`
- `uiKitStyleApplierMapsLatexFenceAliases`
- `appKitDiagramPlaceholderRendererHandlesFlowAndSequence`
- `uiKitDiagramPlaceholderRendererHandlesFlowAndSequence`

Acceptance:

- Typora math and diagram samples are recognized by Core and display as rendered attachments or safe placeholders on both platforms.

### Phase 7: Table UX Parity

Goal: raise table behavior toward Typora-style editing while respecting native platform UX.

Tasks:

- Ensure header-only table creation on Return is covered in source and WYSIWYG mode.
- Complete toolbar/menu commands for:
  - insert row above/below,
  - delete row,
  - insert column before/after,
  - delete column,
  - resize table,
  - set column alignment,
  - move row/column.
- Keep Touch Bar support out of scope unless a macOS host explicitly requests it.
- Add iPhone-friendly table edit surfaces through edit menu or keyboard toolbar hooks rather than desktop floating controls.

Core unit tests:

- Existing table editing tests remain required.
- Add fixture-derived cases for header-only creation, no-leading-pipe tables, mixed alignment, inline Markdown in cells, and CJK cell content.

AppKit unit tests:

- Context menu exposes all table commands.
- Toolbar selection reports stable geometry after layout width changes.
- Keyboard shortcuts dispatch Core table commands.

UIKit unit tests:

- Edit menu exposes matching table commands.
- Toolbar selection reports stable geometry after rotation/layout width changes.
- Hardware keyboard shortcuts dispatch Core table commands where available.

Automation:

- macOS demo UI test opens a table fixture, inserts/deletes row and column, changes alignment, and verifies source text.
- iOS demo UI test opens the same fixture, uses edit-menu/table toolbar actions, and verifies source text.

Acceptance:

- Table source remains normalized and editable.
- AppKit and UIKit expose equivalent Core commands even when UI presentation differs.

### Phase 8: Full Fixture Automation

Goal: make Typora sample coverage part of the standard regression suite.

Core fixture tests:

- Load and parse every fixture.
- Assert no invalid ranges.
- Assert expected feature summary counts for representative fixtures:
  - `Markdown test.md`
  - `markdown格式测试.md`
  - `typora/Markdown Reference.md`
  - `typora/Table Editing.md`
  - `typora/Draw Diagrams With Markdown.md`
  - `typora/Use Images in Typora.md`

AppKit automated tests:

- Add fixture-loading controls or test hooks to `Demo/MarkdownEngineDemo`.
- UI tests:
  - open each representative fixture,
  - wait for first render pass,
  - verify editor is non-empty,
  - verify selection/source reveal works for headings, links, tables, images, math, and diagrams,
  - verify no runtime exceptions or console-level assertion failures.

iOS automated tests:

- Add the same fixture-loading test hook to `DemoIOS/MarkdownEngineDemoIOS`.
- UI tests on iPad and iPhone simulators:
  - open each representative fixture,
  - verify first render,
  - exercise keyboard/edit-menu flows for links, code, tasks, tables,
  - verify rotation/layout width changes keep tables/images attached and selectable.

Recommended commands:

```bash
swift test
xcodebuild test -project Demo/MarkdownEngineDemo.xcodeproj -scheme MarkdownEngineDemo -destination 'platform=macOS'
xcodebuild test -project DemoIOS/MarkdownEngineDemoIOS.xcodeproj -scheme MarkdownEngineDemoIOS -destination 'platform=iOS Simulator,name=iPad Pro (11-inch)'
xcodebuild test -project DemoIOS/MarkdownEngineDemoIOS.xcodeproj -scheme MarkdownEngineDemoIOS -destination 'platform=iOS Simulator,name=iPhone 16'
```

CI acceptance:

- `swift test` always runs fixture Core tests.
- macOS UI tests run on macOS CI workers.
- iOS UI tests run on at least one iPad simulator and one iPhone simulator.
- Visual attachment tests assert semantic state and stable geometry, not pixel-perfect screenshots.

## Out of Scope for MarkdownEngine

The following Typora features should be implemented in InchNote or host apps, not in `swift-markdown-engine`:

- Auto save, version control, recovery UI.
- Pandoc import/export and publishing.
- Shell command integration.
- Theme marketplace, custom CSS installation, and global preference panels.
- Full image upload provider implementation.
- License, privacy, credits, and product documentation pages.
- Touch Bar-specific table controls unless a macOS host still requires them.
- Executing arbitrary raw HTML, iframe content, scripts, or remote embeds inside the editor.

## Milestones and Exit Criteria

1. Fixture harness lands first and runs in `swift test`.
2. Core syntax gaps are implemented behind configuration flags where the syntax is non-standard.
3. AppKit and UIKit style appliers reach semantic parity for every Core style added.
4. Renderer-dependent features have no-op defaults and deterministic placeholder tests.
5. Demo app UI tests load representative fixtures on macOS, iPad, and iPhone.
6. `README.md` and `ARCHITECTURE.md` are updated whenever a phase ships, so documented capability matches code.
