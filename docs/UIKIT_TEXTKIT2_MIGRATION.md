# UIKit TextKit 2 Migration

Status: complete through Phase 8.

This document records how the iOS/iPadOS adapter moved from the previous
explicit TextKit 1 `UITextView` stack to a TextKit 2 implementation while
reusing the architecture pattern already proven by the macOS adapter.

The migration is intentionally staged. The editor must keep the existing
model-first contract during the transition: Core owns source text, display
projection, parsed document snapshots, transactions, undo/redo, composition
state, and render plans; UIKit remains a platform input/layout/render target.

## Current State

The macOS adapter is already TextKit 2 based:

- `NativeTextViewWrapper` explicitly creates an `NSTextView` with
  `usingTextLayoutManager: true`.
- `LayoutBridge` wraps `NSTextLayoutManager` for geometry queries.
- `LayoutBridge` delegates shared TextKit 2 range conversion, visible layout,
  content-rect, line-fragment, and hit-test helpers to
  `MarkdownEngineTextKit2Support`.
- `MarkdownTextLayoutFragment` and `MarkdownLayoutManagerDelegate` provide
  TextKit 2 fragment drawing for block-level visuals.
- AppKit-specific caret, source-block activation, rendered element debug, and
  frame/overscroll code consume TextKit 2 geometry through bounded adapter APIs.

The UIKit adapter now uses TextKit 2 by default:

- `NativeUITextViewWrapper.makeUIView` constructs `NativeUITextView` with a
  nil `NSTextContainer`, letting UIKit create the TextKit 2 stack.
- `NativeUITextView` owns a `UIKitTextKit2LayoutBridge` and exposes it through
  the shared `MarkdownTextLayoutBridge` contract.
- `UIKitTextKit2LayoutBridge` uses the same `MarkdownTextKit2Geometry` helper
  as AppKit for TextKit 2 layout manager geometry, with `UITextInput` retained
  only as a bounded UIKit fallback when TextKit 2 fragments or segments cannot
  produce usable visible-range, content-rect, line-fragment, caret, or hit-test
  geometry.
- UIKit selection movement, visible ranges, debug boxes, table/code/image
  backgrounds, caret reveal, and source-block hit-testing now go through the
  bridge or TextKit-agnostic `UITextInput` APIs.
- `Sources/MarkdownEngineUIKit` has no production `layoutManager`, glyph-range,
  or TextKit 1 stack access.

The previous explicit TextKit 1 setup was a compatibility baseline. It has been
removed.

## Reuse Strategy

The reusable part of the macOS implementation is the adapter pattern, not most
of the AppKit source files directly.

Reusable patterns:

- Keep layout geometry behind a narrow bridge object owned by the platform
  adapter.
- Put shared TextKit 2 mechanics in an Apple-platform support target, not in
  Core and not duplicated independently inside each adapter.
- Express bridge APIs in `NSRange`, `CGRect`, `CGPoint`, and semantic editor
  concepts so Core and higher-level adapter code do not depend on AppKit/UIKit
  layout classes.
- Keep TextKit 2 range conversion helpers inside the bridge/support-target
  layer.
- Treat custom drawing, rendered element debug boxes, and source-block
  hit-testing as consumers of the bridge rather than owners of TextKit objects.
- Preserve the model-first render pipeline: Core emits `EditorRenderPlan`,
  platform render adapters apply display text/attributes, and layout bridges
  answer geometry after the platform view has laid out.
- Share platform-neutral coordination in Core: viewport math,
  rendered-element overlay boxes, and IME range normalization are data-oriented
  helpers used by both AppKit and UIKit. Core also owns vertical selection
  navigation; UIKit consumes it for hardware-keyboard repeat handling, while
  AppKit keeps native `NSTextView` movement unless a platform path needs a
  custom override.

Not directly reusable:

- `NSTextView`, `NSScrollView`, `NSFont`, `NSColor`, and AppKit event handling.
- AppKit layout fragment subclasses without a UIKit-specific drawing host.
- macOS-only workarounds for windows, Writing Tools, and AppKit responder
  behavior.

## Target Architecture

