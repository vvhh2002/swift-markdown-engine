//
//  NativeTextViewCoordinator.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Keeps the editor in sync while you type, updating formatting, selections,
// links, and other editing behavior in one place.
import AppKit
import MarkdownEngineCore
import OSLog
import SwiftUI

let markdownEditorLogger = Logger(
    subsystem: "MarkdownEngineAppKit",
    category: "EditorState"
)

func markdownEditorUITestLog(_ message: @autoclosure () -> String) {
    guard ProcessInfo.processInfo.environment["INCHNOTE_UI_TESTING"] == "1",
          let data = (message() + "\n").data(using: .utf8) else {
        return
    }

    FileHandle.standardError.write(data)
}

/// `NSTextViewDelegate` that bridges ``NativeTextViewWrapper`` and the
/// underlying `NSTextView`.
///
/// The coordinator is created automatically by SwiftUI; embedders never
/// construct one directly. Behaviors that don't fit in the main file live
/// in extensions (Autocorrect, CodeBlocks, Find, InlineSelection,
/// Notifications, Restyling, TextDelegate, WritingTools).
public final class NativeTextViewCoordinator: NSObject, NSTextViewDelegate {
    var documentId: String?
    @Binding var text: String
    @Binding var isWikiLinkActive: Bool
    var fontName: String
    var fontSize: CGFloat
    var configuration: MarkdownEditorConfiguration = .default {
        didSet {
            if oldValue.services.bus.nativeTextViewObserverNames != configuration.services.bus.nativeTextViewObserverNames {
                subscribeToBusNotifications(replacing: oldValue.services.bus)
            }
            subscribeToAppearanceNotification()
            subscribeToImageNotification()
            subscribeToDiagramNotification()
        }
    }
    private var busObservers: [NSObjectProtocol] = []
    var scrollViewObserverTokens: [NSObjectProtocol] = []
    private var registeredAppearanceObserverName: Notification.Name?
    private var registeredImageObserverName: Notification.Name?
    private var registeredDiagramObserverName: Notification.Name?
    weak var textView: NSTextView?
    var layoutBridge: LayoutBridge?
    var layoutDelegate: MarkdownLayoutManagerDelegate?
    var onLinkClick: ((String) -> Void)?
    var onCaretRectChange: ((CGRect) -> Void)?
    var onSelectionRangeChange: ((NSRange) -> Void)?
    var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
    var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
    var onTableSelectionChange: ((TableSelection?) -> Void)?
    var lastPublishedTableSelection: TableSelection?
    var didInitialFormatting: Bool = false
    /// One-shot guard so `updateCodeBlockSelection` only forces a full-document layout once per document.
    var didEnsureLayoutForCurrentDocument: Bool = false
    var lastSyncedText: String {
        get { editorSession.state.sourceText }
        set {
            guard editorSession.state.sourceText != newValue else { return }
            editorSession.replaceExternalState(
                documentId: documentId ?? editorSession.state.documentId,
                text: newValue,
                configuration: configuration.coreConfiguration,
                selectedStorageRange: editorSession.state.selection.storageRange,
                composition: editorSession.state.composition
            )
        }
    }
    var isProgrammaticEdit: Bool = false
    var isWritingToolsActive: Bool = false
    var wtStartDocumentId: String?
    weak var wtChildWindow: NSWindow?
    var wtInitialChildOrigin: CGPoint?
    var wtInitialSelectionRange: NSRange?
    enum WTMode { case unknown, proofread, rewrite }
    var wtDetectedMode: WTMode = .unknown
    var wtUndoObserverTokens: [NSObjectProtocol] = []
    var wtUndoneDuringSession: Bool = false
    var wtPostUndoSnapshot: String?
    var lastAppliedInlineReplacementID: UUID?
    private var transientActiveTokenIndices: Set<Int> = []
    var activeTokenIndices: Set<Int> {
        get { transientActiveTokenIndices }
        set { transientActiveTokenIndices = newValue }
    }
    var previousActiveTokenIndices: Set<Int> = []
    var displayState: MarkdownDisplayState? {
        get { editorSession.state.displayState }
        set {
            guard let newValue else { return }
            editorSession.replacePresentationState(displayState: newValue)
        }
    }
    var wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] {
        get { editorSession.state.displayState.wikiLinkMetadata }
        set { _ = newValue }
    }
    var previousBacktickCount: Int = 0

    var pendingEditedRange: NSRange? = nil
    var pendingPreEditActiveTokenIndices: Set<Int>? = nil
    var previousCaretLocation: Int? = nil
    var wysiwygInteractionState: WYSIWYGInteractionState = .viewing
    var lastWYSIWYGTransitionReason: WYSIWYGEditingTransitionReason?
    var selectionEntryOrigin: SelectionEntryOrigin = .programmatic
    var selectionStateRevision: Int = 0
    var lastSelectionNotificationFastPathKey: SelectionNotificationFastPathKey?
    var lastSelectionFastPathKey: SelectionFastPathKey?
    var lastNaturalSelectionFastPathKey: NaturalSelectionFastPathKey?
    var lastSelectionFastPathTrace: SelectionFastPathTrace?
    var lastSelectionFastPathGuardReason: SelectionFastPathGuardReason?
    var lastSelectionFastPathDiagnosticLogTime: CFAbsoluteTime = 0
    var inputSelectionSettleDeadline: Date?
    var inputSettledSelectionGeneration = 0
    var inputSettledSelectionWorkItem: DispatchWorkItem?
    var sourcePasteDeferredRefreshGeneration = 0
    var sourcePasteDeferredRefreshWorkItem: DispatchWorkItem?
    var pendingPointerSourceBlockRefresh: PendingPointerSourceBlockRefresh?
    var pendingPointerSourceBlockRefreshGeneration = 0
    var pendingPointerSourceBlockRefreshWorkItem: DispatchWorkItem?
    var pendingKeyboardSourceBlockRefresh: PendingPointerSourceBlockRefresh?
    var pendingKeyboardSourceBlockRefreshGeneration = 0
    var pendingKeyboardSourceBlockRefreshWorkItem: DispatchWorkItem?
    var lastPointerSourceBlockRefreshDecision: PointerSourceBlockRefreshDecision?
    var lastKeyboardNavigationAt: Date?
    var lastKeyboardCommandSelectorName: String?
    var lastKeyboardCommandKeyCode: UInt16?
    var lastKeyboardCommandCharacters: String?
    var lastKeyboardCommandRecordedAt: CFAbsoluteTime = 0
    var keyboardNavigationTraceID = 0
    var lastKeyboardNavigationTraceID = 0
    var lastKeyboardNavigationTraceStartedAt: CFAbsoluteTime = 0
    var lastKeyboardNavigationTraceCommand: String?
    var lastKeyboardNavigationTraceScrollBefore: CGPoint?
    var lastKeyboardNavigationTraceDisplaySelection: NSRange?
    var lastKeyboardNavigationTraceSourceSelection: NSRange?
    var lastKeyboardNavigationTraceBoundary: String = "none"
    var lastKeyboardNavigationTraceState: String = "none"
    var lastScrollBoundsChangeAt: CFAbsoluteTime = 0
    var lastScrollBoundsChangeTraceID = 0
    var lastScrollBoundsChangeSummary: String = "none"
    var deferredInitialStyleGeneration = 0
    var lastUserTypingAt: Date?
    var wysiwygInputLatencyTraceID = 0
    var plainTypingBatchID = 0
    var pendingPlainTypingBatch: PendingPlainTypingBatch?
    var pendingPlainTypingFlushGeneration = 0
    var pendingPlainTypingFlushWorkItem: DispatchWorkItem?
    var pendingRenderedTablePointerSourceSelection: RenderedTablePointerSourceSelection?
    let renderedTableLayoutCache = RenderedTableLayoutCache()
    /// The container width the table rows in the text storage were last styled at.
    var tableStylingWidth: CGFloat?
    var lastPublishedCodeBlockSelectionsEmpty = true
    var typingSemanticRefreshGeneration = 0
    var typingSemanticRefreshWorkItem: DispatchWorkItem?
    var typingCodeBlockSelectionRefreshGeneration = 0
    var typingCodeBlockSelectionRefreshWorkItem: DispatchWorkItem?
    var sourcePasteSelectionFastPathUntil: Date?
    var sourcePasteSelectionFastPathGeneration = 0
    var wysiwygPasteSelectionFastPathUntil: Date?
    var wysiwygPasteImmediateSelectionFastPathUntil: Date?
    var wysiwygPasteSelectionFastPathGeneration = 0

    var cachedCodeBlockTokens: [(index: Int, token: MarkdownToken)] = []
    var editorSession = EditorSession(text: "")
    // Skip spellcheck property setters when the state wouldn't change.
    var cachedSpellingDisabled: Bool?
    var selectionDerivedWorkGeneration = 0
    var selectionDerivedWorkTask: Task<Void, Never>?

    typealias ParsedDocument = MarkdownParsedDocumentSnapshot

    enum SelectionEntryOrigin: String {
        case keyboard
        case pointer
        case programmatic
        case explicitCommand
    }

    struct SelectionFastPathKey: Equatable {
        let location: Int
        let length: Int
        let revision: Int
        let textLength: Int
        let displayLength: Int
        let activeTokenIndices: Set<Int>
    }

    struct SelectionNotificationFastPathKey: Equatable {
        let location: Int
        let length: Int
        let revision: Int
        let eventRawValue: Int
    }

    struct SelectionFastPathTrace {
        let location: Int
        let length: Int
        let revision: Int
        let eventRawValue: Int
        let entryOrigin: SelectionEntryOrigin
        let textLength: Int
        let displayLength: Int
        let storageLength: Int
        let activeTokenCount: Int
        let pendingEdit: Bool
    }

    enum SelectionFastPathDecision: Equatable {
        case duplicate
        case continueProcessing
        case guarded(SelectionFastPathGuardReason)
    }

    enum SelectionFastPathGuardReason: String {
        case hasMarkedText
        case programmatic
        case invalidSelection
    }

    struct PendingPointerSourceBlockRefresh: Equatable {
        let displaySelection: NSRange
        let sourceSelection: NSRange
        let selectionRevision: Int
        let sourceLength: Int
        let sourceHash: Int
        let reason: String
    }

    struct RenderedTablePointerSourceSelection: Equatable {
        let displaySelection: NSRange
        let sourceSelection: NSRange
        let createdAt: Date
    }

    enum PointerSourceBlockRefreshDecision: Equatable {
        case deferUntilMouseDownEnd
        case applyImmediately
        case skipStickySameBlock
        case skipNoChange
    }

    struct SourceBlockRefreshTokenState: Equatable {
        let sourceVisibleTokens: Set<Int>
        let explicitSourceRevealTokens: Set<Int>
        let sourcePreviewSuppressedTokens: Set<Int>

        var anyVisibleTokens: Set<Int> {
            sourceVisibleTokens
                .union(explicitSourceRevealTokens)
                .union(sourcePreviewSuppressedTokens)
        }
    }

    struct NaturalSelectionFastPathKey: Equatable {
        let location: Int
        let length: Int
        let eventRawValue: Int
        let entryOrigin: SelectionEntryOrigin
        let textLength: Int
        let displayLength: Int
        let storageLength: Int
        let activeTokenIndices: Set<Int>
    }

    enum WYSIWYGElementEditState {
        case rendered
        case sourceReveal
        case structuredEdit
    }

    enum InlineTokenContext {
        case wikiLink(token: MarkdownToken)
        case imageEmbed(token: MarkdownToken)

        var token: MarkdownToken {
            switch self {
            case .wikiLink(let token), .imageEmbed(let token):
                return token
            }
        }

        var selectionKind: InlineSelectionKind {
            switch self {
            case .wikiLink:
                return .wikiLink
            case .imageEmbed:
                return .imageEmbed
            }
        }
    }

    var isImageEmbedActive: Bool = false

    // Inline selection geometry, image-embed activation, and inline-token
    // detection live in `NativeTextViewCoordinator+InlineSelection.swift`.

    func rebind(text: Binding<String>, isWikiLinkActive: Binding<Bool>) {
        _text = text
        _isWikiLinkActive = isWikiLinkActive
    }

    // A new source snapshot owns its own offsets, selection and deferred UI work.
    func invalidateDocumentWork() {
        invalidateSelectionDerivedWork()
        cancelDeferredTypingSemanticRefresh()
        pendingPlainTypingFlushGeneration &+= 1
        pendingPlainTypingFlushWorkItem?.cancel()
        pendingPlainTypingFlushWorkItem = nil
        pendingPlainTypingBatch = nil
        inputSettledSelectionGeneration &+= 1
        inputSettledSelectionWorkItem?.cancel()
        inputSettledSelectionWorkItem = nil
        inputSelectionSettleDeadline = nil
        sourcePasteDeferredRefreshGeneration &+= 1
        sourcePasteDeferredRefreshWorkItem?.cancel()
        sourcePasteDeferredRefreshWorkItem = nil
        sourcePasteSelectionFastPathGeneration &+= 1
        sourcePasteSelectionFastPathUntil = nil
        wysiwygPasteSelectionFastPathGeneration &+= 1
        wysiwygPasteSelectionFastPathUntil = nil
        wysiwygPasteImmediateSelectionFastPathUntil = nil
        deferredInitialStyleGeneration &+= 1
        pendingPointerSourceBlockRefreshGeneration &+= 1
        pendingPointerSourceBlockRefreshWorkItem?.cancel()
        pendingPointerSourceBlockRefreshWorkItem = nil
        pendingPointerSourceBlockRefresh = nil
        pendingKeyboardSourceBlockRefreshGeneration &+= 1
        pendingKeyboardSourceBlockRefreshWorkItem?.cancel()
        pendingKeyboardSourceBlockRefreshWorkItem = nil
        pendingKeyboardSourceBlockRefresh = nil
        pendingRenderedTablePointerSourceSelection = nil
        selectionStateRevision &+= 1
        lastSelectionNotificationFastPathKey = nil
        lastSelectionFastPathKey = nil
        lastNaturalSelectionFastPathKey = nil
        lastUserTypingAt = nil
        pendingEditedRange = nil
        pendingPreEditActiveTokenIndices = nil
        previousCaretLocation = nil
        activeTokenIndices = []
        previousActiveTokenIndices = []
        wysiwygInteractionState = .viewing
        selectionEntryOrigin = .programmatic
    }

    init(text: Binding<String>,
         fontName: String,
         fontSize: CGFloat,
         isWikiLinkActive: Binding<Bool>,
         onLinkClick: ((String) -> Void)?,
         onSelectionRangeChange: ((NSRange) -> Void)? = nil,
         onInlineSelectionChange: ((InlineSelectionState?) -> Void)?) {
        _text = text
        self.fontName = fontName
        self.fontSize = fontSize
        _isWikiLinkActive = isWikiLinkActive
        self.onLinkClick = onLinkClick
        self.onCaretRectChange = nil
        self.onSelectionRangeChange = onSelectionRangeChange
        self.onInlineSelectionChange = onInlineSelectionChange
        self.editorSession = EditorSession(text: text.wrappedValue)
        super.init()
        // Init + didSet share this helper so the observer tracks whichever service is current.
        subscribeToAppearanceNotification()
        subscribeToImageNotification()
        subscribeToDiagramNotification()
    }

    /// (Re)register the syntax-highlighter appearance observer; idempotent and unsubscribes on nil.
    private func subscribeToAppearanceNotification() {
        let target = configuration.services.syntaxHighlighter.appearanceDidChangeNotification
        if registeredAppearanceObserverName == target { return }
        if let current = registeredAppearanceObserverName {
            NotificationCenter.default.removeObserver(self, name: current, object: nil)
        }
        registeredAppearanceObserverName = nil
        guard let name = target else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppearanceChange(_:)),
            name: name,
            object: nil
        )
        registeredAppearanceObserverName = name
    }

    /// (Re)register the image-provider observer used by async image loaders.
    private func subscribeToImageNotification() {
        let target = configuration.services.images.imageDidChangeNotification
        if registeredImageObserverName == target { return }
        if let current = registeredImageObserverName {
            NotificationCenter.default.removeObserver(self, name: current, object: nil)
        }
        registeredImageObserverName = nil
        guard let name = target else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleImageProviderChange(_:)),
            name: name,
            object: nil
        )
        registeredImageObserverName = name
    }

    /// (Re)register the diagram renderer observer used by async Mermaid renderers.
    private func subscribeToDiagramNotification() {
        let target = configuration.services.diagrams.renderDidChangeNotification
        if registeredDiagramObserverName == target { return }
        if let current = registeredDiagramObserverName {
            NotificationCenter.default.removeObserver(self, name: current, object: nil)
        }
        registeredDiagramObserverName = nil
        guard let name = target else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDiagramRendererChange(_:)),
            name: name,
            object: nil
        )
        registeredDiagramObserverName = name
    }

    /// Subscribe to whichever bus notification names the current configuration
    /// supplies. Removes any previous subscriptions first so that swapping
    /// configurations at runtime doesn't double-fire handlers.
    private func subscribeToBusNotifications(replacing previous: MarkdownEditorBus) {
        busObservers.forEach(NotificationCenter.default.removeObserver(_:))
        busObservers.removeAll(keepingCapacity: true)

        let bus = configuration.services.bus
        let center = NotificationCenter.default

        if let name = bus.applyBoldRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleBoldNotification(notification)
            })
        }
        if let name = bus.applyItalicRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleItalicNotification(notification)
            })
        }
        if let name = bus.applyInlineCodeRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleInlineCodeNotification(notification)
            })
        }
        if let name = bus.applyCodeBlockRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleCodeBlockNotification(notification)
            })
        }
        if let name = bus.applyLinkRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleLinkNotification(notification)
            })
        }
        if let name = bus.applyWikiLinkRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleWikiLinkNotification(notification)
            })
        }
        if let name = bus.applyHeadingRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleHeadingNotification(notification)
            })
        }
        if let name = bus.applyListRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleListNotification(notification)
            })
        }
        if let name = bus.applyTaskCheckboxToggleRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleTaskCheckboxToggleNotification(notification)
            })
        }
        if let name = bus.applyTableEditRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleTableEditNotification(notification)
            })
        }
        if let name = bus.insertTextRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleInsertTextNotification(notification)
            })
        }
        if let name = bus.setSelectionRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleSetSelectionNotification(notification)
            })
        }
        if let name = bus.revealRangeRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleRevealRangeNotification(notification)
            })
        }
        if let name = bus.simulateMarkedTextRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleSimulateMarkedTextNotification(notification)
            })
        }
        if let name = bus.findScrollToRange {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleFindScrollToRange(notification)
            })
        }
        if let name = bus.findClearHighlights {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleFindClearHighlights(notification)
            })
        }
        if let name = bus.highlightRangesRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleHighlightRanges(notification)
            })
        }
        if let name = bus.clearRangeHighlightsRequest {
            busObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.handleClearRangeHighlights(notification)
            })
        }
    }

    // Find-in-document highlight handlers live in
    // `NativeTextViewCoordinator+Find.swift`.

    func wikiLinkID(for range: NSRange) -> String? {
        wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
    }

    func storageRange(forDisplayRange range: NSRange) -> NSRange? {
        wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.storageRange
    }

    func storageRange(containingDisplayLocation location: Int) -> NSRange? {
        for (key, value) in wikiLinkMetadata {
            let displayRange = NSRange(location: key.location, length: key.length)
            if NSLocationInRange(location, displayRange) {
                return value.storageRange
            }
        }
        return nil
    }

    // Methods are split across the following extensions:
    //   - +TextDelegate    — NSTextViewDelegate hot path
    //   - +Restyling       — restyle pipeline + parsedDocument cache
    //   - +InlineSelection — inline-token detection + image-embed activation
    //   - +CodeBlocks      — copy-button overlay
    //   - +Find            — find-in-document highlights
    //   - +Notifications   — bus + appearance bridge
    //   - +Autocorrect     — spell/grammar/quote toggles
    //   - +WritingTools    — macOS 15+ Writing Tools session

    deinit {
        invalidateSelectionDerivedWork()
        NotificationCenter.default.removeObserver(self)
        busObservers.forEach(NotificationCenter.default.removeObserver(_:))
        scrollViewObserverTokens.forEach(NotificationCenter.default.removeObserver(_:))
    }
}

