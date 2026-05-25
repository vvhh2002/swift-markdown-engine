# Markdown Sample Feature Implementation Plan

本计划面向 `fixtures/sample` 与 `fixtures/sample/typora` 中的参考样本文档，目标是让 `swift-markdown-engine` 能覆盖样本中属于编辑引擎职责的 Markdown 扩展行为，并为 macOS 与 iOS/iPadOS 建立自动化验证。

## Implementation Status

已开始实施：

- Phase 0 fixture harness 已落地：`Tests/MarkdownEngineTests/MarkdownFixtureCoreTests.swift` 会递归加载 `fixtures/sample` 下所有 Markdown 样本，覆盖解析、token/markup range 有效性，以及 source/WYSIWYG display mapping 边界。
- Phase 1 首批 Core 语法已落地：YAML front matter、Setext headings、TOC markers (`[toc]`, `[TOC]`, `[TOCM]`) 和 page break marker (`[========]`)。
- Phase 1 链接语法已落地：reference-style links、collapsed/shortcut reference links、尖括号 autolinks、裸 URL 与 email linkification，全部复用现有 `.link` 语义管线。
- Phase 1 Markdown inline extensions 已落地：`==highlight==`、`~subscript~`、`^superscript^`，覆盖 Core token/markup、WYSIWYG marker hiding、semantic style plan，以及 AppKit/UIKit 属性映射。
- Phase 1 安全 HTML inline 样式已落地：`<u>`、`<sub>`、`<sup>`、`<s>`、`<del>`、`<mark>`，保持 storage 原文，WYSIWYG 隐藏标签 marker，并复用 underline/highlight/subscript/superscript/strikethrough 语义样式。
- Phase 1/3 raw HTML 节点已落地：raw HTML block 与通用 raw HTML inline 进入 Core token/markup/model，storage/range identity 保持不变，WYSIWYG 对 inactive inline 标签隐藏 marker，`<br>` 投影为换行，active source reveal 会恢复 raw block 源码。
- Phase 3 `<abbr>` 安全语义样式已落地：`<abbr title="...">HTML</abbr>` 通过 `.htmlInline(tagName: "abbr")` 保留原文，并在 AppKit/UIKit 映射为 dotted underline。
- Phase 1 HTML entity 显示策略已落地：常见命名实体与十进制/十六进制 numeric entity 在 WYSIWYG 中显示为解码字符，active source reveal 仍显示原始 entity。
- Phase 3/5 HTML media 安全策略首批已落地：`<img src="...">` 进入标准 `MarkdownImageRequest` 图片管线，`<video>` 与 `<iframe>` 进入 `MarkdownHTMLMediaRequest` 安全占位语义，不执行 iframe/脚本/远程 embed 内容。
- Phase 3 syntax extension flags 已落地：`MarkdownSyntaxExtensionOptions` 接入 `MarkdownCoreConfiguration`、解析缓存、display projection、style plan 和 AppKit/UIKit 状态同步，支持关闭 highlight/subscript/superscript/emoji shortcode/raw HTML styling 并保留原始文本。
- Phase 1 GitHub alert/callout block quote 已落地：`> [!NOTE]`、`> [!WARNING]` 等语法进入独立 `.callout` 语义，WYSIWYG 隐藏 alert marker，AppKit/UIKit 复用 block quote 缩进与竖线属性。
- Phase 2 Core outline 已落地：`MarkdownDocumentOutline`/`MarkdownOutlineItem` 暴露 heading level、title、slug、source/storage/display range，`MarkdownHeadingSlugger` 支持 Unicode slug 与重复 heading 去重，内部 heading link destination 可解析到 outline target，TOC marker 会在 display state 中暴露位置并生成 `MarkdownTOCRequest` 语义 atom。
- Phase 2 平台导航钩子已落地：`MarkdownInternalLinkTarget` 将 `[Title](#slug)` 映射为平台中立 URL，AppKit/UIKit link interaction 会通过 `onLinkClick` 回传 heading destination，TOC placeholder 可在平台测试中读取 outline/display range 与 `MarkdownTOCRequest`。
- Phase 5 图片元数据与路径解析已落地：`MarkdownFrontMatter` 会解析 YAML front matter 中的 `image-root-url` 与 `image-copy-destination`，`MarkdownImageRequest` 暴露 front matter、document URL 与 root/document-relative 派生 source，`MarkdownImagePathResolver` 与 AppKit/UIKit URL image provider 会优先使用解析后的 URL。
- Phase 4 emoji shortcode 已落地：`:smile:`、`:fa-star:`、`:editormd-logo-5x:` 等 shortcode 会成为语义 inline node/token；默认 no-op display 保持 storage 原文；host 注入 `EmojiShortcodeResolver` 后可显示 glyph atom，并通过 typed `MarkdownCompletionContext` 驱动 AppKit/UIKit completion。
- Phase 6 Core alias 已落地：diagram fence aliases (`flow`, `sequence`, `seq`) 进入现有 Mermaid diagram attachment 管线并通过 `MarkdownDiagramKind` 暴露 alias kind；fenced math aliases (`math`, `katex`, `latex`) 进入现有 LaTeX block attachment 管线，并保留原始 info string 供 renderer 使用。
- Phase 6 LaTeX delimiter 已落地：`\(...\)` 进入 inline LaTeX attachment 管线，`\[...\]` 进入 block LaTeX attachment 管线；`$$...$$` 按行边界判定，独占行时为 block，段落内为 inline，并避免在 inline code 中误解析。
- Phase 7 table UX parity 已完成：Core 表格编辑规则覆盖 header-only creation、显式 show source、row/column insert/delete/move/resize、alignment 与 table availability；AppKit/UIKit 暴露匹配的 table menu/toolbar/keyboard command surface，table toolbar 采用主行 + 单个分级弹出子行；fixture-derived tests 覆盖 no-leading-pipe tables、mixed alignment、inline Markdown cells 与 CJK cell content。
- Phase 8 full fixture automation 已完成：Core fixture harness 会递归解析 `fixtures/sample` 并校验 representative fixture feature summary counts；macOS 与 iOS Demo 均提供 `--ui-testing-sample-fixture=<id>` test hook，UI tests 会加载 `Markdown test.md`、`markdown格式测试.md`、`editor-reference/Markdown Reference.md`、`editor-reference/Table Editing.md`、`editor-reference/Draw Diagrams With Markdown.md`、`editor-reference/Use Images.md` 对应的代表性样本。
- Source preview parity 已落地：`MarkdownSourcePreviewOptions` 可在 source mode 或 WYSIWYG 显式源码 reveal 中，为图片、Mermaid、表格、raw HTML、LaTeX 插入非消费型 preview segment；preview 支持 `aboveSource` / `belowSource` 位置，左上角 preview 标识渲染为与主体外框连通的 Tab 容器，默认 label 通过 host app 的 `MarkdownSourcePreview.Label` 本地化 key 读取，缺省回退为 `Preview`，也可通过 `MarkdownSourcePreviewOptions(label:)` 显式覆盖。预览内容绘制在容器内，容器背景与源码块背景一致，并与对应源码块保留一行外部间距。macOS/iOS 会手工绘制居中的 Tab label，原始 label 仅作为布局/range 标记保留，预览内容相对容器左侧增加内边距。macOS preview 容器会跨 TextKit layout fragment 统计 attachment 内容范围，扩展绘制 surface 避免左右描边被裁切，并在 attachment fragment 后重绘描边且不重复绘制 label，保证大图也完整包入容器；上下方向键导航会跳过 preview segment，避免光标停留在预览容器内。图片/Mermaid/LaTeX 复用宿主 renderer，表格使用与 WYSIWYG 一致的 tabular preview；表格 source-preview 模式不会发布 table toolbar selection，避免 toolbar 覆盖预览/源码。HTML 使用安全纯文本 preview，不执行脚本或 iframe 内容。macOS/iOS Demo 默认启用该能力。
- 对应单元测试已落地：`Tests/MarkdownEngineTests/MarkdownExtensionSyntaxCoreTests.swift` 覆盖识别、WYSIWYG 投影、样式计划，以及 code/inline code 内不误解析。
- 当前 SwiftPM 验证：`swift test` 通过 289 个测试。
- 当前平台验证：SwiftPM AppKit 测试通过；iPad Pro 11-inch (M5) simulator 上 iOS Demo Debug build 通过。此前 source preview 的 `Preview` Tab 容器已通过截图确认会包裹预览内容。