Introduce a shared, platform-neutral layout bridge contract for the geometry
operations that editor behavior needs. The protocol should live outside
platform UI classes. The pure `MarkdownTextLayoutBridge` contract lives in
`MarkdownEngineCore`; the reusable `NSTextLayoutManager` implementation details
live in the small `MarkdownEngineTextKit2Support` target.

Proposed shape:

```swift
protocol MarkdownTextLayoutBridge: AnyObject {
    var documentLength: Int { get }
    var viewportBounds: CGRect { get }

    func ensureLayout(for characterRange: NSRange)
    func visibleCharacterRange(in viewport: CGRect) -> NSRange?
    func caretRect(for characterRange: NSRange) -> CGRect?
    func contentRect(for characterRange: NSRange) -> CGRect?
    func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment]
    func characterIndex(at contentPoint: CGPoint) -> Int?
}

struct MarkdownLineFragment {
    var characterRange: NSRange
    var usedRect: CGRect
    var typographicBounds: CGRect
}
```

Expected concrete implementations:

- AppKit `LayoutBridge`, backed by `MarkdownTextKit2Geometry`.
- `UIKitTextKit2LayoutBridge`, the final iOS/iPadOS bridge wrapping
  `NSTextLayoutManager` and `NSTextContentStorage`, with `UITextInput`
  geometry retained only as a bounded UIKit fallback when TextKit 2 does not
  return usable geometry for visible ranges, content rects, line fragments,
  caret rects, or hit-testing.

Normal UIKit editor code depends on `MarkdownTextLayoutBridge`, not on
`layoutManager`.

## Implementation Status

- Phase 0: complete. The TextKit 1 baseline was measured and the migration
  preserved the existing UI test coverage.
- Phase 1: complete. `MarkdownTextLayoutBridge` and `MarkdownLineFragment`
  live in `MarkdownEngineCore`, and the AppKit TextKit 2 `LayoutBridge`
  conforms to the shared contract.
- Phase 1b: complete. `MarkdownEngineTextKit2Support` now holds the reusable
  TextKit 2 layout-manager mechanics consumed by both AppKit and UIKit.
- Phase 2: complete by elimination. UIKit call sites were moved behind the
  shared bridge, then the temporary TextKit 1 compatibility path was removed.
- Phase 3: complete. `UIKitTextKit2LayoutBridge` uses shared TextKit 2 layout
  fragments and text segments for visible range, content rect, hit-test, and
  line-fragment geometry. `UITextInput` remains a bounded fallback when UIKit
  cannot produce usable TextKit 2 geometry for those queries.
- Phase 4: complete. UIKit rendered decorations and debug boxes consume bridge
  content rects, line fragments, and the shared Core overlay coordinator.
- Phase 5: complete. Source-block activation, rendered debug boxes, caret
  reveal, and repeated up/down key movement no longer call TextKit 1 glyph
  APIs; UIKit vertical movement is routed through
  `MarkdownTextSelectionNavigator`, while AppKit keeps native `NSTextView`
  movement.
- Phase 6: complete. UIKit construction uses the TextKit 2 path and no
  production UIKit source accesses `layoutManager`.
- Phase 7: complete. `retainTextKit1Stack`, `TextKit1Stack`, and the fallback
  bridge are absent.
- Phase 8: complete. Runtime and architecture guardrails verify the default
  UIKit editor path stays TextKit 2-only and geometry still flows through
  `MarkdownTextLayoutBridge`.

## Migration Phases

### Phase 0: Baseline Guardrails

Goal: make the previous TextKit 1 path explicit and measurable.

Tasks:

- Keep the explicit TextKit 1 stack in `NativeUITextViewWrapper` until the
  TextKit 2 bridge is functionally complete.
- Add a debug assertion or test grep that normal UIKit files do not create a
  default TextKit 2 `UITextView` and then access `layoutManager`.
- Keep the existing UI tests for held arrow keys, source-block activation,
  keyboard viewport movement, image/table/code backgrounds, IME flows, and
  rendered element debug boxes passing on the TextKit 1 bridge.

Exit criteria:

- No "switching to TextKit 1 compatibility mode" warning appears in the iOS UI
  test logs.
- The current TextKit 1 baseline remains green.

### Phase 1: Shared Layout Bridge Contract

Goal: establish the abstraction boundary before changing UIKit internals.