private extension MarkdownEditorBus {
    var nativeTextViewObserverNames: [Notification.Name?] {
        [
            applyBoldRequest,
            applyItalicRequest,
            applyInlineCodeRequest,
            applyCodeBlockRequest,
            applyLinkRequest,
            applyWikiLinkRequest,
            applyHeadingRequest,
            applyListRequest,
            applyTaskCheckboxToggleRequest,
            applyTableEditRequest,
            insertTextRequest,
            setSelectionRequest,
            revealRangeRequest,
            simulateMarkedTextRequest,
            findScrollToRange,
            findClearHighlights,
            highlightRangesRequest,
            clearRangeHighlightsRequest
        ]
    }
}

extension NSTextView {
    func viewRect(forCharacterRange range: NSRange, using bridge: LayoutBridge?) -> CGRect? {
        guard range.location != NSNotFound,
              let bridge = bridge,
              let textContainer = textContainer else { return nil }
        var boundingRect = bridge.boundingRect(forCharacterRange: range, in: textContainer)
        let containerOrigin = textContainerOrigin
        boundingRect.origin.x += containerOrigin.x
        boundingRect.origin.y += containerOrigin.y
        if let scrollView = enclosingScrollView {
            let contentOffset = scrollView.contentView.bounds.origin
            boundingRect.origin.x -= contentOffset.x
            boundingRect.origin.y -= contentOffset.y
        }
        return boundingRect
    }
}