## 样本来源

已扫描的样本包括：

- `fixtures/sample/Markdown test.md`
- `fixtures/sample/markdown格式测试.md`
- `fixtures/sample/editor-reference/Markdown Reference.md`
- `fixtures/sample/editor-reference/Table Editing.md`
- `fixtures/sample/editor-reference/Use Images.md`
- `fixtures/sample/editor-reference/Draw Diagrams With Markdown.md`
- `fixtures/sample/editor-reference/Quick Start.md`
- `fixtures/sample/editor-reference/Code Fences Language Support.md`
- `fixtures/sample/editor-reference/Custom Font.md`
- `fixtures/sample/editor-reference/Custom Shortcut Keys.md`
- `fixtures/sample/editor-reference/Custom Themes.md`
- `fixtures/sample/editor-reference/Auto Save, Version Control and Recovery.md`
- `fixtures/sample/editor-reference/Install and Use Pandoc.md`
- `fixtures/sample/editor-reference/Use Markdown Editor From Shell or cmd.md`
- `fixtures/sample/editor-reference/Change Log.md`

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
- 普通文本复制粘贴的保真规则见 `docs/COPY_PASTE_POLICY.md`：选区开头或结尾的空格、制表符、换行等不可见字符不得被自动裁剪。

Host apps own:

