//
//  NativeTextViewWrapper.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Brings the editor into SwiftUI and wires up the text view with the
// right setup, styling, and callbacks.
//
// Public selection / replacement value types live in
// `NativeTextViewSelectionTypes.swift`.
import SwiftUI
import AppKit
import MarkdownEngineCore

/// SwiftUI bridge for MarkdownEngine's AppKit-backed editor.
///
/// Wraps a TextKit 2 `NSTextView` inside an `NSScrollView` and exposes a
/// SwiftUI-friendly API of bindings (text, link state, replacement requests)
/// and callback closures (link clicks, caret movement, inline-selection and
/// code-block change notifications). All visual styling and external
/// dependencies are routed through ``MarkdownEditorConfiguration``.
public struct NativeTextViewWrapper: NSViewRepresentable {
    public typealias Coordinator = NativeTextViewCoordinator
    public typealias NSViewType = NSScrollView

    /// Two-way binding to the document text in storage form
    /// (`[[Name|<id>]]` for wiki-links). The engine keeps display and
    /// storage forms in sync internally.
    @Binding public var text: String
    /// Becomes `true` while the caret is inside a `[[Name]]` link's content
    /// range, so embedders can show a contextual UI (e.g. a popover).
    @Binding public var isWikiLinkActive: Bool
    /// Push a replacement into the editor by setting this to a non-nil value;
    /// the engine applies it on the next update and then clears the binding.
    @Binding public var pendingInlineReplacement: InlineReplacementRequest?
    /// The full editor configuration (theme + services + style toggles). Engine
    /// embedders construct this themselves and pass it in; the wrapper does
    /// not read UserDefaults or know about app-specific colors/services.
    public var configuration: MarkdownEditorConfiguration
    /// PostScript name of the base font used for body text.
    public var fontName: String
    /// Base font size in points. Headings, code blocks, and LaTeX are scaled
    /// off this value via ``MarkdownEditorConfiguration``.
    public var fontSize: CGFloat
    /// Opaque document identifier. Changing this invalidates undo history
    /// and resets per-document editor state. Set a stable, unique value
    /// per document when displaying multiple editors so pending
    /// replacements and undo stay scoped to each editor.
    public var documentId: String
    /// When `false` the editor renders read-only with no caret.
    public var isEditable: Bool
    /// Optional paste hook. Return a Markdown image-embed string (e.g.
    /// `"![[my-image]]"`) to insert at the caret, or `nil` to fall through
    /// to the system's default plain-text paste.
    public var onPasteImage: ((NSPasteboard) -> String?)?
    /// Optional file-drop hook. The engine computes the proposed insertion
    /// range from the drop location; embedders convert file URLs into Markdown
    /// snippets and return the text to insert at that range.
    public var onFileDrop: ((MarkdownEditorFileDropContext) -> String?)?

    /// Fires when the user clicks a `[[Name]]` link. The argument is the
    /// resolved opaque identifier (or the display name when no resolver
    /// was supplied).
    public var onLinkClick: ((String) -> Void)?
    /// Fires whenever the caret rect inside an active wiki-link changes,
    /// so embedders can position a follow-the-caret UI.
    public var onCaretRectChange: ((CGRect) -> Void)?
    /// Fires when the editor's storage-coordinate selection changes.
    public var onSelectionRangeChange: ((NSRange) -> Void)?
    /// Fires when the caret enters or leaves a `[[Name]]` or `![[…]]`
    /// token. `nil` means the caret is no longer inside such a token.
    public var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
    /// Fires when the set of visible code blocks changes, so embedders can
    /// overlay copy buttons (see ``CodeBlockButton``).
    public var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
    /// Fires when the caret enters, moves inside, or leaves a table so
    /// embedders can render a table toolbar.
    public var onTableSelectionChange: ((TableSelection?) -> Void)?