Tasks:

- Add `MarkdownTextLayoutBridge` and value types for line fragments and layout
  rectangles.
- Make the existing AppKit `LayoutBridge` conform, or add a thin adapter around
  it if direct conformance would make the AppKit file noisy.
- Document coordinate conventions:
  - content coordinates are relative to the text container/document content;
  - viewport coordinates include the current scroll offset;
  - public callers must choose one convention explicitly.

Exit criteria:

- Existing AppKit call sites can still use `LayoutBridge`, but the shared
  protocol is available and covered by unit-level tests for range clipping and
  coordinate conversion helpers.

### Phase 2: UIKit TextKit 1 Compatibility Bridge

Goal: move all previous UIKit glyph/line-fragment usage behind the new bridge
without changing runtime behavior, then remove the compatibility layer.

Tasks:

- Create `UIKitTextKit1LayoutBridge` around `NativeUITextView.layoutManager`,
  `textContainer`, and `textStorage`.
- Replace direct `layoutManager` usage in UIKit call sites with bridge calls:
  - visible character range;
  - caret/content rects;
  - table/code/image background line fragments;
  - rendered element debug boxes;
  - source-block hit-testing;
  - hardware-keyboard up/down movement;
  - caret reveal.
- Keep the bridge owned by `NativeUITextView` or coordinator state so each view
  instance has exactly one current layout bridge.

Exit criteria:

- `rg "layoutManager" Sources/MarkdownEngineUIKit` returns no production
  matches.
- iOS UI tests pass without visual behavior changes.

### Phase 3: UIKit TextKit 2 Bridge Prototype

Goal: build a parallel bridge without switching production construction yet.

Tasks:

- Add `UIKitTextKit2LayoutBridge` backed by `NSTextLayoutManager`,
  `NSTextContentStorage`, and `NSTextContainer`.
- Implement `NSRange` to `NSTextRange` conversion using `NSTextLocation`
  offsets from the content manager.
- Implement:
  - `ensureLayout(for:)` with `NSTextLayoutManager.ensureLayout(for:)`;
  - visible range by enumerating text layout fragments intersecting the
    viewport;
  - character hit-testing using layout fragments and line fragments;
  - caret/content rectangles using `enumerateTextSegments` where available;
  - line fragments by mapping `NSTextLayoutFragment` geometry to
    `MarkdownLineFragment`.
- Keep `UITextInput` geometry as a narrow fallback for invalid or missing
  TextKit 2 rects and caret-derived vertical navigation points, but not as the
  primary geometry path for rendered element hit-testing or decoration layout.
- Keep TextKit 2 as the only production path once the bridge is stable.

Exit criteria:

- The bridge compiles and is exercised by iOS UI tests.

### Phase 4: TextKit 2 Rendering Path for UIKit Decorations

Goal: move block-level decoration geometry to TextKit 2 bridge output.

Tasks:

- Rework table, code-block, image, LaTeX, blockquote, and task-list background
  geometry to consume `MarkdownLineFragment` and content rects from the bridge.
- Keep drawing ownership in UIKit views/layers, not in Core.
- If UIKit cannot subclass layout fragments in the same practical way as
  AppKit, use overlay layers or `draw(_:)` hooks fed by the TextKit 2 bridge.
- Preserve keyboard-inset-adjusted visible coordinates for rendered element
  debug boxes.

Exit criteria:

- The same rendered element debug data is produced by both the TextKit 1 and
  TextKit 2 bridges.
- UI tests verify table and image backgrounds stay synchronized with scrolling
  and keyboard viewport changes.

### Phase 5: Selection, Hit-Testing, and Key Movement

Goal: make caret movement independent of TextKit 1 glyph APIs.

Tasks:

- Route source-block activation, visual end-click behavior, inline source
  reveal, and rendered element selection through the shared bridge.
- Reimplement hardware-keyboard up/down movement using TextKit 2 line and
  segment geometry.
- Preserve the previous vertical intent column across repeated up/down key
  events.
- Avoid full display projection on selection-only moves unless the active token
  set actually changes.

Exit criteria:

- Held up/down arrow UI tests pass from the default document bottom through
  blockquote, code block, table, image, and top-of-document cases.