- File open/save, auto save, version recovery, quick open, shell integration.
- Pandoc/import/export pipelines.
- Theme installation UI and global preferences.
- Image upload services and cloud credentials.
- Publishing and license/privacy/product pages.

## Current Coverage Snapshot

Already substantially implemented and covered by tests:

- ATX headings, paragraphs, block quotes, thematic breaks.
- Setext headings, YAML front matter, TOC marker blocks, and page break markers.
- Emphasis, strong, strong-emphasis, strikethrough, inline code.
- Ordered/unordered lists, nested lists, task lists.
- Fenced code blocks, indented code blocks, syntax highlighting service hooks.
- GFM tables, alignment, explicit source reveal, and table editing with row/column insert/delete/move/resize.
- Inline links, wiki links, standard Markdown images, image embeds.
- Image front matter metadata (`image-root-url`, `image-copy-destination`) and document-relative source resolution exposed through `MarkdownFrontMatter`, `MarkdownImageRequest`, and `MarkdownImagePathResolver`, with AppKit/UIKit URL providers honoring resolved sources.
- Reference-style links, collapsed/shortcut reference links, autolinks, and bare URL/email linkification.
- Core heading outline, Unicode/repeated heading slugs, semantic TOC placeholder requests, internal heading-link target resolution, and AppKit/UIKit navigation callbacks.
- GitHub alert/callout block quotes (`> [!NOTE]`, `> [!WARNING]`, etc.) as Core `.callout` blocks with WYSIWYG marker hiding and AppKit/UIKit block quote styling.
- Highlight, subscript, and superscript inline extensions.
- Emoji shortcode semantic parsing with literal default display, host-provided glyph resolution, and typed completion contexts.
- Safe HTML inline styles for underline, subscript, superscript, strikethrough, mark/highlight, and abbreviation.
- Raw HTML inline/block nodes with storage-preserving WYSIWYG projection, `<br>` line-break projection, source reveal, and attribute-level protection from Markdown link/image parsing.
- HTML entity display decoding for WYSIWYG mode.
- HTML `<img src="...">` as standard image requests, including root-url metadata resolution.
- HTML `<video>` and `<iframe>` as safe non-executing media placeholders with source/title metadata.
- Source preview segments for images, Mermaid diagrams, tables, raw HTML, and LaTeX in source mode and WYSIWYG explicit source reveal, with labeled above/below placement, code-styled visible source, and storage-preserving display mapping on AppKit and UIKit.
- Configurable syntax extension flags for highlight, subscript, superscript, emoji shortcodes, and raw HTML styling.
- Footnote references and definitions.
- Block and inline LaTeX through renderer services.
- Mermaid fenced blocks and diagram aliases (`flow`, `sequence`, `seq`) through renderer services and placeholder renderers.
- Fenced math aliases (`math`, `katex`, `latex`) and LaTeX delimiters (`\(...\)`, `\[...\]`, line-boundary-aware `$$...$$`) through the LaTeX renderer services.
- Model-first transactions, display projection, undo/redo, IME composition.
- AppKit and UIKit style appliers, render adapters, selection state, and toolbar/menu hooks.