    public init(
        text: Binding<String>,
        isWikiLinkActive: Binding<Bool> = .constant(false),
        pendingInlineReplacement: Binding<InlineReplacementRequest?> = .constant(nil),
        configuration: MarkdownEditorConfiguration = .default,
        fontName: String = "SF Pro",
        fontSize: CGFloat = 16,
        documentId: String = "default",
        isEditable: Bool = true,
        onPasteImage: ((NSPasteboard) -> String?)? = nil,
        onFileDrop: ((MarkdownEditorFileDropContext) -> String?)? = nil,
        onLinkClick: ((String) -> Void)? = nil,
        onCaretRectChange: ((CGRect) -> Void)? = nil,
        onSelectionRangeChange: ((NSRange) -> Void)? = nil,
        onInlineSelectionChange: ((InlineSelectionState?) -> Void)? = nil,
        onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)? = nil,
        onTableSelectionChange: ((TableSelection?) -> Void)? = nil
    ) {
        self._text = text
        self._isWikiLinkActive = isWikiLinkActive
        self._pendingInlineReplacement = pendingInlineReplacement
        self.configuration = configuration
        self.fontName = fontName
        self.fontSize = fontSize
        self.documentId = documentId
        self.isEditable = isEditable
        self.onPasteImage = onPasteImage
        self.onFileDrop = onFileDrop
        self.onLinkClick = onLinkClick
        self.onCaretRectChange = onCaretRectChange
        self.onSelectionRangeChange = onSelectionRangeChange
        self.onInlineSelectionChange = onInlineSelectionChange
        self.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        self.onTableSelectionChange = onTableSelectionChange
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ClampedScrollView()
        scrollView.identifier = NSUserInterfaceItemIdentifier("markdown-native-scroll-view")
        scrollView.setAccessibilityIdentifier("markdown-native-scroll-view")
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = configuration.scrollers.hasVerticalScroller
        scrollView.hasHorizontalScroller = configuration.scrollers.hasHorizontalScroller
        scrollView.autohidesScrollers = configuration.scrollers.autohidesScrollers
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(
            top: configuration.safeAreaInsets.top,
            left: configuration.safeAreaInsets.leading,
            bottom: configuration.safeAreaInsets.bottom,
            right: configuration.safeAreaInsets.trailing
        )

        // Opt into TextKit 2 explicitly. `init(frame:)` can produce a TextKit 1
        // stack on older supported macOS releases, leaving `textLayoutManager`
        // nil at runtime.
        let textView = NativeTextView(usingTextLayoutManager: true)
        textView.identifier = NSUserInterfaceItemIdentifier("markdown-native-text-view")
        textView.setAccessibilityIdentifier("markdown-native-text-view")
        textView.setAccessibilityLabel("Markdown Editor")
        textView.setAccessibilityHelp("Edit Markdown content.")

        // Configure the TextKit 2 text container.
        guard let textContainer = textView.textContainer,
              let textLayoutManager = textView.textLayoutManager else {
            fatalError("NSTextView did not create a TextKit 2 stack on this OS version")
        }
        textContainer.lineFragmentPadding = 0
        textView.textContainerInset = NSSize(
            width: configuration.textInsets.horizontal,
            height: configuration.textInsets.vertical
        )
        textContainer.heightTracksTextView = false
        configureTextLayout(textView, in: scrollView, configuration: configuration)

        let layoutDelegate = MarkdownLayoutManagerDelegate()
        context.coordinator.layoutDelegate = layoutDelegate
        textLayoutManager.delegate = layoutDelegate
        textView.configuration = configuration
        textView.overscrollPercent = configuration.overscroll.percent
        textView.maxOverscrollPoints = configuration.overscroll.maxPoints
        textView.minOverscrollPoints = configuration.overscroll.minPoints
        context.coordinator.configuration = configuration
        textView.insertionPointColor = configuration.theme.bodyText
        textView.isEditable = isEditable
        textView.isSelectable = isEditable
        textView.isRichText = true
        let initialState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: configuration.editingMode,
            configuration: configuration.coreConfiguration,
            emojiResolver: configuration.services.emoji
        )
        AppKitRenderAdapter.applyDisplayText(initialState.display, to: textView)
        textView.delegate = context.coordinator
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.postsFrameChangedNotifications = true
        textView.autoresizingMask = [.width]
        textView.backgroundColor = .clear
        let font = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        textView.font = font
        textView.baseFont = font
        textView.allowsUndo = true
        configureAutomaticTextChecking(textView, editingMode: configuration.editingMode)
        textView.onPasteImage = onPasteImage
        textView.onFileDrop = onFileDrop
        textView.registerForDraggedTypes([.fileURL])
        textView.markdownClipboardSourceProvider = { [weak coordinator = context.coordinator] displayRange, displayText in
            coordinator?.markdownSourceForClipboard(displayRange: displayRange, displayText: displayText)
        }
        textView.performCoreUndo = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return false }
            return coordinator.performCoreUndo(in: textView)
        }
        textView.performCoreRedo = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return false }
            return coordinator.performCoreRedo(in: textView)
        }
        textView.performTableEdit = { [weak coordinator = context.coordinator] command in
            guard let coordinator else { return false }
            return coordinator.applyTableEdit(command, actionName: tableActionName(for: command))
        }
        if #available(macOS 15.1, *) {
            textView.writingToolsBehavior = .complete
        }
        // Create TextKit 2 layout bridge
        let bridge = LayoutBridge(textLayoutManager)
        context.coordinator.layoutBridge = bridge
        textView.layoutBridge = bridge

        scrollView.documentView = textView
        configureTextLayout(textView, in: scrollView, configuration: configuration)
        if let visibleRange = bridge.visibleCharacterRange(in: textView.visibleRect),
           visibleRange.length > 0 {
            bridge.ensureLayout(for: visibleRange)
        } else {
            textLayoutManager.textViewportLayoutController.layoutViewport()
        }

        let initialScrollBefore = scrollView.contentView.bounds.origin
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentInsets.top))
        scrollView.clampToInsets()
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let initialScrollAfter = scrollView.contentView.bounds.origin
        if abs(initialScrollBefore.x - initialScrollAfter.x) > 0.5
            || abs(initialScrollBefore.y - initialScrollAfter.y) > 0.5 {
            markdownEditorLogger.debug(
                "Scroll command. reason=makeNSView.initialTop, before=(\(initialScrollBefore.x, privacy: .public), \(initialScrollBefore.y, privacy: .public)), after=(\(initialScrollAfter.x, privacy: .public), \(initialScrollAfter.y, privacy: .public)), textLength=\((initialState.storage as NSString).length, privacy: .public)"
            )
        }
        if configuration.editingMode == .wysiwyg {
            context.coordinator.isProgrammaticEdit = true
            textView.setSelectedRangeIfNeeded(NSRange(location: 0, length: 0))
            context.coordinator.isProgrammaticEdit = false
            context.coordinator.selectionEntryOrigin = .programmatic
            textView.beginInitialWYSIWYGTopLock(
                origin: initialScrollAfter,
                selection: NSRange(location: 0, length: 0),
                reason: "makeNSView.initialWYSIWYG"
            )
        }

        context.coordinator.textView = textView
        context.coordinator.displayState = initialState
        context.coordinator.wikiLinkMetadata = initialState.wikiLinkMetadata
        context.coordinator.onCaretRectChange = onCaretRectChange
        context.coordinator.onSelectionRangeChange = onSelectionRangeChange
        context.coordinator.onInlineSelectionChange = onInlineSelectionChange
        context.coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        context.coordinator.onTableSelectionChange = onTableSelectionChange

        textView.recalcOverscroll(for: scrollView)
        scrollView.contentView.postsBoundsChangedNotifications = true
        var lastObservedViewportWidth = scrollView.contentView.bounds.width
        var lastObservedScrollOrigin = scrollView.contentView.bounds.origin
        var isHandlingFrameChange = false
        var isHandlingBoundsChange = false
        let coordinator = context.coordinator
        coordinator.scrollViewObserverTokens.forEach(NotificationCenter.default.removeObserver(_:))
        coordinator.scrollViewObserverTokens.removeAll(keepingCapacity: true)
        let frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: scrollView.contentView,
            queue: nil
        ) { [weak scrollView, weak textView, weak coordinator] _ in
            guard let scrollView, let textView, let coordinator else { return }
            if isHandlingFrameChange {
                // Several scroll-correction paths intentionally call scroll(to:)
                // from inside observers. AppKit can post a nested frame change
                // synchronously for that scroll; treating it like a fresh event
                // can recurse through layout/clamp/restore until the main-thread
                // stack overflows. Record the new origin and let the outer pass
                // finish the expensive derived work once.
                lastObservedScrollOrigin = scrollView.contentView.bounds.origin
                return
            }
            isHandlingFrameChange = true
            defer { isHandlingFrameChange = false }
            let diagnosticsActive = textView.isSourcePasteDiagnosticsActive
            let observerStart = CFAbsoluteTimeGetCurrent()
            let recentKeyboardTrace = coordinator.lastKeyboardNavigationTraceID > 0
                && observerStart - coordinator.lastKeyboardNavigationTraceStartedAt < 1.5
            let traceMentionsTable = coordinator.lastKeyboardNavigationTraceBoundary.contains("table")
                || coordinator.wysiwygInteractionState.description.contains("table")
            let shouldTraceKeyboardViewport = diagnosticsActive || recentKeyboardTrace || traceMentionsTable
            if shouldTraceKeyboardViewport {
                markdownEditorLogger.debug(
                    "Keyboard viewport frame observer begin. \(coordinator.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipFrame.begin"), privacy: .public)}"
                )
            }
            if diagnosticsActive {
                textView.markSourcePasteDiagnostics("clipFrameDidChange.begin")
            }
            defer {
                let totalMS = (CFAbsoluteTimeGetCurrent() - observerStart) * 1_000
                if diagnosticsActive || totalMS > 20 {
                    markdownEditorLogger.debug(
                        "Source paste clip frame observer. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), viewportWidth=\(scrollView.contentView.bounds.width, privacy: .public), textFrame=(\(textView.frame.size.width, privacy: .public), \(textView.frame.size.height, privacy: .public))"
                    )
                    if diagnosticsActive {
                        textView.markSourcePasteDiagnostics("clipFrameDidChange.end")
                    }
                }
                if shouldTraceKeyboardViewport {
                    markdownEditorLogger.debug(
                        "Keyboard viewport frame observer end. totalMS=\(totalMS, privacy: .public), \(coordinator.keyboardNavigationTraceDebugFields(textView: textView), privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipFrame.end"), privacy: .public)}"
                    )
                }
            }
            // Refresh code-block overlays only on real viewport width changes, not on TextKit height-only echoes during typing.
            let newWidth = scrollView.contentView.bounds.width
            if abs(newWidth - lastObservedViewportWidth) > 0.5 {
                lastObservedViewportWidth = newWidth
                configureTextLayout(textView, in: scrollView, configuration: textView.configuration)
                coordinator.restyleTablesStyledAtAnotherWidth(in: textView)
                textView.invalidateLineNumberRuler()
                coordinator.didEnsureLayoutForCurrentDocument = false
                coordinator.updateCodeBlockSelection(textView: textView)
                coordinator.updateTableSelection(textView: textView)
            }
            // Only react with overscroll recalc when the viewport itself resizes
            // (window resize). Without this guard, TextKit-induced textView frame
            // changes echo back here and re-trigger recalcOverscroll, causing a
            // 149pt height oscillation after clicks.
            guard abs(textView.frame.height - scrollView.contentView.bounds.height) > 1 else { return }
            textView.recalcOverscroll(for: scrollView)
            scrollView.clampToInsets()
            textView.invalidateLineNumberRuler()
        }
        coordinator.scrollViewObserverTokens.append(frameObserver)
        let boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: nil
        ) { [weak scrollView, weak textView, weak coordinator] _ in
            guard let scrollView, let textView, let coordinator else { return }
            if isHandlingBoundsChange {
                // Synchronous scroll corrections inside this observer post a
                // nested bounds change before the outer pass has finished. Skip
                // derived work for the nested notification to avoid recursively
                // walking layout -> clamp -> scroll(to:) -> boundsDidChange.
                lastObservedScrollOrigin = scrollView.contentView.bounds.origin
                return
            }
            isHandlingBoundsChange = true
            defer { isHandlingBoundsChange = false }
            let diagnosticsActive = textView.isSourcePasteDiagnosticsActive
            let observerStart = CFAbsoluteTimeGetCurrent()
            let previousOrigin = lastObservedScrollOrigin
            let currentOrigin = scrollView.contentView.bounds.origin
            let scrollDeltaX = currentOrigin.x - previousOrigin.x
            let scrollDeltaY = currentOrigin.y - previousOrigin.y
            let recentKeyboardTrace = coordinator.lastKeyboardNavigationTraceID > 0
                && observerStart - coordinator.lastKeyboardNavigationTraceStartedAt < 1.5
            let traceMentionsTable = coordinator.lastKeyboardNavigationTraceBoundary.contains("table")
                || coordinator.wysiwygInteractionState.description.contains("table")
            let shouldTraceKeyboardViewport = diagnosticsActive || recentKeyboardTrace || traceMentionsTable
            let keyboardTraceDebug = coordinator.keyboardNavigationTraceDebugFields(
                textView: textView,
                currentScroll: currentOrigin
            )
            if shouldTraceKeyboardViewport {
                markdownEditorLogger.debug(
                    "Keyboard viewport bounds observer begin. from=(\(previousOrigin.x, privacy: .public), \(previousOrigin.y, privacy: .public)), to=(\(currentOrigin.x, privacy: .public), \(currentOrigin.y, privacy: .public)), delta=(\(scrollDeltaX, privacy: .public), \(scrollDeltaY, privacy: .public)), \(keyboardTraceDebug, privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipBounds.begin"), privacy: .public)}"
                )
            }
            if abs(scrollDeltaX) > 0.5 || abs(scrollDeltaY) > 0.5 {
                if textView.restoreInitialWYSIWYGTopBoundsChangeIfNeeded(currentEvent: NSApplication.shared.currentEvent) {
                    lastObservedScrollOrigin = scrollView.contentView.bounds.origin
                    return
                }
                if textView.restorePostClickSuppressedBoundsChangeIfNeeded(currentEvent: NSApplication.shared.currentEvent) {
                    lastObservedScrollOrigin = scrollView.contentView.bounds.origin
                    return
                }
                if textView.restoreTypingViewportAnchorBoundsChangeIfNeeded(
                    previousOrigin: previousOrigin,
                    currentOrigin: currentOrigin,
                    currentEvent: NSApplication.shared.currentEvent
                ) {
                    lastObservedScrollOrigin = scrollView.contentView.bounds.origin
                    return
                }
                let selectedRange = textView.selectedRange()
                let scrollEventDebug = textView.debugScrollEventDescription(NSApplication.shared.currentEvent)
                coordinator.recordScrollBoundsChangeForKeyboardTrace(
                    previousOrigin: previousOrigin,
                    currentOrigin: currentOrigin,
                    selectedRange: selectedRange,
                    textView: textView,
                    event: NSApplication.shared.currentEvent
                )
                markdownEditorLogger.debug(
                    "Scroll bounds changed. from=(\(previousOrigin.x, privacy: .public), \(previousOrigin.y, privacy: .public)), to=(\(currentOrigin.x, privacy: .public), \(currentOrigin.y, privacy: .public)), delta=(\(scrollDeltaX, privacy: .public), \(scrollDeltaY, privacy: .public)), \(scrollEventDebug, privacy: .public), selected=(\(selectedRange.location, privacy: .public), \(selectedRange.length, privacy: .public)), textLength=\((textView.string as NSString).length, privacy: .public), activeTokens=\(coordinator.activeTokenIndices.count, privacy: .public), windowKey=\((textView.window?.isKeyWindow ?? false), privacy: .public), firstResponderIsTextView=\((textView.window?.firstResponder === textView), privacy: .public), \(keyboardTraceDebug, privacy: .public)"
                )
                if coordinator.lastKeyboardNavigationTraceID > 0,
                   CFAbsoluteTimeGetCurrent() - coordinator.lastKeyboardNavigationTraceStartedAt < 1.5 {
                    markdownEditorLogger.debug(
                        "Scroll bounds changed keyboard visibility. \(textView.keyboardNavigationVisibilitySnapshot(reason: "boundsChanged", selection: selectedRange), privacy: .public), \(keyboardTraceDebug, privacy: .public)"
                    )
                }
                markdownEditorUITestLog(
                    "Scroll bounds changed. from=(\(previousOrigin.x), \(previousOrigin.y)), to=(\(currentOrigin.x), \(currentOrigin.y)), delta=(\(scrollDeltaX), \(scrollDeltaY)), \(scrollEventDebug), selected=(\(selectedRange.location), \(selectedRange.length)), textLength=\((textView.string as NSString).length), activeTokens=\(coordinator.activeTokenIndices.count), windowKey=\(textView.window?.isKeyWindow ?? false), firstResponderIsTextView=\(textView.window?.firstResponder === textView), \(keyboardTraceDebug)"
                )
                lastObservedScrollOrigin = currentOrigin
            }
            if diagnosticsActive {
                textView.markSourcePasteDiagnostics("clipBoundsDidChange.begin")
            }
            defer {
                let totalMS = (CFAbsoluteTimeGetCurrent() - observerStart) * 1_000
                if diagnosticsActive || totalMS > 20 {
                    markdownEditorLogger.debug(
                        "Source paste clip bounds observer. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), bounds=(\(scrollView.contentView.bounds.origin.x, privacy: .public), \(scrollView.contentView.bounds.origin.y, privacy: .public), \(scrollView.contentView.bounds.size.width, privacy: .public), \(scrollView.contentView.bounds.size.height, privacy: .public))"
                    )
                    if diagnosticsActive {
                        textView.markSourcePasteDiagnostics("clipBoundsDidChange.end")
                    }
                }
            }
            textView.ensureVisibleLayout()
            if shouldTraceKeyboardViewport {
                markdownEditorLogger.debug(
                    "Keyboard viewport bounds observer afterEnsure. \(keyboardTraceDebug, privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipBounds.afterEnsure"), privacy: .public)}"
                )
            }
            if textView.activePointerScrollLockOrigin != nil {
                markdownEditorLogger.debug(
                    "Scroll bounds observer pointer layout after ensure. \(textView.pointerLayoutDebugSnapshot(reason: "boundsObserver.afterEnsureVisible"), privacy: .public)"
                )
            }
            textView.invalidateLineNumberRuler()
            if coordinator.isWritingToolsActive {
                coordinator.fixWritingToolsChildWindowIfNeeded(textView: textView)
            }
            scrollView.clampToInsets()
            if shouldTraceKeyboardViewport {
                markdownEditorLogger.debug(
                    "Keyboard viewport bounds observer afterClamp. \(coordinator.keyboardNavigationTraceDebugFields(textView: textView, currentScroll: scrollView.contentView.bounds.origin), privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipBounds.afterClamp"), privacy: .public)}"
                )
            }
            if textView.activePointerScrollLockOrigin != nil {
                markdownEditorLogger.debug(
                    "Scroll bounds observer pointer layout after clamp. \(textView.pointerLayoutDebugSnapshot(reason: "boundsObserver.afterClamp"), privacy: .public)"
                )
            }
            coordinator.refreshActiveLinkCaretRect()
            coordinator.updateCodeBlockSelection(textView: textView)
            coordinator.updateTableSelection(textView: textView)
            if shouldTraceKeyboardViewport {
                markdownEditorLogger.debug(
                    "Keyboard viewport bounds observer afterDerived. \(coordinator.keyboardNavigationTraceDebugFields(textView: textView, currentScroll: scrollView.contentView.bounds.origin), privacy: .public), viewport={\(textView.keyboardVisualViewportSnapshot(reason: "clipBounds.afterDerived"), privacy: .public)}"
                )
            }
        }
        coordinator.scrollViewObserverTokens.append(boundsObserver)
        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        let updateStart = CFAbsoluteTimeGetCurrent()
        let diagnosticsTextView = textView as? NativeTextView
        let diagnosticsActive = diagnosticsTextView?.isSourcePasteDiagnosticsActive ?? false
        if diagnosticsActive {
            diagnosticsTextView?.markSourcePasteDiagnostics("swiftUI.updateNSView.begin")
            markdownEditorLogger.debug(
                "Source paste updateNSView begin. documentIdChanged=\((context.coordinator.documentId != documentId), privacy: .public), textLength=\((text as NSString).length, privacy: .public), textViewLength=\((textView.string as NSString).length, privacy: .public), lastSyncedLength=\((context.coordinator.lastSyncedText as NSString).length, privacy: .public)"
            )
        }
        defer {
            let totalMS = (CFAbsoluteTimeGetCurrent() - updateStart) * 1_000
            if diagnosticsActive || totalMS > 20 {
                markdownEditorLogger.debug(
                    "Source paste updateNSView end. active=\(diagnosticsActive, privacy: .public), totalMS=\(totalMS, privacy: .public), textLength=\((text as NSString).length, privacy: .public), textViewLength=\((textView.string as NSString).length, privacy: .public), lastSyncedLength=\((context.coordinator.lastSyncedText as NSString).length, privacy: .public)"
                )
                if diagnosticsActive {
                    diagnosticsTextView?.markSourcePasteDiagnostics("swiftUI.updateNSView.end")
                }
            }
        }

        let isNodeSwitch = context.coordinator.documentId != documentId
        let coordinator = context.coordinator
        coordinator.rebind(text: $text, isWikiLinkActive: $isWikiLinkActive)
        coordinator.onLinkClick = onLinkClick
        coordinator.onCaretRectChange = onCaretRectChange
        coordinator.onSelectionRangeChange = onSelectionRangeChange
        coordinator.onInlineSelectionChange = onInlineSelectionChange
        coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        coordinator.onTableSelectionChange = onTableSelectionChange
        let wtActive: Bool = {
            if #available(macOS 15.0, *), textView.isWritingToolsActive { return true }
            return context.coordinator.isWritingToolsActive
        }()

        if wtActive && isNodeSwitch {
            // User switched files while Writing Tools was active — discard the
            // WT session so it doesn't overwrite the wrong node.
            // Keep wtStartDocumentId so textViewWritingToolsDidEnd can detect the
            // node mismatch and discard the results.
            context.coordinator.isWritingToolsActive = false
        } else if wtActive {
            // WT active on the same node — don't interfere with the session.
            return
        }

        let editingModeChanged = coordinator.configuration.editingMode != configuration.editingMode
        let fontChanged = coordinator.fontName != fontName || coordinator.fontSize != fontSize
        let liveSource = coordinator.pendingPlainTypingBatch?.currentSourceText ?? coordinator.lastSyncedText
        let replacingSource = isNodeSwitch || liveSource != text
        if replacingSource {
            coordinator.isProgrammaticEdit = true
            (textView as? NativeTextView)?.prepareForDocumentReplacement()
            coordinator.invalidateDocumentWork()
            coordinator.isProgrammaticEdit = false
        } else if (editingModeChanged || fontChanged), coordinator.pendingPlainTypingBatch != nil {
            coordinator.flushPendingPlainTypingBatch(reason: "configurationChange", textView: textView)
        }

        if let bottomTextView = nsView.documentView as? NativeTextView {
            bottomTextView.onPasteImage = onPasteImage
            bottomTextView.onFileDrop = onFileDrop
            bottomTextView.markdownClipboardSourceProvider = { [weak coordinator = context.coordinator] displayRange, displayText in
                coordinator?.markdownSourceForClipboard(displayRange: displayRange, displayText: displayText)
            }
        }
        if nsView.hasVerticalScroller != configuration.scrollers.hasVerticalScroller {
            nsView.hasVerticalScroller = configuration.scrollers.hasVerticalScroller
        }
        if nsView.hasHorizontalScroller != configuration.scrollers.hasHorizontalScroller {
            nsView.hasHorizontalScroller = configuration.scrollers.hasHorizontalScroller
        }
        if nsView.autohidesScrollers != configuration.scrollers.autohidesScrollers {
            nsView.autohidesScrollers = configuration.scrollers.autohidesScrollers
        }
        let desiredTextInset = NSSize(
            width: configuration.textInsets.horizontal,
            height: configuration.textInsets.vertical
        )
        if textView.textContainerInset != desiredTextInset {
            textView.textContainerInset = desiredTextInset
        }
        if let nativeTextView = nsView.documentView as? NativeTextView {
            configureTextLayout(nativeTextView, in: nsView, configuration: configuration)
            context.coordinator.restyleTablesStyledAtAnotherWidth(in: nativeTextView)
        }
        // Refresh services/theme when the embedder hands us a new configuration
        // (e.g. when the available wiki-link targets change). Cheap pointer-/
        // value-based comparison; full equality isn't required because the
        // embedder is the source of truth.
        if context.coordinator.configuration.services.images.fingerprint()
            != configuration.services.images.fingerprint()
            || context.coordinator.configuration.services.diagrams.fingerprint()
            != configuration.services.diagrams.fingerprint() {
            context.coordinator.configuration.services = configuration.services
            (nsView.documentView as? NativeTextView)?.configuration.services = configuration.services
        }
        let sourceSelectionToRestore: NSRange? = {
            guard !replacingSource, editingModeChanged || fontChanged else { return nil }
            let displaySelection = textView.selectedRange()
            return context.coordinator.displayState?.storageRange(forDisplayRange: displaySelection)
                ?? displaySelection
        }()
        context.coordinator.configuration = configuration
        (nsView.documentView as? NativeTextView)?.configuration = configuration
        configureAutomaticTextChecking(textView, editingMode: configuration.editingMode)
        textView.isEditable = isEditable
        textView.isSelectable = isEditable
        textView.insertionPointColor = isEditable ? context.coordinator.configuration.theme.bodyText : .clear
        defer {
            if let pendingInlineReplacement {
                applyPendingInlineReplacement(pendingInlineReplacement, coordinator: coordinator, textView: textView)
            }
        }
        if let pendingPlainTypingBatch = context.coordinator.pendingPlainTypingBatch,
           configuration.editingMode == .wysiwyg,
           !isNodeSwitch,
           !fontChanged,
           !editingModeChanged,
           text == pendingPlainTypingBatch.currentSourceText,
           textView.string == pendingPlainTypingBatch.currentDisplayText {
            if diagnosticsActive {
                diagnosticsTextView?.markSourcePasteDiagnostics("swiftUI.updateNSView.skipPendingPlainTyping")
                markdownEditorLogger.debug(
                    "WYSIWYG updateNSView skipped pending plain typing. batchID=\(pendingPlainTypingBatch.id, privacy: .public), bindingLength=\((text as NSString).length, privacy: .public), displayLength=\((textView.string as NSString).length, privacy: .public), lastSyncedLength=\((context.coordinator.lastSyncedText as NSString).length, privacy: .public)"
                )
            }
            return
        }
        if context.coordinator.didInitialFormatting
            && !replacingSource
            && context.coordinator.lastSyncedText == text
            && !fontChanged
            && !editingModeChanged {
            return
        }
        if fontChanged || editingModeChanged {
            context.coordinator.didInitialFormatting = false
        }
        let previousSyncedText = liveSource
        let shouldCenterExternalAppend = !isNodeSwitch
            && !fontChanged
            && !editingModeChanged
            && text.hasPrefix(previousSyncedText)
            && (text as NSString).length > (previousSyncedText as NSString).length
        if isNodeSwitch {
            context.coordinator.documentId = documentId
            coordinator.lastAppliedInlineReplacementID = nil
            coordinator.lastPublishedTableSelection = nil
            coordinator.cachedCodeBlockTokens = []
            context.coordinator.editorSession = EditorSession(
                documentId: documentId,
                text: text,
                configuration: configuration.coreConfiguration
            )
            textView.undoManager?.removeAllActions()
            coordinator.isProgrammaticEdit = true
            textView.setSelectedRangeIfNeeded(NSRange(location: 0, length: 0))
            coordinator.isProgrammaticEdit = false
            context.coordinator.didInitialFormatting = false
            context.coordinator.didEnsureLayoutForCurrentDocument = false
            context.coordinator.resetImageEmbedState()
            // Reset scroll to top of content so the previous file's scrollY
            // doesn't leak into a (potentially shorter) new file.
            let before = nsView.contentView.bounds.origin
            nsView.contentView.scroll(to: NSPoint(x: 0, y: -nsView.contentInsets.top))
            nsView.reflectScrolledClipView(nsView.contentView)
            let after = nsView.contentView.bounds.origin
            if abs(before.x - after.x) > 0.5 || abs(before.y - after.y) > 0.5 {
                markdownEditorLogger.debug(
                    "Scroll command. reason=updateNSView.nodeSwitchTop, before=(\(before.x, privacy: .public), \(before.y, privacy: .public)), after=(\(after.x, privacy: .public), \(after.y, privacy: .public)), documentId=\(documentId, privacy: .public), textLength=\((text as NSString).length, privacy: .public)"
                )
            }
            (nsView as? ClampedScrollView)?.clampToInsets()
        }

        let font = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        textView.font = font
        if let tv = nsView.documentView as? NativeTextView {
            tv.baseFont = font
            tv.recalcOverscroll(for: nsView)
            (nsView as? ClampedScrollView)?.clampToInsets()
        }

        // Sync coordinator's font fields BEFORE the rebuild so the helper
        // reads the current values from the View struct.
        context.coordinator.fontName = fontName
        context.coordinator.fontSize = fontSize
        let shouldResetInitialSelectionToTop = (isNodeSwitch || !context.coordinator.didInitialFormatting)
            && configuration.editingMode == .wysiwyg
            && sourceSelectionToRestore == nil
            && !shouldCenterExternalAppend
        if shouldResetInitialSelectionToTop {
            context.coordinator.displayState = nil
            if let nativeTextView = textView as? NativeTextView {
                let topOrigin = NSPoint(x: 0, y: -nsView.contentInsets.top)
                nsView.contentView.scroll(to: topOrigin)
                nsView.reflectScrolledClipView(nsView.contentView)
                (nsView as? ClampedScrollView)?.clampToInsets()
                nativeTextView.suppressAutoRevealOnce = true
                nativeTextView.suppressAutoRevealUntil = Date().addingTimeInterval(0.35)
                nativeTextView.beginInitialWYSIWYGTopLock(
                    origin: nsView.contentView.bounds.origin,
                    selection: NSRange(location: 0, length: 0),
                    reason: "updateNSView.initialWYSIWYG"
                )
            }
            context.coordinator.isProgrammaticEdit = true
            textView.setSelectedRangeIfNeeded(NSRange(location: 0, length: 0))
            context.coordinator.isProgrammaticEdit = false
            context.coordinator.selectionEntryOrigin = .programmatic
            context.coordinator.previousCaretLocation = 0
            context.coordinator.activeTokenIndices = []
            context.coordinator.previousActiveTokenIndices = []
            markdownEditorLogger.debug(
                "Initial WYSIWYG selection reset before rebuild. documentId=\(documentId, privacy: .public), isNodeSwitch=\(isNodeSwitch, privacy: .public), textLength=\((text as NSString).length, privacy: .public)"
            )
        }
        context.coordinator.rebuildTextStorageAndStyle(
            textView,
            from: text,
            invalidateLayout: isNodeSwitch
        )
        if shouldResetInitialSelectionToTop,
           let displayState = context.coordinator.displayState {
            let topSelection = NSRange(location: 0, length: 0)
            context.coordinator.isProgrammaticEdit = true
            textView.setSelectedRangeIfNeeded(topSelection)
            context.coordinator.isProgrammaticEdit = false
            context.coordinator.selectionEntryOrigin = .programmatic
            context.coordinator.previousCaretLocation = 0
            context.coordinator.activeTokenIndices = []
            context.coordinator.previousActiveTokenIndices = []
            context.coordinator.syncEditorSession(
                storageText: displayState.storage,
                displayState: displayState,
                displaySelection: topSelection
            )
            if let nativeTextView = textView as? NativeTextView {
                nativeTextView.beginInitialWYSIWYGTopLock(
                    origin: nsView.contentView.bounds.origin,
                    selection: topSelection,
                    reason: "updateNSView.initialWYSIWYGPostRebuild"
                )
            }
        }
        if let sourceSelectionToRestore,
           let displayState = context.coordinator.displayState {
            let displaySelection = displayState.displayRange(forStorageRange: sourceSelectionToRestore)
            let displayLength = (displayState.display as NSString).length
            let location = min(max(0, displaySelection.location), displayLength)
            let safeSelection = NSRange(
                location: location,
                length: min(max(0, displaySelection.length), max(0, displayLength - location))
            )
            context.coordinator.isProgrammaticEdit = true
            textView.setSelectedRangeIfNeeded(safeSelection)
            context.coordinator.isProgrammaticEdit = false
            context.coordinator.syncEditorSession(
                storageText: displayState.storage,
                displayState: displayState,
                displaySelection: safeSelection
            )
        }
        if shouldCenterExternalAppend {
            let displayLength = (textView.string as NSString).length
            context.coordinator.isProgrammaticEdit = true
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRangeIfNeeded(NSRange(location: displayLength, length: 0))
            context.coordinator.isProgrammaticEdit = false
        }
        if let tv = nsView.documentView as? NativeTextView {
            tv.recalcOverscroll(for: nsView)
            (nsView as? ClampedScrollView)?.clampToInsets()
            if shouldCenterExternalAppend {
                tv.scheduleCenterSelectionInVisibleRect(reason: "externalAppend")
            }
        }
        DispatchQueue.main.async {
            if let tv = nsView.documentView as? NativeTextView {
                context.coordinator.updateCodeBlockSelection(textView: tv)
                context.coordinator.updateTableSelection(textView: tv)
            }
        }

        context.coordinator.didInitialFormatting = true
    }

    private func applyPendingInlineReplacement(
        _ request: InlineReplacementRequest, coordinator: Coordinator, textView: NSTextView
    ) {
        if request.documentId == documentId, coordinator.lastAppliedInlineReplacementID != request.id {
            coordinator.applyInlineReplacement(request, to: textView)
        }
        DispatchQueue.main.async {
            if self.pendingInlineReplacement?.id == request.id {
                self.pendingInlineReplacement = nil
            }
        }
    }

    public func makeCoordinator() -> Coordinator {
        let coordinator = NativeTextViewCoordinator(
            text: $text,
            fontName: fontName,
            fontSize: fontSize,
            isWikiLinkActive: $isWikiLinkActive,
            onLinkClick: onLinkClick,
            onSelectionRangeChange: onSelectionRangeChange,
            onInlineSelectionChange: onInlineSelectionChange
        )
        coordinator.documentId = documentId
        coordinator.configuration = configuration
        coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        coordinator.onTableSelectionChange = onTableSelectionChange
        return coordinator
    }
}