- Repeated key movement does not bounce between source and rendered display
  states.

### Phase 6: Switch UIKit Construction

Goal: opt the iOS adapter into TextKit 2 only after normal code no longer
depends on TextKit 1 layout.

Tasks:

- Replace the explicit TextKit 1 stack with a TextKit 2 `UITextView` creation
  path.
- Avoid the `layoutManager` property outside the temporary TextKit 1 bridge.
- Re-run UI tests and scan logs for compatibility-mode fallback warnings.

Exit criteria:

- No TextKit 1 compatibility warning appears when iOS UI tests run.
- `rg "layoutManager" Sources/MarkdownEngineUIKit` has no production call
  sites.

### Phase 7: Remove TextKit 1 Fallback

Goal: complete the migration once the TextKit 2 path is stable.

Tasks:

- Remove `retainTextKit1Stack`, `TextKit1Stack`, and the compatibility bridge.
- Delete fallback-only tests and update architecture documentation.
- Keep performance tests around selection movement and rendered decoration
  scrolling.

Exit criteria:

- UIKit runs exclusively on TextKit 2.
- Performance for repeated arrow movement and keyboard-driven scrolling is at
  least equal to the explicit TextKit 1 baseline.

### Phase 8: TextKit 2-Only Hardening

Goal: make the completed migration harder to regress.

Tasks:

- Add a DemoIOS UI test that observes the real editor debug stream and asserts
  the running app reports TextKit 2 plus the UIKit TextKit 2 bridge.
- In that same executable UI-test path, exercise bridge-backed document
  length, content rect, visible range, hit testing, and line-fragment geometry
  without touching `layoutManager`.
- Keep the architecture test that scans `Sources/MarkdownEngineUIKit` for
  forbidden TextKit 1 APIs.
- Continue scanning iOS UI test logs for compatibility-mode warnings and range
  exceptions.

Exit criteria:

- DemoIOS UI tests prove the app-level editor instance reports TextKit 2 and
  `UIKitTextKit2LayoutBridge` at runtime, and that the shared bridge returns
  usable visible range, content rect, hit-test, and line-fragment geometry.
- `Sources/MarkdownEngineUIKit` still has no production `layoutManager`,
  glyph-range, `NSLayoutManager`, or TextKit 1 stack access.
- iOS Demo focused UI tests still pass without `TextKit 1 compatibility mode`,
  `_UITextViewEnablingCompatibilityMode`, or `NSRangeException` log output.

## Validation Matrix

Required automated coverage:

- Default document: held up/down arrow movement across every rendered element.
- Default document: tap/click at element box horizontal end plus 20 points,
  covering already-editing and inactive states.
- Source-block activation and deactivation for inline code, fenced code,
  blockquote, links, wiki links, images, LaTeX, lists, tables, and task lists.
- Empty-line typing with and without IME.
- Empty-line typing between element pairs with and without IME.
- Delete at line start where the previous line contains each supported element.
- Select all then Delete on the default document.
- Keyboard viewport changes while table, image, code block, and other rendered
  decorations are visible.
- Repeated selection changes must not produce `NSRangeException`,
  compatibility-mode warnings, or stale rendered element boxes.

Useful log checks:

- `TextKit 1 compatibility mode`
- `_UITextViewEnablingCompatibilityMode`
- `NSRangeException`
- `Selection projection applying`
- `Selection sync complete`
- `Caret revealed`
- `Source block tap`

## Performance Requirements

The TextKit 2 path must not make cursor movement slower. Selection-only work
should remain incremental:

- Do not recompute the full render plan for every selection move.
- Keep parsed document snapshots and display mappings cached in
  `EditorSession`.
- Coalesce or cancel stale selection-derived work when repeated arrow events
  arrive.
- Only refresh rendered decorations when viewport, active token set, text
  content, or relevant style inputs change.
- Keep geometry queries scoped to visible ranges or the target element range.

## Rollback Plan

Phase 7 removed the TextKit 1 fallback. If a severe TextKit 2 regression is
found later, rollback should happen as a normal source revert of this migration,
not as a hidden runtime switch. New UIKit geometry call sites must continue to
use `MarkdownTextLayoutBridge` or TextKit-agnostic `UITextInput` APIs.