Remaining gaps from the sample corpus:

- Image paste/copy/upload policy remains host-controlled; Core exposes metadata and path resolution inputs.
- Rich TOC rendering remains host-controlled; Core now emits `MarkdownTOCRequest` placeholder atoms with outline data, while platform adapters expose placeholder ranges for host rendering.
- Dedicated non-Mermaid diagram renderer abstraction if hosts need distinct Flowchart.js/js-sequence-diagrams handling instead of the current safe placeholder path.
- Richer host renderers for HTML media placeholders and document-relative HTML media resolution remain host/future work.

## Implementation Phases

### Phase 0: Fixture Harness

Goal: make the Markdown samples executable test inputs before adding behavior.

Tasks:

- Add a Core fixture loader under `Tests/MarkdownEngineTests`.
- Load every `.md` file under `fixtures/sample` recursively.
- Parse each fixture with `MarkdownTokenizer`, `MarkdownMarkupParser`, `MarkdownParsedDocument`, and `MarkdownDisplayService`.
- Assert all token ranges and markup ranges are valid `NSRange`s inside the UTF-16 source length.
- Assert display-to-storage mappings never point outside source/display bounds.
- Add a summary helper that records counts by token/markup kind for future regression expectations.

Tests:

- `MarkdownFixtureCoreTests.loadsAllSampleFixturesWithoutCrashing`
- `MarkdownFixtureCoreTests.fixtureTokensHaveValidRanges`
- `MarkdownFixtureCoreTests.fixtureDisplayMappingsAreValid`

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
  - Raw HTML inline/block nodes. Done.
  - HTML entities. Done.
  - Highlight, underline, subscript, superscript. Done.
  - Emoji shortcode nodes. Done.
  - Callout block quotes. Done.
- Ensure all new syntax is ignored inside code fences, indented code, inline code, raw math, and active source reveal ranges. Done for Phase 1 syntax families currently implemented.
- Extend `MarkdownDisplayState` so inactive WYSIWYG mode hides or atomizes markers consistently, while active selections reveal source. Done.
- Extend `MarkdownStylePlanner` with semantic styles for new inline roles and block roles. Done for Phase 1 syntax families currently implemented.

Core unit tests:

- `tokenizerParsesSetextHeadingsFromSamples`
- `tokenizerParsesYamlFrontMatterAndDoesNotConfuseThematicBreak`
- `tokenizerParsesTocMarkers`
- `tokenizerParsesReferenceLinksAndShortcutLinks`
- `tokenizerParsesAutolinksBareUrlsAndEmails`
- `htmlBlockNodesPreserveSourceAndRangeIdentity`
- `htmlInlineTagsProduceSemanticStylesWithoutChangingStorage`
- `tokenizerParsesHtmlEntitiesForWysiwygDisplay`
- `tokenizerParsesHighlightSubscriptSuperscriptExtensions`
- `tokenizerParsesEmojiShortcodesWithoutChangingDefaultDisplay`
- `tokenizerParsesGithubAlertCallouts`
- `tokenizerParsesTocMarkersAndPageBreakMarkers`
- `blockExtensionsAreIgnoredInsideCode`
- `tokenizerParsesSafeHTMLInlineStyleTags`
- `stylePlannerEmitsBlockExtensionStyles`

Acceptance:

- Core tests prove tokenization, markup structure, display projection, and style plans for each new syntax family.
- Existing Markdown behavior remains green.

### Phase 2: Links, TOC, and Outline Model

Goal: make heading links and TOC markers useful to host apps.

Tasks:

- Add a platform-neutral heading slug generator with deterministic collision handling. Done.
- Add `MarkdownDocumentOutline` or equivalent query API returning heading level, title, source range, display range, and slug. Done.
- Resolve internal links such as `[Intro](#intro)` through the outline model. Done.
- Treat `[toc]`, `[TOC]`, and `[TOCM]` as semantic TOC blocks. Core exposes outline data through `MarkdownTOCRequest` display atoms; platform adapters decide how to render or leave a placeholder. Core query data and platform placeholder tests done.
- Add bus hooks or selection metadata needed for host apps to navigate to a heading. Done through `MarkdownInternalLinkTarget` and AppKit/UIKit `onLinkClick` callbacks.

Core unit tests:

- `outlineBuildsStableSlugsForAsciiUnicodeAndRepeatedHeadings`
- `internalHeadingLinksResolveToOutlineTargets`
- `tocMarkersExposeOutlineDataWithDisplayRanges`
- `tocDisplayProjectionUpdatesAfterHeadingEdits`

AppKit/UIKit unit tests:

- `appKitInternalHeadingLinkClickCallsNavigationHandler`
- `uiKitInternalHeadingLinkInteractionCallsNavigationHandler`
- `appKitTocPlaceholderUsesOutlineData`
- `uiKitTocPlaceholderUsesOutlineData`

Acceptance:

- Host apps can render a sidebar outline and navigate from internal links on both macOS and iOS.
- TOC markers do not corrupt source text, remain editable through source reveal, and expose outline titles/slugs through semantic display segments.

### Phase 3: HTML and Inline Extension Rendering

Goal: support the Markdown samples without turning the editor into a web view.

Tasks:

- Define a safe raw-HTML policy:
  - Preserve all raw HTML in storage. Done.
  - Style known inline tags semantically when safe: `u`, `sub`, `sup`, `s`, `del`, `mark`, `abbr`. Done.
  - Project safe HTML line breaks (`<br>`, `<br/>`, `<br />`) as WYSIWYG line breaks without changing storage. Done.
  - Represent media tags (`img`, `video`, `iframe`) as placeholder attachments unless a host renderer provides richer output. Done for `img` image requests and `video`/`iframe` safe media requests.
  - Never execute scripts or load iframe content inside the text editor. Done for `video`/`iframe` placeholders and raw `script` source preservation.
  - Keep raw HTML tag attributes source-only so markdown links/images inside attributes are not parsed as editor actions. Done.
- Decode common HTML entities for display only when doing so preserves storage mapping. Done.
- Add configuration flags for optional syntax extensions:
  - `highlight`. Done.
  - `subscript`. Done.
  - `superscript`. Done.
  - `emojiShortcodes`. Done.
  - `rawHtmlStyling`. Done.

Core unit tests:

- `htmlInlineTagsProduceSemanticStylesWithoutChangingStorage`
- `htmlBlockNodesPreserveSourceAndRangeIdentity`
- `rawHTMLTagAttributesDoNotCreateMarkdownLinksOrMedia`
- `htmlLineBreakTagsProjectToWysiwygLineBreaks`
- `tokenizerParsesHtmlEntitiesForWysiwygDisplay`
- `htmlImageTagsProduceMarkdownImageRequests`
- `mediaHtmlTagsProduceSafePlaceholderSegments`
- `syntaxExtensionFlagsCanDisableNonStandardSyntax`

AppKit unit tests:

- `appKitStyleApplierMapsSemanticPlanToAttributes`
- `appKitTocPlaceholderUsesOutlineData`

UIKit unit tests:

- `uiKitStyleApplierMapsSemanticPlanToAttributes`
- `uiKitTocPlaceholderUsesOutlineData`

Acceptance:

- Raw HTML samples are preserved and editable.
- Known safe inline tags render consistently on AppKit and UIKit.
- Unsafe/unsupported HTML is represented as source or placeholders, never executed.

### Phase 4: Emoji and Completion

Goal: support editor-style emoji shorthand while reusing the existing completion service boundary.

Tasks:

- Add `EmojiShortcodeResolver` and extend `MarkdownCompletionProvider` with typed context for emoji. Done.
- Parse `:smile:`-style shortcodes as semantic inline nodes when enabled. Core semantic parsing done.
- Default no-op behavior preserves literal text. Done.
- Host-provided resolver maps shortcode to display glyph and completion candidates. Done.
- Add AppKit native completion integration for `:` contexts. Done.
- Add UIKit callback/state support so hosts can render an emoji candidate surface. Done.

Core unit tests:

- `tokenizerParsesEmojiShortcodesWithoutChangingDefaultDisplay`
- `emojiResolverMapsKnownShortcodesToGlyphs`
- `emojiDisplayMappingPreservesStorageRanges`
- `emojiCompletionContextIncludesPartialShortcode`

AppKit/UIKit unit tests:

- `appKitNativeTextViewUsesEmojiCompletionProvider`
- `uiKitNativeTextViewUsesEmojiCompletionProvider`
- `appKitCoordinatorDisplaysResolvedEmoji`
- Core display atom coverage verifies storage-preserving resolved emoji display; UIKit uses the same display state path plus native completion coverage.

Acceptance:

- Emoji support works without bundling a fixed catalog into Core.
- Completion behavior is testable without UI popovers.

### Phase 5: Images and Front Matter Metadata

Goal: make image samples render through engine services while leaving file operations to host apps.

Tasks:

- Parse YAML front matter into a lightweight `MarkdownFrontMatter` model. Done.
- Recognize image metadata keys:
  - `image-root-url`. Done.
  - `image-copy-destination`. Done.
- Add `MarkdownImagePathResolver` service or extend image request metadata so host apps can resolve:
  - relative paths against the document URL. Done.
  - root-url-prefixed absolute paths. Core metadata and AppKit/UIKit URL provider support done.
  - copied image targets. Metadata done; copy policy remains host-owned.
- Keep image upload/copying outside the engine; expose requests/events that host apps can implement.
- Support `<img src="...">` as a standard image request where safe. Done.
- Represent `<video>` and `<iframe>` as safe media placeholders with source metadata. Done.

Core unit tests:

- `frontMatterParsesImageMetadataKeysAndAnnotatesImageRequests`
- `markdownImageRequestsIncludeDocumentRelativeMetadata`
- `htmlImageTagsProduceMarkdownImageRequests`
- `mediaHtmlTagsProduceSafePlaceholderSegments`
- `imagePathResolverReceivesRootUrlAndDocumentUrl`

AppKit/UIKit unit tests:

- `appKitURLImageProviderResolvesImageRootURL`
- UIKit URL provider root-url coverage is included in the UIKit image attachment test.
- `appKitURLImageProviderResolvesDocumentRelativeMarkdownImage`
- UIKit URL provider document-relative coverage is included in the UIKit image attachment test.
- Platform image attachment coverage remains in `appKitStyleApplierMapsStandardMarkdownImageAttachment` and `uiKitAppliesImageLatexAndMermaidAttachments`; HTML media placeholders are Core-safe placeholder atoms and remain non-executing.

Automation:

- Paste local image fixture into macOS demo and assert source insertion.
- Paste image into iOS demo simulator and assert source insertion.
- Drag/drop remains AppKit-only unless UIKit host exposes a document picker flow.

Acceptance:

- Markdown and HTML image samples display through image services on both platforms.
- Copy/upload policy remains host-controlled.

### Phase 6: Math and Diagram Aliases

Goal: cover math and diagram language aliases from the samples.

Tasks:

- Treat fenced `math`, `katex`, and `latex` blocks as LaTeX block render requests. Done.
- Add support for `\(...\)` inline math and `\[...\]` block math. Done.
- Decide whether `$$...$$` inside a paragraph should remain inline LaTeX or become block LaTeX based on line boundaries. Done: paragraph-local `$$...$$` is inline LaTeX; line-bounded `$$` blocks are block LaTeX.
- Map `flow`, `sequence`, and `seq` fences into the existing diagram attachment path. Done.
- Decide whether to add a generic diagram request model for hosts that need renderer-specific handling beyond the existing Mermaid placeholder/service shape. Done: `MarkdownDiagramKind` and `MarkdownDiagramRequest` alias preserve the current Mermaid service while exposing renderer-specific alias kind.
- Keep real rendering behind services:
  - Mermaid can continue through `MermaidDiagramRenderer`.
  - Flowchart/sequence can use a new `DiagramRenderer` service or no-op placeholders until a renderer product is added.