private func tableActionName(for command: MarkdownTableEditCommand) -> String {
    switch command {
    case .insertTable:
        return "Insert Table"
    case .showSource:
        return "Show Table Source"
    case .insertRowAbove, .insertRowBelow:
        return "Insert Table Row"
    case .deleteRow:
        return "Delete Table Row"
    case .insertColumnBefore, .insertColumnAfter:
        return "Insert Table Column"
    case .deleteColumn:
        return "Delete Table Column"
    case .resizeTable:
        return "Resize Table"
    case .moveRowUp, .moveRowDown:
        return "Move Table Row"
    case .moveColumnLeft, .moveColumnRight:
        return "Move Table Column"
    case .alignColumnNone, .alignColumnLeft, .alignColumnCenter, .alignColumnRight:
        return "Set Table Column Alignment"
    }
}

private func configureAutomaticTextChecking(
    _ textView: NSTextView,
    editingMode: MarkdownEditingMode
) {
    let enabled = editingMode == .wysiwyg
    textView.isAutomaticSpellingCorrectionEnabled = enabled
    textView.isContinuousSpellCheckingEnabled = enabled
    textView.isGrammarCheckingEnabled = enabled
    textView.isAutomaticQuoteSubstitutionEnabled = enabled
    textView.isAutomaticDataDetectionEnabled = enabled
    textView.isAutomaticDashSubstitutionEnabled = false
}

private func configureTextLayout(
    _ textView: NativeTextView,
    in scrollView: NSScrollView,
    configuration: MarkdownEditorConfiguration
) {
    let wraps = configuration.textLayout.lineWrapping == .wrap
    textView.textContainer?.widthTracksTextView = false
    textView.textContainer?.heightTracksTextView = false
    textView.isHorizontallyResizable = !wraps
    textView.autoresizingMask = wraps ? [.width] : []
    if wraps {
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.syncManagedWidth(to: scrollView)
    } else {
        let width = max(scrollView.contentView.bounds.width, 20_000)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        textView.recalcOverscroll(for: scrollView, targetWidth: width, debugTag: "noWrap")
    }

    configureLineNumberRuler(textView, in: scrollView, configuration: configuration)
}

private func configureLineNumberRuler(
    _ textView: NativeTextView,
    in scrollView: NSScrollView,
    configuration: MarkdownEditorConfiguration
) {
    guard configuration.textLayout.showsLineNumbers else {
        scrollView.hasVerticalRuler = false
        scrollView.rulersVisible = false
        scrollView.verticalRulerView = nil
        return
    }

    let ruler: MarkdownLineNumberRulerView
    if let existing = scrollView.verticalRulerView as? MarkdownLineNumberRulerView {
        ruler = existing
    } else {
        ruler = MarkdownLineNumberRulerView(scrollView: scrollView, textView: textView)
        scrollView.verticalRulerView = ruler
    }
    ruler.apply(configuration: configuration)
    scrollView.hasVerticalRuler = true
    scrollView.rulersVisible = true
    textView.invalidateLineNumberRuler()
}