Core unit tests:

- `tokenizerPromotesDiagramAndMathFenceAliases`
- `tokenizerParsesParenAndBracketLatexDelimiters`
- `doubleDollarLineBoundariesChooseBlockOrInlineLatex`
- `diagramAliasesExposeCanonicalDiagramKind`
- `tokenizerPromotesDiagramAndMathFenceAliases` also asserts display atoms and style attachment plans for aliases.

AppKit/UIKit unit tests:

- `appKitStyleApplierMapsMermaidDiagramAttachment`
- `appKitMermaidPlaceholderRendererProducesImage`
- `uiKitAppliesImageLatexAndMermaidAttachments`
- Existing platform renderer protocols receive `MermaidDiagramRequest`/`MarkdownDiagramRequest` with alias `kind` for host-specific handling.

Acceptance:

- Math and diagram samples are recognized by Core and display as rendered attachments or safe placeholders on both platforms.

### Phase 7: Table UX Parity

Status: complete. Core, AppKit, UIKit, and fixture-derived coverage are in place.

Goal: raise table behavior toward editor-style editing while respecting native platform UX.

Tasks:

- Ensure header-only table creation on Return is covered in source and WYSIWYG mode.
- Complete toolbar/menu commands for:
  - show source,
  - insert row above/below,
  - delete row,
  - insert column before/after,
  - delete column,
  - resize table,
  - set column alignment,
  - move row/column.
- Present AppKit/UIKit table toolbar as a hierarchical surface: default row shows Show Source, Size Controls, Row Operations, Column Operations, and Alignment Operations; opening a group adds exactly one secondary toolbar row above the primary row. The AppKit floating surface sizes to visible controls instead of spanning the editor, and the UIKit surface relies on native horizontal scrolling without extra left/right chevron buttons.
- Keep Touch Bar support out of scope unless a macOS host explicitly requests it.
- Add iPhone-friendly table edit surfaces through edit menu or keyboard toolbar hooks rather than desktop floating controls.

Core unit tests:

- Existing table editing tests remain required.
- Add fixture-derived cases for header-only creation, no-leading-pipe tables, mixed alignment, inline Markdown in cells, and CJK cell content.

AppKit unit tests:

- Context menu exposes all table commands.
- Table edit notification can switch the active table to source projection without changing storage.
- Toolbar selection reports stable geometry after layout width changes.
- Keyboard shortcuts dispatch Core table commands.

UIKit unit tests:

- Edit menu exposes matching table commands.
- Table edit bus can switch the active table to source projection without changing storage.
- Toolbar selection reports stable geometry after rotation/layout width changes.
- Hardware keyboard shortcuts dispatch Core table commands where available.

Automation:

- macOS demo UI test opens a table fixture, expands Size Controls before resizing, and verifies the Show Source primary action exposes table Markdown.
- iOS demo UI test opens the same fixture, expands Size Controls before resizing, and verifies the Show Source primary action exposes table Markdown.

Acceptance:

- Table source remains normalized and editable.
- Clicking Show Source reveals only the active table as source; selecting a rendered table without that command keeps WYSIWYG table rendering.
- AppKit and UIKit expose equivalent Core commands even when UI presentation differs.

### Phase 8: Full Fixture Automation

Status: complete. Core fixture automation and macOS/iOS representative fixture UI hooks are in place.

Goal: make Markdown sample coverage part of the standard regression suite.

Core fixture tests:

- Load and parse every fixture.
- Assert no invalid ranges.
- Assert expected feature summary counts for representative fixtures:
  - `Markdown test.md`
  - `markdown格式测试.md`
  - `editor-reference/Markdown Reference.md`
  - `editor-reference/Table Editing.md`
  - `editor-reference/Draw Diagrams With Markdown.md`
  - `editor-reference/Use Images.md`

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

The following host-app features should be implemented in InchNote or host apps, not in `swift-markdown-engine`:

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
