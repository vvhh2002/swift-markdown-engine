#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit
import MarkdownEngineCore
import OSLog

private let markdownEditorUIKitCoordinatorLogger = Logger(
    subsystem: "MarkdownEngineUIKit",
    category: "Coordinator"
)

public struct NativeUITextViewWrapper: UIViewRepresentable {
    @Binding public var text: String
    @Binding public var isWikiLinkActive: Bool
    @Binding public var pendingInlineReplacement: InlineReplacementRequest?
    public var configuration: MarkdownEditorConfiguration
    public var font: UIFont
    public var documentId: String
    public var isEditable: Bool
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var onLinkClick: ((String) -> Void)?
    public var onCaretRectChange: ((CGRect) -> Void)?
    public var onSelectionRangeChange: ((NSRange) -> Void)?
    public var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
    public var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
    public var onTableSelectionChange: ((TableSelection?) -> Void)?

    public init(
        text: Binding<String>,
        isWikiLinkActive: Binding<Bool> = .constant(false),
        pendingInlineReplacement: Binding<InlineReplacementRequest?> = .constant(nil),
        configuration: MarkdownEditorConfiguration = .default,
        font: UIFont = .preferredFont(forTextStyle: .body),
        documentId: String = "default",
        isEditable: Bool = true,
        onPasteImage: ((UIPasteboard) -> String?)? = nil,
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
        self.font = font
        self.documentId = documentId
        self.isEditable = isEditable
        self.onPasteImage = onPasteImage
        self.onLinkClick = onLinkClick
        self.onCaretRectChange = onCaretRectChange
        self.onSelectionRangeChange = onSelectionRangeChange
        self.onInlineSelectionChange = onInlineSelectionChange
        self.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        self.onTableSelectionChange = onTableSelectionChange
    }

    public func makeUIView(context: Context) -> NativeUITextView {
        let textView = NativeUITextView(frame: .zero, textContainer: nil)
        textView.accessibilityIdentifier = "markdown-native-text-view"
        textView.accessibilityLabel = "Markdown Editor"
        textView.accessibilityHint = "Edit Markdown content."
        textView.delegate = context.coordinator
        textView.performMarkdownBacktab = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return }
            coordinator.handleBacktab(in: textView)
        }
        textView.performCoreUndo = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return false }
            return coordinator.performCoreUndo(in: textView)
        }
        textView.performCoreRedo = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return false }
            return coordinator.performCoreRedo(in: textView)
        }
        textView.performTableEdit = { [weak textView, weak coordinator = context.coordinator] command in
            guard let textView, let coordinator else { return false }
            return coordinator.applyTableEdit(command, to: textView)
        }
        textView.applyCorePasteEdit = { [weak textView, weak coordinator = context.coordinator] edit in
            guard let textView, let coordinator else { return false }
            return coordinator.applyPasteEdit(edit, in: textView)
        }
        textView.markdownClipboardSourceProvider = { [weak coordinator = context.coordinator] displayRange, displayText in
            coordinator?.markdownSourceForClipboard(displayRange: displayRange, displayText: displayText)
        }
        textView.handleVerticalArrowKey = { [weak textView, weak coordinator = context.coordinator] keyCode in
            guard let textView, let coordinator else { return false }
            return coordinator.handleVerticalArrowKey(keyCode, in: textView)
        }
        textView.onColorAppearanceChange = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return }
            coordinator.handleColorAppearanceChange(in: textView)
        }
        textView.onRenderedViewportChange = { [weak textView, weak coordinator = context.coordinator] reason in
            guard let textView, let coordinator else { return }
            coordinator.handleRenderedViewportChange(reason: reason, in: textView)
        }
        let checkboxTapRecognizer = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        checkboxTapRecognizer.cancelsTouchesInView = false
        textView.addGestureRecognizer(checkboxTapRecognizer)
        textView.backgroundColor = .clear
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.autocorrectionType = .yes
        textView.spellCheckingType = .yes
        textView.smartQuotesType = .yes
        textView.smartDashesType = .no
        textView.onPasteImage = onPasteImage
        textView.alwaysBounceVertical = true
        textView.markdownConfiguration = configuration
        applyTextInsetsAndLayoutPolicy(to: textView, configuration: configuration)
        textView.baseMarkdownFont = font
        context.coordinator.configure(configuration: configuration, textView: textView)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: configuration.core.editingMode,
            configuration: configuration.core,
            emojiResolver: configuration.services.emoji
        )
        context.coordinator.documentId = documentId
        context.coordinator.editorSession = EditorSession(
            documentId: documentId,
            text: text,
            configuration: configuration.core
        )
        context.coordinator.displayState = displayState
        context.coordinator.onCaretRectChange = onCaretRectChange
        context.coordinator.onSelectionRangeChange = onSelectionRangeChange
        context.coordinator.onInlineSelectionChange = onInlineSelectionChange
        context.coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        context.coordinator.onTableSelectionChange = onTableSelectionChange
        UIKitRenderAdapter.applyDisplayText(displayState.display, to: textView)
        context.coordinator.restyle(textView)
        context.coordinator.updateCodeBlockSelections(in: textView)
        context.coordinator.updateTableSelection(in: textView)
        return textView
    }

    public func updateUIView(_ uiView: NativeUITextView, context: Context) {
        context.coordinator.rebind(text: $text, isWikiLinkActive: $isWikiLinkActive)
        let isDocumentSwitch = context.coordinator.documentId != documentId
        let previousSyncedText = context.coordinator.lastSyncedText
        let shouldCenterExternalAppend = !isDocumentSwitch
            && text.hasPrefix(previousSyncedText)
            && (text as NSString).length > (previousSyncedText as NSString).length
        uiView.markdownConfiguration = configuration
        uiView.baseMarkdownFont = font
        uiView.isEditable = isEditable
        uiView.onPasteImage = onPasteImage
        context.coordinator.onLinkClick = onLinkClick
        context.coordinator.onCaretRectChange = onCaretRectChange
        context.coordinator.onSelectionRangeChange = onSelectionRangeChange
        context.coordinator.onInlineSelectionChange = onInlineSelectionChange
        context.coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        context.coordinator.onTableSelectionChange = onTableSelectionChange
        context.coordinator.configure(configuration: configuration, textView: uiView)
        if isDocumentSwitch {
            context.coordinator.documentId = documentId
            context.coordinator.editorSession = EditorSession(
                documentId: documentId,
                text: text,
                configuration: configuration.core
            )
            context.coordinator.resetDocumentState()
            uiView.undoManager?.removeAllActions()
        }
        applyTextInsetsAndLayoutPolicy(to: uiView, configuration: configuration)

        let editingModeChanged = context.coordinator.displayState?.mode != configuration.core.editingMode
        let sourceSelectionToRestore: NSRange? = {
            if isDocumentSwitch { return NSRange(location: 0, length: 0) }
            guard editingModeChanged else { return nil }
            return context.coordinator.displayState?.storageRange(forDisplayRange: uiView.selectedRange)
                ?? uiView.selectedRange
        }()
        if !context.coordinator.isApplyingText,
           isDocumentSwitch || context.coordinator.lastSyncedText != text || editingModeChanged {
            let displayState = MarkdownDisplayService.makeDisplayState(
                from: text,
                mode: configuration.core.editingMode,
                configuration: configuration.core,
                emojiResolver: configuration.services.emoji
            )
            context.coordinator.displayState = displayState
            context.coordinator.wikiLinkMetadata = displayState.wikiLinkMetadata
            context.coordinator.lastSyncedText = text
            UIKitRenderAdapter.applyDisplayText(displayState.display, to: uiView)
            if let sourceSelectionToRestore {
                let displaySelection = displayState.displayRange(forStorageRange: sourceSelectionToRestore)
                let displayLength = (displayState.display as NSString).length
                let location = min(max(0, displaySelection.location), displayLength)
                uiView.selectedRange = NSRange(
                    location: location,
                    length: min(max(0, displaySelection.length), max(0, displayLength - location))
                )
            }
            if shouldCenterExternalAppend {
                let displayLength = (displayState.display as NSString).length
                uiView.becomeFirstResponder()
                uiView.selectedRange = NSRange(location: displayLength, length: 0)
                uiView.publishEditorDebug(reason: "externalAppend")
                uiView.revealSelectionInVisibleRect(
                    policy: configuration.core.caretReveal.centerIfFarAwayPolicy,
                    reason: "externalAppend"
                )
            }
        }
        if let pendingInlineReplacement {
            if pendingInlineReplacement.documentId == documentId,
               context.coordinator.lastAppliedInlineReplacementID != pendingInlineReplacement.id {
                context.coordinator.applyInlineReplacement(pendingInlineReplacement, to: uiView)
            }
            DispatchQueue.main.async {
                if self.pendingInlineReplacement?.id == pendingInlineReplacement.id {
                    self.pendingInlineReplacement = nil
                }
            }
        }
        context.coordinator.restyle(uiView)
        context.coordinator.updateInlineSelectionState(in: uiView)
        context.coordinator.updateCodeBlockSelections(in: uiView)
        context.coordinator.updateTableSelection(in: uiView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            onLinkClick: onLinkClick,
            onSelectionRangeChange: onSelectionRangeChange,
            onInlineSelectionChange: onInlineSelectionChange
        )
    }

    public final class Coordinator: NSObject, UITextViewDelegate {
        @Binding private var text: String
        @Binding private var isWikiLinkActive: Bool

        func rebind(text: Binding<String>, isWikiLinkActive: Binding<Bool>) {
            _text = text
            _isWikiLinkActive = isWikiLinkActive
        }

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
        var lastSyncedText: String {
            get { editorSession.state.sourceText }
            set {
                guard editorSession.state.sourceText != newValue else { return }
                editorSession.replaceExternalState(
                    documentId: documentId,
                    text: newValue,
                    configuration: configuration.core,
                    selectedStorageRange: editorSession.state.selection.storageRange,
                    composition: editorSession.state.composition
                )
            }
        }
        var isApplyingText = false
        var onLinkClick: ((String) -> Void)?
        var onCaretRectChange: ((CGRect) -> Void)?
        var onSelectionRangeChange: ((NSRange) -> Void)?
        var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
        var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
        var onTableSelectionChange: ((TableSelection?) -> Void)?
        var documentId: String = "default"
        var lastAppliedInlineReplacementID: UUID?
        var editorSession = EditorSession(text: "")
        private var busObserverTokens: [NSObjectProtocol] = []
        private var highlighterAppearanceObserverToken: NSObjectProtocol?
        private var imageProviderObserverToken: NSObjectProtocol?
        private var diagramRendererObserverToken: NSObjectProtocol?
        private var configuration: MarkdownEditorConfiguration = .default
        private var findHighlightRanges: [NSRange] = []
        private var currentFindHighlightIndex: Int?
        private var rangeHighlightRanges: [NSRange] = []
        private var currentRangeHighlightIndex: Int?
        private var cachedSpellingDisabled: Bool?
        private var selectionDerivedWorkGeneration = 0
        private var selectionDerivedWorkTask: Task<Void, Never>?
        private var tableSelectionPublishGeneration = 0
        private var lastPublishedTableSelection: TableSelection?

        init(
            text: Binding<String>,
            isWikiLinkActive: Binding<Bool>,
            onLinkClick: ((String) -> Void)?,
            onSelectionRangeChange: ((NSRange) -> Void)? = nil,
            onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
        ) {
            self._text = text
            self._isWikiLinkActive = isWikiLinkActive
            self.onLinkClick = onLinkClick
            self.onSelectionRangeChange = onSelectionRangeChange
            self.onInlineSelectionChange = onInlineSelectionChange
            self.editorSession = EditorSession(text: text.wrappedValue)
        }

        deinit {
            invalidateSelectionDerivedWork()
            unsubscribeFromBusNotifications()
            unsubscribeFromHighlighterAppearanceNotification()
            unsubscribeFromImageProviderNotification()
            unsubscribeFromDiagramRendererNotification()
        }

        func configure(configuration: MarkdownEditorConfiguration, textView: NativeUITextView) {
            unsubscribeFromBusNotifications()
            unsubscribeFromHighlighterAppearanceNotification()
            unsubscribeFromImageProviderNotification()
            unsubscribeFromDiagramRendererNotification()
            self.configuration = configuration
            updateSyntaxHighlighterAppearance(for: textView)
            let center = NotificationCenter.default
            let bus = configuration.services.bus

            if let name = bus.applyBoldRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyFormattingRule(MarkdownFormattingRules.toggleBold, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyItalicRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyFormattingRule(MarkdownFormattingRules.toggleItalic, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyInlineCodeRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyFormattingRule(MarkdownFormattingRules.toggleInlineCode, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyCodeBlockRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    let command = MarkdownCodeBlockEditCommand(userInfo: notification.userInfo)
                    self.applyFormattingRule({ text, selection in
                        MarkdownFormattingRules.toggleCodeBlock(
                            command: command,
                            text: text,
                            selectedRange: selection
                        )
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyLinkRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView,
                          let command = MarkdownLinkEditCommand(userInfo: notification.userInfo) else {
                        return
                    }
                    self.applyFormattingRule({ text, selection in
                        MarkdownFormattingRules.applyLink(
                            command: command,
                            text: text,
                            selectedRange: selection
                        )
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyWikiLinkRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    let command = MarkdownWikiLinkEditCommand(userInfo: notification.userInfo)
                    self.applyFormattingRule({ text, selection in
                        MarkdownFormattingRules.applyWikiLink(
                            command: command,
                            text: text,
                            selectedRange: selection
                        )
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyHeadingRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView,
                          let command = MarkdownHeadingEditCommand(
                            userInfoValue: notification.userInfo?[MarkdownHeadingEditCommand.notificationUserInfoKey]
                                ?? notification.userInfo?[MarkdownHeadingEditCommand.legacyLevelUserInfoKey]
                          ) else { return }
                    self.applyFormattingRule({ text, selection in
                        MarkdownFormattingRules.applyHeading(command: command, text: text, selectedRange: selection)
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyListRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView,
                          let command = MarkdownListEditCommand(
                            userInfoValue: notification.userInfo?[MarkdownListEditCommand.notificationUserInfoKey]
                          ) else { return }
                    self.applyFormattingRule({ text, selection in
                        MarkdownFormattingRules.applyList(command: command, text: text, selectedRange: selection)
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyTaskCheckboxToggleRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyTaskCheckboxToggle(displayRange: textView.selectedRange, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.applyTableEditRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView,
                          let command = MarkdownTableEditCommand(
                            userInfoValue: notification.userInfo?[MarkdownTableEditCommand.notificationUserInfoKey]
                          ) else { return }
                    if command == .showSource {
                        _ = self.activateWYSIWYGTableSourceForEditing(in: textView)
                        return
                    }
                    self.applyFormattingRule({ text, selection in
                        if let edit = MarkdownTableEditingRules.edit(
                            for: text,
                            selectedRange: selection,
                            command: command,
                            userInfo: notification.userInfo
                        ) {
                            return edit
                        }
                        guard let tableSelection = self.lastPublishedTableSelection else { return nil }
                        return MarkdownTableEditingRules.edit(
                            for: text,
                            selectedRange: NSRange(location: tableSelection.context.tableRange.location, length: 0),
                            command: command,
                            userInfo: notification.userInfo
                        )
                    }, to: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.insertTextRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self,
                          let textView,
                          let insertedText = notification.userInfo?["text"] as? String,
                          !insertedText.isEmpty else {
                        return
                    }
                    markdownEditorUIKitCoordinatorLogger.debug(
                        "insertTextRequest received. selected=(\(textView.selectedRange.location, privacy: .public), \(textView.selectedRange.length, privacy: .public)), length=\(((textView.text ?? "") as NSString).length, privacy: .public)"
                    )
                    textView.becomeFirstResponder()
                    let displayLength = ((textView.text ?? "") as NSString).length
                    let selection = self.safeRange(textView.selectedRange, inLength: displayLength)
                    let insertedLength = (insertedText as NSString).length
                    if let displayState = self.displayState, displayState.mode == .wysiwyg {
                        let storageRange = self.safeRange(
                            displayState.storageRange(forDisplayRange: selection),
                            inLength: (displayState.storage as NSString).length
                        )
                        self.applyFormattingEdit(
                            MarkdownTextEdit(
                                range: storageRange,
                                replacement: insertedText,
                                selectedRange: NSRange(
                                    location: storageRange.location + insertedLength,
                                    length: 0
                                )
                            ),
                            to: textView
                        )
                    } else {
                        self.apply(
                            MarkdownTextEdit(
                                range: selection,
                                replacement: insertedText,
                                selectedRange: NSRange(
                                    location: selection.location + insertedLength,
                                    length: 0
                                )
                            ),
                            to: textView
                        )
                    }
                    self.postInsertTextCompletion(applied: true, insertedText: insertedText, textView: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.setSelectionRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleSetSelectionRequest(notification, in: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.simulateVerticalArrowHoldRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleSimulatedVerticalArrowHoldRequest(notification, in: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.simulateKeyboardAvoidanceRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak textView] notification in
                    guard let textView else { return }
                    let rawInset = notification.userInfo?["bottomInset"]
                    let bottomInset: CGFloat
                    if let value = rawInset as? CGFloat {
                        bottomInset = value
                    } else if let value = rawInset as? Double {
                        bottomInset = CGFloat(value)
                    } else {
                        bottomInset = 0
                    }
                    textView.simulateKeyboardAvoidanceForAutomation(bottomInset: bottomInset)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.findScrollToRange {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleFindScrollToRange(notification, in: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.findClearHighlights {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.handleFindClearHighlights(in: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.highlightRangesRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleHighlightRanges(notification, in: textView)
                }
                busObserverTokens.append(token)
            }

            if let name = bus.clearRangeHighlightsRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.handleClearRangeHighlights(in: textView)
                }
                busObserverTokens.append(token)
            }

            if let observable = configuration.services.syntaxHighlighter as? any SyntaxHighlightingAppearanceObservable,
               let name = observable.appearanceDidChangeNotification {
                highlighterAppearanceObserverToken = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleHighlighterAppearanceChange(notification, in: textView)
                }
            }

            if let name = configuration.services.images.imageDidChangeNotification {
                imageProviderObserverToken = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleImageProviderChange(notification, in: textView)
                }
            }

            if let name = configuration.services.diagrams.renderDidChangeNotification {
                diagramRendererObserverToken = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] notification in
                    guard let self, let textView else { return }
                    self.handleDiagramRendererChange(notification, in: textView)
                }
            }
        }

        func wikiLinkID(for range: NSRange) -> String? {
            wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
        }

        func resetDocumentState() {
            invalidateSelectionDerivedWork()
            lastAppliedInlineReplacementID = nil
            displayState = nil
            wikiLinkMetadata.removeAll()
            findHighlightRanges = []
            currentFindHighlightIndex = nil
            rangeHighlightRanges = []
            currentRangeHighlightIndex = nil
            cachedSpellingDisabled = nil
            tableSelectionPublishGeneration += 1
            lastPublishedTableSelection = nil
            publishInlineSelectionState(nil, caretRect: nil)
            publishCodeBlockSelections([])
            publishTableSelection(nil, force: true)
        }

        func parsedDocument(
            for sourceText: String,
            document precomputedDocument: MarkdownParsedDocument? = nil
        ) -> MarkdownParsedDocument {
            editorSession.parsedDocument(for: sourceText, document: precomputedDocument)
        }

        func handleColorAppearanceChange(in textView: NativeUITextView) {
            updateSyntaxHighlighterAppearance(for: textView)
            restyle(textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            updateTableSelection(in: textView)
        }

        func handleRenderedViewportChange(reason: String, in textView: NativeUITextView) {
            if reason == "layoutWidthChanged" {
                restyle(textView)
            }
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            updateTableSelection(in: textView)
            publishRenderedElementBoxesDebug(from: textView, reason: reason)
        }

        public func textViewDidChange(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !isApplyingText else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            invalidateSelectionDerivedWork()
            if syncCompositionIfNeeded(in: nativeTextView) { return }
            nativeTextView.publishEditorDebug(reason: "textDidChange-beforeSync")
            syncStorageState(from: nativeTextView)
            let displayText = nativeTextView.text ?? ""
            let sourceText = sourceText(forDisplayText: displayText)
            let parsedDocument = parsedDocument(for: sourceText)
            restyle(
                nativeTextView,
                parsedDocument: parsedDocument,
                prefersDefaultScopedRestyling: true
            )
            postSelectionStates(from: nativeTextView)
            updateInlineSelectionState(in: nativeTextView, parsedDocument: parsedDocument)
            updateCodeBlockSelections(in: nativeTextView, parsedDocument: parsedDocument)
            updateTableSelection(in: nativeTextView)
            nativeTextView.publishEditorDebug(reason: "textDidChange-afterRestyle")
            nativeTextView.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange")
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !isApplyingText else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            synchronizeSelectionChange(in: nativeTextView, reason: "selectionDidChange")
        }

        public func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard let nativeTextView = textView as? NativeUITextView else { return true }
            nativeTextView.publishEditorDebug(reason: "shouldChangeText")
            let input = typingInput(for: nativeTextView, affectedRange: range)
            if let edit = MarkdownTypingRules.edit(
                for: input.text,
                affectedRange: input.range,
                replacement: text,
                configuration: nativeTextView.markdownConfiguration.core,
                horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: nativeTextView)
            ) {
                applyFormattingEdit(edit, to: nativeTextView)
                return false
            }
            if nativeTextView.markedTextRange != nil {
                return true
            }
            applyNativeTextEdit(
                textView: nativeTextView,
                affectedDisplayRange: range,
                replacement: text,
                reason: "typing"
            )
            return false
        }

        public func textView(
            _ textView: UITextView,
            shouldInteractWith URL: URL,
            in characterRange: NSRange,
            interaction: UITextItemInteraction
        ) -> Bool {
            if let destination = MarkdownInternalLinkTarget.destination(from: URL),
               displayState?.outline.item(forInternalLinkDestination: destination) != nil {
                onLinkClick?(destination)
                return false
            }

            if let nativeTextView = textView as? NativeUITextView,
               nativeTextView.markdownConfiguration.core.editingMode == .wysiwyg {
                focusLinkForEditing(in: nativeTextView, characterRange: characterRange)
                textViewDidChangeSelection(nativeTextView)
                return false
            }

            if let target = UIKitMarkdownLink.wikiLinkID(from: URL) {
                focusAndRevealWikiLink(in: textView, characterRange: characterRange)
                isWikiLinkActive = false
                onInlineSelectionChange?(nil)
                onLinkClick?(target)
                return false
            }
            return true
        }

        private func focusLinkForEditing(in textView: UITextView, characterRange: NSRange) {
            let documentLength = ((textView.text ?? "") as NSString).length
            let location = min(max(characterRange.location, 0), documentLength)
            textView.becomeFirstResponder()
            textView.selectedRange = NSRange(location: location, length: 0)
        }

        private func focusAndRevealWikiLink(in textView: UITextView, characterRange: NSRange) {
            let documentLength = ((textView.text ?? "") as NSString).length
            let start = min(max(characterRange.location, 0), documentLength)
            let end = min(max(NSMaxRange(characterRange), start), documentLength)
            let revealRange = NSRange(location: start, length: max(0, end - start))

            textView.becomeFirstResponder()
            textView.selectedRange = NSRange(location: end, length: 0)
            if let nativeTextView = textView as? NativeUITextView {
                nativeTextView.scheduleCenterSelectionInVisibleRect(reason: "wikiLinkClick")
            } else {
                textView.scrollRangeToVisible(revealRange)
            }
        }

        public func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard let nativeTextView = textView as? NativeUITextView else { return nil }
            return UIMenu(children: suggestedActions + markdownEditMenuActions(for: nativeTextView))
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let textView = recognizer.view as? NativeUITextView else { return }

            let viewPoint = recognizer.location(in: textView)
            guard let characterIndex = textView.markdownLayoutBridge.characterIndex(at: viewPoint) else { return }
            guard characterIndex < textView.textStorage.length else { return }

            if activateInactiveWYSIWYGCodeBlockIfHit(
                characterIndex: characterIndex,
                point: viewPoint,
                in: textView
            ) {
                return
            }

            if deactivateActiveWYSIWYGSourceRevealIfTapOutside(
                characterIndex: characterIndex,
                point: viewPoint,
                in: textView
            ) {
                return
            }

            if activateInactiveWYSIWYGInlineSourceIfHit(
                characterIndex: characterIndex,
                point: viewPoint,
                in: textView
            ) {
                return
            }

            updateTableSelectionForTap(displayLocation: characterIndex, in: textView)

            var effectiveRange = NSRange(location: 0, length: 0)
            guard textView.textStorage.attribute(
                .taskCheckbox,
                at: characterIndex,
                effectiveRange: &effectiveRange
            ) is Bool else { return }

            let nsText = textView.textStorage.string as NSString
            let marker = nsText.substring(with: effectiveRange)
            let usesDisplayGlyph = marker == MarkdownDisplayService.checkedTaskCharacter
                || marker == MarkdownDisplayService.uncheckedTaskCharacter
            guard usesDisplayGlyph
                || marker.range(of: #"\[[ xX]\]"#, options: .regularExpression) != nil else {
                return
            }

            applyTaskCheckboxToggle(displayRange: effectiveRange, to: textView)
        }

        func restyle(
            _ nativeTextView: NativeUITextView,
            invalidation: EditorRenderInvalidation = .full,
            parsedDocument precomputedDocument: MarkdownParsedDocument? = nil,
            prefersDefaultScopedRestyling: Bool = false
        ) {
            let displayText = nativeTextView.text ?? ""
            let sourceText = sourceText(forDisplayText: displayText)
            let nsSourceText = sourceText as NSString
            let parsedDocument = parsedDocument(for: sourceText, document: precomputedDocument)
            let markup = parsedDocument.markup
            let selectionRange = storageSelectionRange(forDisplaySelection: nativeTextView.selectedRange)
            var activeTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: selectionRange,
                markup: markup,
                in: nsSourceText
            )
            removeWYSIWYGAtomActiveTokens(from: &activeTokens, markup: markup)
            restoreWYSIWYGSourceRevealActiveTokens(
                from: &activeTokens,
                displaySelection: nativeTextView.selectedRange,
                markup: markup
            )
            updateAutocorrectionSettings(nativeTextView, caretLocation: selectionRange.location, markup: markup)
            _ = refreshWYSIWYGDisplayStateForActiveSourceBlocks(
                in: nativeTextView,
                sourceText: sourceText,
                sourceSelection: selectionRange,
                markup: markup,
                activeTokenIndices: activeTokens
            )
            nativeTextView.restyleMarkdown(
                activeTokenIndices: activeTokens,
                wikiLinkIDProvider: wikiLinkID(for:),
                displayState: activeDisplayStateForStyling(),
                parsedDocument: parsedDocument,
                sourceScopedRanges: scopedRestylingRanges(
                    for: nativeTextView,
                    sourceText: sourceText,
                    document: parsedDocument,
                    invalidation: invalidation,
                    prefersDefaultScopedRestyling: prefersDefaultScopedRestyling
                ),
                renderInvalidation: invalidation
            )
            publishRenderedElementBoxesDebug(from: nativeTextView, reason: "restyle")
            applyFindHighlights(to: nativeTextView)
        }

        private func scopedRestylingRanges(
            for textView: NativeUITextView,
            sourceText: String,
            document: MarkdownParsedDocument,
            invalidation: EditorRenderInvalidation,
            prefersDefaultScopedRestyling: Bool
        ) -> [NSRange]? {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  displayState?.mode == .wysiwyg else {
                return nil
            }

            if let invalidatedRanges = scopedSourceRanges(
                from: invalidation,
                sourceText: sourceText,
                displayState: displayState
            ), !invalidatedRanges.isEmpty {
                return invalidatedRanges
            }

            guard prefersDefaultScopedRestyling
                    || MarkdownStylingPerformanceRules.prefersScopedRestyling(
                        for: document,
                        policy: textView.markdownConfiguration.core.performance
                    ) else {
                return nil
            }

            let displayText = textView.text ?? ""
            let nsDisplay = displayText as NSString
            guard nsDisplay.length > 0 else { return nil }

            var displayRanges: [NSRange] = []
            let selection = clamped(textView.selectedRange, length: nsDisplay.length)
            displayRanges.append(expandedParagraphRange(around: selection, in: nsDisplay))
            if let visibleRange = visibleCharacterRange(in: textView), visibleRange.length > 0 {
                displayRanges.append(expandedParagraphRange(around: visibleRange, in: nsDisplay))
            }

            let sourceRanges: [NSRange]
            if let displayState, displayState.mode == .wysiwyg {
                sourceRanges = displayRanges.map { displayState.storageRange(forDisplayRange: $0) }
            } else {
                sourceRanges = displayRanges
            }

            let nsSource = sourceText as NSString
            let clipped = sourceRanges.compactMap { range -> NSRange? in
                let validSource = NSRange(location: 0, length: nsSource.length)
                let clipped = NSIntersectionRange(range, validSource)
                return clipped.length > 0 ? clipped : nil
            }
            return clipped.isEmpty ? nil : clipped
        }

        private func scopedSourceRanges(
            from invalidation: EditorRenderInvalidation,
            sourceText: String,
            displayState: MarkdownDisplayState?
        ) -> [NSRange]? {
            let sourceLength = (sourceText as NSString).length
            let validSource = NSRange(location: 0, length: sourceLength)
            let sourceRanges: [NSRange]

            switch invalidation {
            case .none:
                return []
            case .full:
                return nil
            case .storageRanges(let ranges):
                sourceRanges = ranges
            case .displayRanges(let ranges):
                sourceRanges = ranges.map {
                    displayState?.storageRange(forDisplayRange: $0) ?? $0
                }
            }

            let nsSource = sourceText as NSString
            let clipped = sourceRanges.compactMap { range -> NSRange? in
                let clipped = NSIntersectionRange(expandedParagraphRange(around: range, in: nsSource), validSource)
                return clipped.length > 0 ? clipped : nil
            }
            return clipped.isEmpty ? nil : clipped
        }

        private func visibleCharacterRange(in textView: NativeUITextView) -> NSRange? {
            guard textView.bounds.width > 0, textView.bounds.height > 0 else { return nil }
            textView.layoutIfNeeded()
            return textView.markdownLayoutBridge.visibleCharacterRange(in: textView.bounds)
        }

        private func expandedParagraphRange(around range: NSRange, in text: NSString) -> NSRange {
            let safeRange = clamped(range, length: text.length)
            guard safeRange.location != NSNotFound, text.length > 0 else { return safeRange }
            var expanded = text.paragraphRange(for: safeRange)
            for _ in 0..<2 {
                if expanded.location > 0 {
                    let previousLocation = max(0, expanded.location - 1)
                    expanded = NSUnionRange(
                        expanded,
                        text.paragraphRange(for: NSRange(location: previousLocation, length: 0))
                    )
                }
                let nextLocation = NSMaxRange(expanded)
                if nextLocation < text.length {
                    expanded = NSUnionRange(
                        expanded,
                        text.paragraphRange(for: NSRange(location: nextLocation, length: 0))
                    )
                }
            }
            return expanded
        }

        private func clamped(_ range: NSRange, length: Int) -> NSRange {
            guard range.location != NSNotFound else { return NSRange(location: 0, length: 0) }
            let location = min(max(0, range.location), length)
            let end = min(max(location, NSMaxRange(range)), length)
            return NSRange(location: location, length: end - location)
        }

        @discardableResult
        private func syncEditorSession(
            storageText: String,
            displayState: MarkdownDisplayState?,
            displaySelection: NSRange?,
            composition: EditorCompositionState? = nil
        ) -> EditorState {
            let storageLength = (storageText as NSString).length
            let effectiveDisplayState = displayState?.storage == storageText ? displayState : nil
            let selectedStorageRange: NSRange
            if let displaySelection, let effectiveDisplayState {
                selectedStorageRange = clamped(
                    effectiveDisplayState.storageRange(forDisplayRange: displaySelection),
                    length: storageLength
                )
            } else if let displaySelection {
                selectedStorageRange = clamped(displaySelection, length: storageLength)
            } else {
                selectedStorageRange = clamped(editorSession.state.selection.storageRange, length: storageLength)
            }
            let state = editorSession.replaceExternalState(
                documentId: documentId,
                text: storageText,
                configuration: configuration.core,
                selectedStorageRange: selectedStorageRange,
                composition: composition
            )
            guard let effectiveDisplayState else {
                return state
            }
            return editorSession.replacePresentationState(
                displayState: effectiveDisplayState,
                activeTokenIndices: state.activeTokenIndices,
                selectedStorageRange: selectedStorageRange
            )
        }

        private func needsEditorSessionSync(
            storageText: String,
            displayState: MarkdownDisplayState?
        ) -> Bool {
            guard editorSession.state.sourceText == storageText else { return true }
            if let displayState {
                return editorSession.state.displayState != displayState
            }
            return editorSession.state.displayState.mode != configuration.core.editingMode
                || editorSession.state.displayState.storage != storageText
        }

        @discardableResult
        private func dispatchEditorTextEdit(
            _ edit: MarkdownTextEdit,
            source: EditorCommandSource,
            storageText: String,
            displayState: MarkdownDisplayState?,
            displaySelection: NSRange?
        ) -> EditorTransactionResult {
            syncEditorSession(
                storageText: storageText,
                displayState: displayState,
                displaySelection: displaySelection
            )
            return editorSession.dispatch(.applyTextEdit(edit, source: source))
        }

        private func nativeTextEdit(
            textView: NativeUITextView,
            affectedDisplayRange: NSRange,
            replacement: String
        ) -> (edit: MarkdownTextEdit, storageText: String) {
            let storageText = displayState?.storage ?? textView.text ?? ""
            let storageRange = storageSelectionRange(forDisplaySelection: affectedDisplayRange)
            let replacementLength = (replacement as NSString).length
            return (
                MarkdownTextEdit(
                    range: storageRange,
                    replacement: replacement,
                    selectedRange: NSRange(location: storageRange.location + replacementLength, length: 0)
                ),
                storageText
            )
        }

        @discardableResult
        private func applyNativeTextEdit(
            textView: NativeUITextView,
            affectedDisplayRange: NSRange,
            replacement: String,
            source: EditorCommandSource = .typing,
            reason: String = "nativeTextEdit"
        ) -> Bool {
            guard textView.undoManager?.isUndoing != true,
                  textView.undoManager?.isRedoing != true else {
                return false
            }
            let nativeEdit = nativeTextEdit(
                textView: textView,
                affectedDisplayRange: affectedDisplayRange,
                replacement: replacement
            )
            let result = dispatchEditorTextEdit(
                nativeEdit.edit,
                source: source,
                storageText: nativeEdit.storageText,
                displayState: displayState,
                displaySelection: textView.selectedRange
            )
            return applyEditorSessionResult(result, to: textView, reason: reason)
        }

        @discardableResult
        private func updateEditorSessionSelection(
            displaySelection: NSRange,
            storageText: String,
            displayState: MarkdownDisplayState?
        ) -> EditorTransactionResult {
            let storageLength = (storageText as NSString).length
            let effectiveDisplayState = displayState?.storage == storageText ? displayState : nil
            let selectedStorageRange: NSRange
            if let effectiveDisplayState {
                selectedStorageRange = clamped(
                    effectiveDisplayState.storageRange(forDisplayRange: displaySelection),
                    length: storageLength
                )
            } else {
                selectedStorageRange = clamped(displaySelection, length: storageLength)
            }
            if needsEditorSessionSync(
                storageText: storageText,
                displayState: effectiveDisplayState
            ) {
                syncEditorSession(
                    storageText: storageText,
                    displayState: effectiveDisplayState,
                    displaySelection: displaySelection
                )
            }
            let selection = EditorSelection.storage(
                selectedStorageRange,
                displayState: editorSession.state.displayState
            )
            return editorSession.dispatch(.setSelection(selection, source: .selection))
        }

        private func synchronizeSelectionChange(
            in nativeTextView: NativeUITextView,
            reason: String,
            revealSelection: Bool = true
        ) {
            if syncCompositionIfNeeded(in: nativeTextView) { return }
            let incomingDisplaySelection = nativeTextView.selectedRange
            let incomingDisplayLength = ((nativeTextView.text ?? "") as NSString).length
            let incomingStorageSelection = (displayState?.storageRange(forDisplayRange: incomingDisplaySelection))
                ?? incomingDisplaySelection
            let incomingVisibleTokens = displayState?.activeTokenIndices.count ?? 0
            let previousActiveTokens = displayState?.activeTokenIndices ?? []
            let selectionUpdate = updateEditorSessionSelection(
                displaySelection: nativeTextView.selectedRange,
                storageText: displayState?.storage ?? nativeTextView.text ?? "",
                displayState: displayState
            )
            let projection = projectSelectionResult(selectionUpdate, to: nativeTextView)
            let activeTokensChanged = previousActiveTokens != selectionUpdate.state.displayState.activeTokenIndices
            let needsRenderRefresh = projection.replacedDisplay || activeTokensChanged
            if needsRenderRefresh {
                restyle(nativeTextView, invalidation: selectionUpdate.renderPatch.invalidation)
            } else {
                updateAutocorrectionSettings(
                    nativeTextView,
                    caretLocation: selectionUpdate.state.selection.storageRange.location,
                    markup: selectionUpdate.state.parsedDocument.markup
                )
            }
            scheduleSelectionDerivedWork(
                from: selectionUpdate.state,
                in: nativeTextView,
                refreshCodeBlockSelections: needsRenderRefresh
            )
            let finalDisplaySelection = nativeTextView.selectedRange
            let finalStorageSelection = (displayState?.storageRange(forDisplayRange: finalDisplaySelection))
                ?? finalDisplaySelection
            if needsRenderRefresh || reason != "selectionDidChange" {
                markdownEditorUIKitCoordinatorLogger.debug(
                    "Selection sync complete. reason=\(reason, privacy: .public), incomingDisplaySelection=(\(incomingDisplaySelection.location, privacy: .public), \(incomingDisplaySelection.length, privacy: .public)), incomingStorageSelection=(\(incomingStorageSelection.location, privacy: .public), \(incomingStorageSelection.length, privacy: .public)), finalDisplaySelection=(\(finalDisplaySelection.location, privacy: .public), \(finalDisplaySelection.length, privacy: .public)), finalStorageSelection=(\(finalStorageSelection.location, privacy: .public), \(finalStorageSelection.length, privacy: .public)), displayLength=\(((nativeTextView.text ?? "") as NSString).length, privacy: .public), incomingDisplayLength=\(incomingDisplayLength, privacy: .public), visibleTokens=\(self.displayState?.activeTokenIndices.count ?? 0, privacy: .public), incomingVisibleTokens=\(incomingVisibleTokens, privacy: .public), activeTokensChanged=\(activeTokensChanged, privacy: .public), renderRefresh=\(needsRenderRefresh, privacy: .public), scrollY=\(nativeTextView.contentOffset.y, privacy: .public), containsFence=\((nativeTextView.text ?? "").contains("```"), privacy: .public)"
                )
            }
            nativeTextView.publishEditorDebug(
                reason: reason,
                includeFenceState: needsRenderRefresh || reason != "selectionDidChange"
            )
            if revealSelection {
                nativeTextView.scheduleMinimalRevealSelectionInVisibleRect(reason: reason)
            }
        }

        private struct SelectionProjectionResult {
            var replacedDisplay: Bool
            var movedSelection: Bool
        }

        private func projectSelectionResult(
            _ result: EditorTransactionResult,
            to textView: NativeUITextView
        ) -> SelectionProjectionResult {
            let nextState = result.state
            let nextDisplay = nextState.displayState.display
            let displayLength = (nextDisplay as NSString).length
            let selection = clamped(nextState.selection.displayRange, length: displayLength)
            let previousDisplayLength = ((textView.text ?? "") as NSString).length
            let previousSelection = textView.selectedRange
            let willReplaceDisplay = textView.text != nextDisplay
            let willMoveSelection = previousSelection != selection

            displayState = nextState.displayState
            wikiLinkMetadata = nextState.displayState.wikiLinkMetadata
            lastSyncedText = nextState.sourceText
            text = nextState.sourceText

            guard willReplaceDisplay || willMoveSelection else {
                markdownEditorUIKitCoordinatorLogger.debug(
                    "Selection projection unchanged. displaySelection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), storageSelection=(\(nextState.selection.storageRange.location, privacy: .public), \(nextState.selection.storageRange.length, privacy: .public)), displayLength=\(displayLength, privacy: .public), visibleTokens=\(nextState.activeTokenIndices.count, privacy: .public)"
                )
                return SelectionProjectionResult(replacedDisplay: false, movedSelection: false)
            }

            if willReplaceDisplay {
                markdownEditorUIKitCoordinatorLogger.debug(
                    "Selection projection applying. previousDisplaySelection=(\(previousSelection.location, privacy: .public), \(previousSelection.length, privacy: .public)), projectedDisplaySelection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), projectedStorageSelection=(\(nextState.selection.storageRange.location, privacy: .public), \(nextState.selection.storageRange.length, privacy: .public)), previousDisplayLength=\(previousDisplayLength, privacy: .public), projectedDisplayLength=\(displayLength, privacy: .public), replaceDisplay=\(willReplaceDisplay, privacy: .public), moveSelection=\(willMoveSelection, privacy: .public), visibleTokens=\(nextState.activeTokenIndices.count, privacy: .public)"
                )
            }
            isApplyingText = true
            defer { isApplyingText = false }
            if textView.text != nextDisplay {
                UIKitRenderAdapter.applyDisplayText(nextDisplay, to: textView)
            }
            textView.selectedRange = selection
            return SelectionProjectionResult(replacedDisplay: willReplaceDisplay, movedSelection: willMoveSelection)
        }

        private struct SelectionDerivedSnapshot: Sendable {
            var generation: Int
            var sourceText: String
            var displayText: String
            var displayState: MarkdownDisplayState
            var selection: EditorSelection
            var parsedDocument: MarkdownParsedDocument
            var configuration: MarkdownCoreConfiguration
            var canUndo: Bool
            var canRedo: Bool
            var refreshCodeBlockSelections: Bool
        }

        private struct CodeBlockSelectionCandidate: Sendable {
            var id: Int
            var displayRange: NSRange
            var language: String?
            var code: String
        }

        private struct TableSelectionCandidate: Sendable {
            var id: Int
            var displayRange: NSRange
            var context: MarkdownTableEditContext
        }

        private struct SelectionDerivedResult: Sendable {
            var generation: Int
            var selectionContext: EditorSelectionContext
            var inlineSelectionState: InlineSelectionState?
            var codeBlockCandidates: [CodeBlockSelectionCandidate]?
            var tableCandidate: TableSelectionCandidate?
        }

        private func invalidateSelectionDerivedWork() {
            selectionDerivedWorkGeneration += 1
            selectionDerivedWorkTask?.cancel()
            selectionDerivedWorkTask = nil
        }

        private func scheduleSelectionDerivedWork(
            from state: EditorState,
            in textView: NativeUITextView,
            refreshCodeBlockSelections: Bool
        ) {
            selectionDerivedWorkGeneration += 1
            let generation = selectionDerivedWorkGeneration
            selectionDerivedWorkTask?.cancel()

            let snapshot = SelectionDerivedSnapshot(
                generation: generation,
                sourceText: state.sourceText,
                displayText: state.displayState.display,
                displayState: state.displayState,
                selection: state.selection,
                parsedDocument: state.parsedDocument,
                configuration: configuration.core,
                canUndo: editorSession.canUndo,
                canRedo: editorSession.canRedo,
                refreshCodeBlockSelections: refreshCodeBlockSelections
            )

            selectionDerivedWorkTask = Task(priority: .userInitiated) { [weak self, weak textView, snapshot] in
                let result = Self.makeSelectionDerivedResult(from: snapshot)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, let textView else { return }
                    self.applySelectionDerivedResult(result, snapshot: snapshot, to: textView)
                }
            }
        }

        private static func makeSelectionDerivedResult(
            from snapshot: SelectionDerivedSnapshot
        ) -> SelectionDerivedResult {
            let selectionRange = snapshot.selection.storageRange
            let sourceText = snapshot.sourceText
            let parsedDocument = snapshot.parsedDocument
            let selectionContext = EditorSelectionContext.make(
                selection: snapshot.selection,
                parsedDocument: parsedDocument,
                canUndo: snapshot.canUndo,
                canRedo: snapshot.canRedo
            )
            let inlineSelectionState = makeInlineSelectionState(
                sourceText: sourceText,
                displayText: snapshot.displayText,
                displayState: snapshot.displayState,
                storageSelection: selectionRange,
                parsedDocument: parsedDocument
            )
            let codeBlockCandidates = snapshot.refreshCodeBlockSelections
                ? makeCodeBlockSelectionCandidates(
                    sourceText: sourceText,
                    displayState: snapshot.displayState,
                    storageSelection: selectionRange,
                    parsedDocument: parsedDocument
                )
                : nil
            let tableCandidate = makeTableSelectionCandidate(
                sourceText: sourceText,
                displayState: snapshot.displayState,
                storageSelection: selectionRange,
                parsedDocument: parsedDocument,
                configuration: snapshot.configuration
            )

            return SelectionDerivedResult(
                generation: snapshot.generation,
                selectionContext: selectionContext,
                inlineSelectionState: inlineSelectionState,
                codeBlockCandidates: codeBlockCandidates,
                tableCandidate: tableCandidate
            )
        }

        private func applySelectionDerivedResult(
            _ result: SelectionDerivedResult,
            snapshot: SelectionDerivedSnapshot,
            to textView: NativeUITextView
        ) {
            guard result.generation == selectionDerivedWorkGeneration,
                  editorSession.state.sourceText == snapshot.sourceText,
                  editorSession.state.displayState.display == snapshot.displayText,
                  textView.selectedRange == snapshot.selection.displayRange,
                  (textView.text ?? "") == snapshot.displayText else {
                return
            }

            postSelectionStates(result.selectionContext, from: textView)
            onSelectionRangeChange?(snapshot.selection.storageRange)

            let caretRect: CGRect?
            if let range = result.inlineSelectionState?.selection.displayRange,
               let rect = rect(forCharacterRange: range, in: textView) {
                caretRect = rect
            } else {
                caretRect = nil
            }
            applyInlineSelectionState(result.inlineSelectionState, caretRect: caretRect)

            if let candidates = result.codeBlockCandidates {
                let selections = candidates.compactMap { candidate -> CodeBlockSelection? in
                    guard let rect = rect(forCharacterRange: candidate.displayRange, in: textView) else {
                        return nil
                    }
                    return CodeBlockSelection(
                        id: candidate.id,
                        rect: rect,
                        language: candidate.language,
                        code: candidate.code
                    )
                }
                applyCodeBlockSelections(selections)
            }
            applyTableSelectionCandidate(result.tableCandidate, to: textView)
        }

        private func handleSetSelectionRequest(_ notification: Notification, in textView: NativeUITextView) {
            guard let requestedRange = notification.userInfo?["range"] as? NSRange else {
                postSetSelectionCompletion(applied: false, textView: textView)
                return
            }

            if notification.userInfo?["preserveStorageSelection"] as? Bool == true,
               notification.userInfo?["coordinateSpace"] as? String == "storage",
               textView.markdownConfiguration.core.editingMode == .wysiwyg,
               let currentState = displayState,
               currentState.mode == .wysiwyg {
                let storageLength = (currentState.storage as NSString).length
                let storageSelection = safeRange(requestedRange, inLength: storageLength)
                if needsEditorSessionSync(storageText: currentState.storage, displayState: currentState) {
                    syncEditorSession(
                        storageText: currentState.storage,
                        displayState: currentState,
                        displaySelection: textView.selectedRange
                    )
                }
                let selection = EditorSelection.storage(
                    storageSelection,
                    displayState: editorSession.state.displayState
                )
                let result = editorSession.dispatch(.setSelection(selection, source: .selection))
                textView.becomeFirstResponder()
                _ = applyEditorSessionResult(result, to: textView, reason: "setSelectionRequest")
                textView.publishEditorDebug(reason: "setSelectionRequest", includeFenceState: true)
                postSetSelectionCompletion(applied: true, textView: textView)
                return
            }

            let displayRange: NSRange
            if notification.userInfo?["coordinateSpace"] as? String == "storage",
               textView.markdownConfiguration.core.editingMode == .wysiwyg,
               let currentState = displayState,
               currentState.mode == .wysiwyg {
                displayRange = currentState.displayRange(forStorageRange: requestedRange)
            } else {
                displayRange = requestedRange
            }

            let displayLength = ((textView.text ?? "") as NSString).length
            let selection = safeRange(displayRange, inLength: displayLength)
            textView.becomeFirstResponder()
            isApplyingText = true
            textView.selectedRange = selection
            isApplyingText = false
            synchronizeSelectionChange(in: textView, reason: "setSelectionRequest")
            postSetSelectionCompletion(applied: true, textView: textView)
        }

        private func handleSimulatedVerticalArrowHoldRequest(
            _ notification: Notification,
            in textView: NativeUITextView
        ) {
            guard let keyCode = verticalArrowKeyCode(from: notification.userInfo?["key"]) else {
                postSimulatedVerticalArrowHoldCompletion(
                    applied: false,
                    key: "unknown",
                    repeatCount: 0,
                    textView: textView
                )
                return
            }

            let repeatCount = max(1, min(notification.userInfo?["repeatCount"] as? Int ?? 8, 100))
            let initialDelay = notification.userInfo?["initialDelay"] as? TimeInterval ?? 0.01
            let interval = notification.userInfo?["interval"] as? TimeInterval ?? 0.01
            textView.becomeFirstResponder()
            textView.simulateVerticalArrowHoldForAutomation(
                keyCode: keyCode,
                repeatCount: repeatCount,
                initialDelay: initialDelay,
                interval: interval
            ) { [weak self, weak textView] handledCount in
                guard let self, let textView else { return }
                self.postSimulatedVerticalArrowHoldCompletion(
                    applied: handledCount > 0,
                    key: self.verticalArrowKeyName(for: keyCode),
                    repeatCount: handledCount,
                    textView: textView
                )
            }
        }

        private func verticalArrowKeyCode(from value: Any?) -> UIKeyboardHIDUsage? {
            guard let key = value as? String else { return nil }
            switch key.lowercased() {
            case "up", "keyboarduparrow":
                return .keyboardUpArrow
            case "down", "keyboarddownarrow":
                return .keyboardDownArrow
            default:
                return nil
            }
        }

        private func verticalArrowKeyName(for keyCode: UIKeyboardHIDUsage) -> String {
            switch keyCode {
            case .keyboardUpArrow:
                return "up"
            case .keyboardDownArrow:
                return "down"
            default:
                return "\(keyCode.rawValue)"
            }
        }

        @discardableResult
        private func updateEditorComposition(
            markedText: String,
            replacementDisplayRange: NSRange,
            markedSelection: NSRange
        ) -> EditorTransactionResult {
            let storageText = displayState?.storage ?? text
            let state = syncEditorSession(
                storageText: storageText,
                displayState: displayState,
                displaySelection: replacementDisplayRange
            )
            let compositionSession = MarkdownInputCompositionSession(
                displayLength: (state.displayState.display as NSString).length,
                storageLength: (state.sourceText as NSString).length,
                displayState: state.displayState
            )
            return editorSession.dispatch(.updateComposition(compositionSession.editorCompositionState(
                markedText: markedText,
                replacementDisplayRange: replacementDisplayRange,
                markedSelection: markedSelection
            )))
        }

        func performCoreUndo(in textView: NativeUITextView) -> Bool {
            guard editorSession.canUndo else { return false }
            syncEditorSession(
                storageText: displayState?.storage ?? textView.text ?? "",
                displayState: displayState,
                displaySelection: textView.selectedRange
            )
            let result = editorSession.undo()
            return applyEditorSessionResult(result, to: textView, reason: "coreUndo")
        }

        func performCoreRedo(in textView: NativeUITextView) -> Bool {
            guard editorSession.canRedo else { return false }
            syncEditorSession(
                storageText: displayState?.storage ?? textView.text ?? "",
                displayState: displayState,
                displaySelection: textView.selectedRange
            )
            let result = editorSession.redo()
            return applyEditorSessionResult(result, to: textView, reason: "coreRedo")
        }

        func applyPasteEdit(_ edit: MarkdownTextEdit, in textView: NativeUITextView) -> Bool {
            applyNativeTextEdit(
                textView: textView,
                affectedDisplayRange: edit.range,
                replacement: edit.replacement,
                source: .paste,
                reason: "paste"
            )
        }

        func markdownSourceForClipboard(displayRange: NSRange, displayText: String) -> String? {
            guard displayRange.location != NSNotFound, displayRange.length > 0 else { return nil }
            let sourceText: String
            let sourceRange: NSRange
            if let displayState {
                sourceText = editorSession.state.sourceText
                let displayLength = (displayText as NSString).length
                if displayRange.location == 0, NSMaxRange(displayRange) >= displayLength {
                    return sourceText
                }
                sourceRange = displayState.storageRange(forDisplayRange: displayRange)
            } else {
                sourceText = displayText
                sourceRange = displayRange
            }
            let nsSource = sourceText as NSString
            guard sourceRange.location >= 0,
                  sourceRange.location < nsSource.length else { return nil }
            let safeLength = min(sourceRange.length, nsSource.length - sourceRange.location)
            guard safeLength > 0 else { return nil }
            return nsSource.substring(with: NSRange(location: sourceRange.location, length: safeLength))
        }

        func handleVerticalArrowKey(_ keyCode: UIKeyboardHIDUsage, in textView: NativeUITextView) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  textView.markedTextRange == nil else {
                return false
            }
            let textLength = ((textView.text ?? "") as NSString).length
            let currentSelection = safeRange(textView.selectedRange, inLength: textLength)
            guard currentSelection.length == 0 else {
                return false
            }

            textView.layoutIfNeeded()
            let direction: MarkdownSelectionNavigationDirection = keyCode == .keyboardUpArrow ? .up : .down
            let lineAdvance = max(textView.baseMarkdownFont.lineHeight, textView.font?.lineHeight ?? 0, 1)
            guard let navigation = MarkdownTextSelectionNavigator.verticalMovement(
                from: currentSelection,
                direction: direction,
                lineAdvance: lineAdvance,
                documentLength: textLength,
                layoutBridge: textView.markdownLayoutBridge
            ) else {
                return false
            }
            let targetSelection = safeRange(navigation.selection, inLength: textLength)

            if direction == .down,
               activateInactiveWYSIWYGCodeBlockIfHit(
                characterIndex: targetSelection.location,
                point: navigation.targetPoint,
                in: textView,
                deferred: false
            ) {
                return true
            }

            isApplyingText = true
            textView.selectedRange = targetSelection
            isApplyingText = false
            markdownEditorUIKitCoordinatorLogger.debug(
                "Selection navigator vertical move. key=\(self.verticalArrowKeyName(for: keyCode), privacy: .public), from=(\(currentSelection.location, privacy: .public), \(currentSelection.length, privacy: .public)), to=(\(targetSelection.location, privacy: .public), \(targetSelection.length, privacy: .public)), targetPoint=(\(navigation.targetPoint.x, privacy: .public), \(navigation.targetPoint.y, privacy: .public)), caretRect=(\(navigation.caretRect.origin.x, privacy: .public), \(navigation.caretRect.origin.y, privacy: .public), \(navigation.caretRect.width, privacy: .public), \(navigation.caretRect.height, privacy: .public))"
            )
            synchronizeSelectionChange(in: textView, reason: "selectionDidChange")
            return true
        }

        @discardableResult
        private func applyEditorSessionResult(
            _ result: EditorTransactionResult,
            to textView: NativeUITextView,
            reason: String
        ) -> Bool {
            guard result.didChangeDocument || result.didChangeSelection else { return false }
            if result.didChangeDocument {
                invalidateSelectionDerivedWork()
            }
            let nextState = result.state
            let nextDisplay = nextState.displayState.display
            let displayLength = (nextDisplay as NSString).length
            let selection = clamped(nextState.selection.displayRange, length: displayLength)

            displayState = nextState.displayState
            wikiLinkMetadata = nextState.displayState.wikiLinkMetadata
            lastSyncedText = nextState.sourceText
            text = nextState.sourceText

            isApplyingText = true
            UIKitRenderAdapter.applyDisplayText(nextDisplay, to: textView)
            textView.selectedRange = selection
            isApplyingText = false

            restyle(
                textView,
                invalidation: result.renderPatch.invalidation,
                parsedDocument: nextState.parsedDocument,
                prefersDefaultScopedRestyling: result.didChangeDocument
            )
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView, parsedDocument: nextState.parsedDocument)
            updateCodeBlockSelections(in: textView, parsedDocument: nextState.parsedDocument)
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: reason)
            textView.undoManager?.removeAllActions()
            return true
        }

        private func nsRange(for textRange: UITextRange, in textView: UITextView) -> NSRange {
            let location = textView.offset(from: textView.beginningOfDocument, to: textRange.start)
            let length = textView.offset(from: textRange.start, to: textRange.end)
            let textLength = ((textView.text ?? "") as NSString).length
            return clamped(NSRange(location: location, length: length), length: textLength)
        }

        private func syncCompositionIfNeeded(in textView: NativeUITextView) -> Bool {
            guard let markedTextRange = textView.markedTextRange else {
                _ = editorSession.dispatch(.clearComposition)
                return false
            }
            let markedText = textView.text(in: markedTextRange) ?? ""
            let replacementRange = nsRange(for: markedTextRange, in: textView)
            let markedLength = (markedText as NSString).length
            updateEditorComposition(
                markedText: markedText,
                replacementDisplayRange: replacementRange,
                markedSelection: NSRange(location: markedLength, length: 0)
            )
            return true
        }

        func handleBacktab(in textView: NativeUITextView) {
            let input = formattingInput(for: textView)
            guard let edit = MarkdownTypingRules.backtabEdit(
                for: input.text,
                selectedRange: input.selection,
                configuration: textView.markdownConfiguration.core
            ) else { return }
            applyFormattingEdit(edit, to: textView)
        }

        func applyInlineReplacement(_ request: InlineReplacementRequest, to textView: NativeUITextView) {
            lastAppliedInlineReplacementID = request.id

            let currentText = (textView.text ?? "") as NSString
            let range = request.selection.displayRange
            guard range.location != NSNotFound,
                  range.location + range.length <= currentText.length else {
                return
            }

            if textView.markdownConfiguration.core.editingMode == .wysiwyg,
               applyWYSIWYGInlineReplacement(request, displayRange: range, to: textView) {
                return
            }

            let storageText = displayState?.storage ?? textView.text ?? ""
            let storageRange = request.selection.storageRange
                ?? displayState?.storageRange(forDisplayRange: range)
                ?? range
            let result = dispatchEditorTextEdit(
                MarkdownTextEdit(
                    range: storageRange,
                    replacement: request.storageFragment,
                    selectedRange: NSRange(
                        location: storageRange.location + (request.storageFragment as NSString).length,
                        length: 0
                    )
                ),
                source: .programmatic,
                storageText: storageText,
                displayState: displayState,
                displaySelection: textView.selectedRange
            )
            applyEditorSessionResult(result, to: textView, reason: "inlineReplacement")
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "inlineReplacement")
        }

        private func applyWYSIWYGInlineReplacement(
            _ request: InlineReplacementRequest,
            displayRange: NSRange,
            to textView: NativeUITextView
        ) -> Bool {
            guard let currentState = displayState, currentState.mode == .wysiwyg else {
                return false
            }

            let storageRange = currentState.storageRange(forDisplayRange: displayRange)
            applyFormattingEdit(
                MarkdownTextEdit(
                    range: storageRange,
                    replacement: request.storageFragment,
                    selectedRange: NSRange(
                        location: storageRange.location + (request.storageFragment as NSString).length,
                        length: 0
                    )
                ),
                to: textView
            )
            return true
        }

        func updateInlineSelectionState(
            in textView: NativeUITextView,
            parsedDocument precomputedDocument: MarkdownParsedDocument? = nil
        ) {
            let state = inlineSelectionState(in: textView, parsedDocument: precomputedDocument)
            let caretRect: CGRect?
            if let range = state?.selection.displayRange,
               let rect = rect(forCharacterRange: range, in: textView) {
                caretRect = rect
            } else {
                caretRect = nil
            }
            publishInlineSelectionState(state, caretRect: caretRect)
        }

        func updateCodeBlockSelections(
            in textView: NativeUITextView,
            parsedDocument precomputedDocument: MarkdownParsedDocument? = nil
        ) {
            let displayText = textView.text ?? ""
            let sourceText = sourceText(forDisplayText: displayText)
            let nsSourceText = sourceText as NSString
            let parsedDocument = parsedDocument(for: sourceText, document: precomputedDocument)
            let markup = parsedDocument.markup
            let activeTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: storageSelectionRange(forDisplaySelection: textView.selectedRange),
                markup: markup,
                in: nsSourceText
            )

            let selections = markup.descendants(includingSelf: true).compactMap { node -> CodeBlockSelection? in
                guard case .codeBlock(let language) = node.kind,
                      let tokenIndex = node.tokenIndex,
                      let contentRange = node.contentRange else {
                    return nil
                }
                let activeDisplayState = Self.displayStateForMappedDisplayRanges(displayState)
                let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: node.range)
                    ?? node.range
                guard !activeTokens.contains(tokenIndex),
                      let rect = rect(forCharacterRange: displayRange, in: textView),
                      NSMaxRange(contentRange) <= nsSourceText.length else {
                    return nil
                }
                return CodeBlockSelection(
                    id: tokenIndex,
                    rect: rect,
                    language: language,
                    code: nsSourceText.substring(with: contentRange)
                )
            }
            publishCodeBlockSelections(selections)
        }

        func updateTableSelection(in textView: NativeUITextView) {
            let displayText = textView.text ?? ""
            let sourceText = sourceText(forDisplayText: displayText)
            let parsedDocument = parsedDocument(for: sourceText)
            let storageSelection = storageSelectionRange(forDisplaySelection: textView.selectedRange)
            guard let candidate = Self.makeTableSelectionCandidate(
                sourceText: sourceText,
                displayState: displayState,
                storageSelection: storageSelection,
                parsedDocument: parsedDocument,
                configuration: configuration.core
            ) else {
                publishTableSelection(nil)
                return
            }
            let selection = rect(forCharacterRange: candidate.displayRange, in: textView).map {
                TableSelection(
                    id: candidate.id,
                    rect: $0,
                    context: candidate.context
                )
            }
            publishTableSelection(selection)
        }

        @discardableResult
        private func updateTableSelectionForTap(
            displayLocation: Int,
            in textView: NativeUITextView
        ) -> Bool {
            let displayText = textView.text ?? ""
            let sourceText = sourceText(forDisplayText: displayText)
            let parsedDocument = parsedDocument(for: sourceText)
            let displaySelection = safeRange(
                NSRange(location: displayLocation, length: 0),
                inLength: (displayText as NSString).length
            )
            let storageSelection = storageSelectionRange(forDisplaySelection: displaySelection)
            guard let candidate = Self.makeTableSelectionCandidate(
                sourceText: sourceText,
                displayState: displayState,
                storageSelection: storageSelection,
                parsedDocument: parsedDocument,
                configuration: configuration.core
            ) else {
                return false
            }
            isApplyingText = true
            textView.selectedRange = displaySelection
            isApplyingText = false
            applyTableSelectionCandidate(candidate, to: textView)
            return true
        }

        private func publishInlineSelectionState(_ state: InlineSelectionState?, caretRect: CGRect?) {
            DispatchQueue.main.async { [weak self] in
                self?.applyInlineSelectionState(state, caretRect: caretRect)
            }
        }

        private func applyInlineSelectionState(_ state: InlineSelectionState?, caretRect: CGRect?) {
            isWikiLinkActive = state?.kind == .wikiLink
            onInlineSelectionChange?(state)
            if let caretRect {
                onCaretRectChange?(caretRect)
            }
        }

        private func publishCodeBlockSelections(_ selections: [CodeBlockSelection]) {
            DispatchQueue.main.async { [weak self] in
                self?.applyCodeBlockSelections(selections)
            }
        }

        private func applyCodeBlockSelections(_ selections: [CodeBlockSelection]) {
            onCodeBlockSelectionChange?(selections)
        }

        private func publishTableSelection(_ selection: TableSelection?, force: Bool = false) {
            tableSelectionPublishGeneration += 1
            let generation = tableSelectionPublishGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.tableSelectionPublishGeneration else { return }
                let normalizedSelection = selection.map(Self.normalizedTableSelection)
                guard force || !Self.tableSelectionsEquivalent(self.lastPublishedTableSelection, normalizedSelection) else {
                    return
                }
                self.lastPublishedTableSelection = normalizedSelection
                self.onTableSelectionChange?(normalizedSelection)
            }
        }

        private func applyTableSelectionCandidate(
            _ candidate: TableSelectionCandidate?,
            to textView: NativeUITextView
        ) {
            guard let candidate,
                  let rect = rect(forCharacterRange: candidate.displayRange, in: textView) else {
                publishTableSelection(nil)
                return
            }
            publishTableSelection(
                TableSelection(
                    id: candidate.id,
                    rect: rect,
                    context: candidate.context
                )
            )
        }

        private static func normalizedTableSelection(_ selection: TableSelection) -> TableSelection {
            TableSelection(
                id: selection.id,
                rect: normalizedTableSelectionRect(selection.rect),
                context: selection.context
            )
        }

        private static func normalizedTableSelectionRect(_ rect: CGRect) -> CGRect {
            CGRect(
                x: round(rect.origin.x),
                y: round(rect.origin.y),
                width: round(rect.width),
                height: round(rect.height)
            )
        }

        private static func tableSelectionsEquivalent(_ lhs: TableSelection?, _ rhs: TableSelection?) -> Bool {
            switch (lhs, rhs) {
            case (nil, nil):
                return true
            case let (lhs?, rhs?):
                return lhs.id == rhs.id
                    && lhs.context == rhs.context
                    && lhs.rect == rhs.rect
            default:
                return false
            }
        }

        private func syncStorageState(from textView: NativeUITextView) {
            var storageState: MarkdownDisplayState
            if textView.markdownConfiguration.core.editingMode == .wysiwyg {
                if let displayState, displayState.mode == .wysiwyg {
                    storageState = MarkdownDisplayService.makeStorageState(
                        from: textView.text ?? "",
                        previousState: displayState,
                        configuration: textView.markdownConfiguration.core,
                        emojiResolver: textView.markdownConfiguration.services.emoji
                    )
                } else {
                    storageState = MarkdownDisplayService.makeDisplayState(
                        from: textView.text ?? "",
                        mode: .wysiwyg,
                        configuration: textView.markdownConfiguration.core,
                        emojiResolver: textView.markdownConfiguration.services.emoji
                    )
                }
            } else {
                let text = textView.text ?? ""
                let sourceText = displayState?.display == text
                    ? displayState?.storage ?? text
                    : text
                storageState = MarkdownDisplayService.makeDisplayState(
                    from: sourceText,
                    mode: .source,
                    configuration: textView.markdownConfiguration.core,
                    emojiResolver: textView.markdownConfiguration.services.emoji
                )
            }
            if textView.markdownConfiguration.core.editingMode == .wysiwyg {
                let parsedDocument = parsedDocument(for: storageState.storage)
                var retainedActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                    selectionRange: storageState.storageRange(forDisplayRange: textView.selectedRange),
                    markup: parsedDocument.markup,
                    in: storageState.storage as NSString
                )
                retainedActiveTokens.formUnion(storageState.activeTokenIndices)
                removeWYSIWYGAtomActiveTokens(from: &retainedActiveTokens, markup: parsedDocument.markup)
                let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                    from: retainedActiveTokens,
                    markup: parsedDocument.markup
                )
                if !sourceVisibleTokens.isEmpty,
                   storageState.activeTokenIndices != sourceVisibleTokens {
                    storageState = MarkdownDisplayService.makeDisplayState(
                        from: storageState.storage,
                        mode: .wysiwyg,
                        activeTokenIndices: sourceVisibleTokens,
                        configuration: textView.markdownConfiguration.core,
                        emojiResolver: textView.markdownConfiguration.services.emoji
                    )
                }
            }
            displayState = storageState
            wikiLinkMetadata = storageState.wikiLinkMetadata
            lastSyncedText = storageState.storage
            syncEditorSession(
                storageText: storageState.storage,
                displayState: storageState,
                displaySelection: textView.selectedRange
            )
            isApplyingText = true
            defer { isApplyingText = false }
            text = storageState.storage
            if textView.markdownConfiguration.core.editingMode == .wysiwyg,
               textView.text != storageState.display {
                let selection = textView.selectedRange
                let displayLength = (storageState.display as NSString).length
                UIKitRenderAdapter.applyDisplayText(storageState.display, to: textView)
                textView.selectedRange = NSRange(
                    location: min(selection.location, displayLength),
                    length: 0
                )
            }
        }

        private func activeDisplayStateForStyling() -> MarkdownDisplayState? {
            guard let displayState else { return nil }
            return displayState.mode == .wysiwyg || displayState.containsSourcePreviews ? displayState : nil
        }

        private func sourceText(forDisplayText displayText: String) -> String {
            guard let displayState else { return displayText }
            if displayState.mode == .wysiwyg {
                return displayState.storage
            }
            if displayState.display == displayText {
                return displayState.storage
            }
            return displayText
        }

        private static func displayStateForMappedDisplayRanges(
            _ displayState: MarkdownDisplayState?
        ) -> MarkdownDisplayState? {
            guard let displayState,
                  displayState.mode == .wysiwyg || displayState.containsSourcePreviews else {
                return nil
            }
            return displayState
        }

        private func currentDisplayState(for textView: NativeUITextView) -> MarkdownDisplayState? {
            guard let displayState,
                  displayState.display == (textView.text ?? "") else {
                return nil
            }
            return displayState
        }

        @discardableResult
        private func syncSelectionContext(for textView: NativeUITextView) -> EditorSelectionContext {
            let currentDisplayState = currentDisplayState(for: textView)
            syncEditorSession(
                storageText: currentDisplayState?.storage ?? textView.text ?? "",
                displayState: currentDisplayState,
                displaySelection: textView.selectedRange
            )
            return editorSession.selectionContext
        }

        private func storageSelectionRange(forDisplaySelection selection: NSRange) -> NSRange {
            guard let displayState,
                  displayState.mode == .wysiwyg else { return selection }
            return displayState.storageRange(forDisplayRange: selection)
        }

        private func activeWYSIWYGSourceVisibleTokenIndices(
            from activeTokens: Set<Int>,
            markup: MarkdownMarkupNode
        ) -> Set<Int> {
            var visible: Set<Int> = []
            for node in markup.descendants(includingSelf: true) {
                guard let tokenIndex = node.tokenIndex,
                      activeTokens.contains(tokenIndex) else {
                    continue
                }
                guard node.isSourceRevealWhenActive else {
                    continue
                }
                visible.insert(tokenIndex)
            }
            return visible
        }

        private func activeExplicitSourceRevealTokenIndices(
            from activeTokens: Set<Int>,
            markup: MarkdownMarkupNode
        ) -> Set<Int> {
            guard let previous = displayState?.sourceRevealTokenIndices,
                  !previous.isEmpty else {
                return []
            }

            var visible: Set<Int> = []
            for node in markup.descendants(includingSelf: true) {
                guard let tokenIndex = node.tokenIndex,
                      previous.contains(tokenIndex),
                      activeTokens.contains(tokenIndex) else {
                    continue
                }
                visible.insert(tokenIndex)
            }
            return visible
        }

        private func removeWYSIWYGAtomActiveTokens(
            from activeTokens: inout Set<Int>,
            markup: MarkdownMarkupNode
        ) {
            guard displayState?.mode == .wysiwyg else { return }
            for node in markup.descendants(includingSelf: true) where node.kind.isWYSIWYGAtomMarkup {
                if let tokenIndex = node.tokenIndex {
                    activeTokens.remove(tokenIndex)
                }
            }
        }

        private func restoreWYSIWYGSourceRevealActiveTokens(
            from activeTokens: inout Set<Int>,
            displaySelection: NSRange,
            markup: MarkdownMarkupNode
        ) {
            guard let displayState, displayState.mode == .wysiwyg else { return }

            for node in markup.descendants(includingSelf: true) {
                guard let tokenIndex = node.tokenIndex,
                      node.isSourceRevealWhenActive,
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                      shouldRevealWYSIWYGSource(
                        tokenIndex: tokenIndex,
                        displayRange: displayRange,
                        displaySelection: displaySelection,
                        displayState: displayState,
                        node: node
                      ) else {
                    continue
                }
                activeTokens.insert(tokenIndex)
            }
        }

        private func shouldRevealWYSIWYGSource(
            tokenIndex: Int,
            displayRange: NSRange,
            displaySelection: NSRange,
            displayState: MarkdownDisplayState,
            node: MarkdownMarkupNode
        ) -> Bool {
            if displaySelection.length > 0 {
                return displaySelectionStartsInDisplayRange(displaySelection, displayRange: displayRange)
            }

            let wasAlreadyVisible = displayState.activeTokenIndices.contains(tokenIndex)
            if wasAlreadyVisible {
                return displaySelection.location >= displayRange.location
                    && displaySelection.location <= NSMaxRange(displayRange)
            }

            if node.isSourceRevealInlineWhenActive {
                return displaySelection.location >= displayRange.location
                    && displaySelection.location <= NSMaxRange(displayRange)
            }

            return displaySelection.location >= displayRange.location
                && displaySelection.location < NSMaxRange(displayRange)
        }

        private func displaySelectionStartsInDisplayRange(
            _ displaySelection: NSRange,
            displayRange: NSRange
        ) -> Bool {
            displaySelection.location >= displayRange.location
                && displaySelection.location < NSMaxRange(displayRange)
        }

        @discardableResult
        private func deactivateActiveWYSIWYGSourceRevealIfTapOutside(
            characterIndex: Int,
            point: CGPoint,
            in textView: NativeUITextView
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg,
                  !currentState.activeTokenIndices.isEmpty else {
                return false
            }

            let sourceText = currentState.storage
            let parsedDocument = parsedDocument(for: sourceText)
            let nsDisplay = currentState.display as NSString
            let activeNodes: [(node: MarkdownMarkupNode, displayRange: NSRange, rect: CGRect)] = parsedDocument.markup
                .descendants(includingSelf: true)
                .compactMap { node in
                    guard node.isSourceRevealWhenActive,
                          let tokenIndex = node.tokenIndex,
                          currentState.activeTokenIndices.contains(tokenIndex),
                          let displayRange = currentState.mergedDisplayRange(intersectingStorageRange: node.range),
                          displayRange.length > 0 else {
                        return nil
                    }
                    let rect: CGRect?
                    if node.isSourceRevealBlockWhenActive {
                        rect = sourceBlockHitRect(for: displayRange, in: textView, displayText: nsDisplay)
                    } else {
                        rect = inlineSourceHitRect(for: displayRange, in: textView)
                    }
                    guard let rect else { return nil }
                    return (node: node, displayRange: displayRange, rect: rect)
                }

            guard !activeNodes.isEmpty else { return false }
            if activeNodes.contains(where: { $0.rect.contains(point) }) {
                return false
            }

            let targetDisplayLocation = sourceRevealExitDisplayLocation(
                characterIndex: characterIndex,
                point: point,
                activeNodes: activeNodes,
                displayText: nsDisplay
            )
            let targetDisplaySelection = NSRange(location: targetDisplayLocation, length: 0)
            let sourceSelection = currentState.storageRange(forDisplayRange: targetDisplaySelection)
            var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: sourceSelection,
                markup: parsedDocument.markup,
                in: sourceText as NSString
            )
            removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsedDocument.markup)
            restoreWYSIWYGSourceRevealActiveTokens(
                from: &nextActiveTokens,
                displaySelection: targetDisplaySelection,
                markup: parsedDocument.markup
            )

            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                guard self.refreshWYSIWYGDisplayStateForActiveSourceBlocks(
                    in: textView,
                    sourceText: sourceText,
                    sourceSelection: sourceSelection,
                    markup: parsedDocument.markup,
                    activeTokenIndices: nextActiveTokens
                ) else {
                    return
                }
                textView.becomeFirstResponder()
                self.restyle(textView)
                self.postSelectionStates(from: textView)
                self.updateInlineSelectionState(in: textView)
                self.updateCodeBlockSelections(in: textView)
                textView.publishEditorDebug(reason: "sourceRevealExitTap")
                textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "sourceRevealExitTap")
            }
            return true
        }

        private func sourceRevealExitDisplayLocation(
            characterIndex: Int,
            point: CGPoint,
            activeNodes: [(node: MarkdownMarkupNode, displayRange: NSRange, rect: CGRect)],
            displayText: NSString
        ) -> Int {
            let displayLength = displayText.length
            let clampedCharacterIndex = min(max(characterIndex, 0), displayLength)
            if !activeNodes.contains(where: { contains(clampedCharacterIndex, in: $0.displayRange) }) {
                return clampedCharacterIndex
            }

            let minY = activeNodes.map { $0.rect.minY }.min() ?? point.y
            if point.y < minY {
                let lower = activeNodes.map { $0.displayRange.location }.min() ?? clampedCharacterIndex
                return previousVisibleDisplayLocation(before: lower, in: displayText)
            }

            let upper = activeNodes.map { NSMaxRange($0.displayRange) }.max() ?? clampedCharacterIndex
            return nextVisibleDisplayLocation(after: upper, in: displayText)
        }

        private func previousVisibleDisplayLocation(before location: Int, in displayText: NSString) -> Int {
            var cursor = min(max(location, 0), displayText.length)
            while cursor > 0 {
                let previous = cursor - 1
                let character = displayText.substring(with: NSRange(location: previous, length: 1))
                if character != "\n" {
                    return previous
                }
                cursor = previous
            }
            return cursor
        }

        private func nextVisibleDisplayLocation(after location: Int, in displayText: NSString) -> Int {
            var cursor = min(max(location, 0), displayText.length)
            while cursor < displayText.length {
                let character = displayText.substring(with: NSRange(location: cursor, length: 1))
                if character != "\n" {
                    return cursor
                }
                cursor += 1
            }
            return cursor
        }

        @discardableResult
        private func activateInactiveWYSIWYGInlineSourceIfHit(
            characterIndex: Int,
            point: CGPoint,
            in textView: NativeUITextView
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg else {
                return false
            }

            let sourceText = currentState.storage
            let parsedDocument = parsedDocument(for: sourceText)
            let candidates: [(node: MarkdownMarkupNode, displayRange: NSRange)] = parsedDocument.markup
                .descendants(includingSelf: true)
                .compactMap { node in
                    guard node.isSourceRevealInlineWhenActive,
                          let tokenIndex = node.tokenIndex,
                          !currentState.activeTokenIndices.contains(tokenIndex),
                          let displayRange = currentState.mergedDisplayRange(intersectingStorageRange: node.range),
                          displayRange.length > 0 else {
                        return nil
                    }
                    return (node, displayRange)
                }
                .sorted { lhs, rhs in
                    if lhs.displayRange.length == rhs.displayRange.length {
                        return lhs.node.range.length < rhs.node.range.length
                    }
                    return lhs.displayRange.length < rhs.displayRange.length
                }

            guard !candidates.isEmpty else { return false }

            let characterMatch = candidates.first { contains(characterIndex, in: $0.displayRange) }
            let visualMatch = characterMatch ?? candidates.first { candidate in
                guard let rect = inlineSourceHitRect(for: candidate.displayRange, in: textView) else {
                    return false
                }
                return rect.contains(point)
            }

            guard let match = visualMatch,
                  let tokenIndex = match.node.tokenIndex else {
                return false
            }

            let lower = match.displayRange.location
            let upper = max(lower, NSMaxRange(match.displayRange) - 1)
            let displayLocation = min(max(characterIndex, lower), upper)
            let displaySelection = NSRange(location: displayLocation, length: 0)
            let sourceSelection = currentState.storageRange(forDisplayRange: displaySelection)
            let nextActiveTokens: Set<Int> = [tokenIndex]

            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                guard self.refreshWYSIWYGDisplayStateForActiveSourceBlocks(
                    in: textView,
                    sourceText: sourceText,
                    sourceSelection: sourceSelection,
                    markup: parsedDocument.markup,
                    activeTokenIndices: nextActiveTokens
                ) else {
                    return
                }
                textView.becomeFirstResponder()
                self.restyle(textView)
                self.postSelectionStates(from: textView)
                self.updateInlineSelectionState(in: textView)
                self.updateCodeBlockSelections(in: textView)
                textView.publishEditorDebug(reason: "inlineSourceActivation")
                textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "inlineSourceActivation")
            }
            return true
        }

        private func inlineSourceHitRect(
            for displayRange: NSRange,
            in textView: NativeUITextView
        ) -> CGRect? {
            guard var rect = contentRect(forCharacterRange: displayRange, in: textView),
                  isUsableSourceBlockRect(rect) else {
                return nil
            }
            let minHitHeight = max(textView.font?.lineHeight ?? 0, 28)
            if rect.height < minHitHeight {
                rect.origin.y -= (minHitHeight - rect.height) / 2
                rect.size.height = minHitHeight
            }
            return rect.insetBy(dx: -8, dy: -6)
        }

        @discardableResult
        private func activateInactiveWYSIWYGCodeBlockIfHit(
            characterIndex: Int,
            point: CGPoint,
            in textView: NativeUITextView,
            deferred: Bool = true
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg else {
                return false
            }

            let inactiveRanges = inactiveSourceBlockDisplayRanges(displayState: currentState)
            guard !inactiveRanges.isEmpty else { return false }

            let displayRange = inactiveRanges.first(where: { contains(characterIndex, in: $0) })
                ?? inactiveRanges.first(where: { range in
                    guard let rect = sourceBlockHitRect(
                        for: range,
                        in: textView,
                        displayText: currentState.display as NSString
                    ) else { return false }
                    return rect.contains(point)
                })
            guard let displayRange else {
                markdownEditorUIKitCoordinatorLogger.debug(
                    "Source block tap missed inactive ranges. characterIndex=\(characterIndex, privacy: .public), point=(\(point.x, privacy: .public), \(point.y, privacy: .public)), inactiveRanges=\(inactiveRanges.count, privacy: .public)"
                )
                return false
            }

            let lower = displayRange.location
            let upper = max(lower, NSMaxRange(displayRange) - 1)
            let displayLocation = min(max(characterIndex, lower), upper)
            let activate = { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.activateWYSIWYGSourceBlockForEditing(
                    displayRange: NSRange(location: displayLocation, length: 0),
                    inactiveDisplayRange: displayRange,
                    in: textView
                )
            }
            if deferred {
                DispatchQueue.main.async(execute: activate)
            } else {
                activate()
            }
            return true
        }

        private func inactiveSourceBlockDisplayRanges(displayState: MarkdownDisplayState) -> [NSRange] {
            let parsedDocument = parsedDocument(for: displayState.storage)
            return parsedDocument.markup.descendants(includingSelf: true).compactMap { node -> NSRange? in
                guard let tokenIndex = node.tokenIndex,
                      !displayState.activeTokenIndices.contains(tokenIndex),
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                      displayRange.length > 0 else {
                    return nil
                }
                guard node.isSourceRevealBlockWhenActive else {
                    return nil
                }
                return displayRange
            }
        }

        private func contains(_ location: Int, in range: NSRange) -> Bool {
            location >= range.location && location < NSMaxRange(range)
        }

        private func sourceBlockHitRect(
            for displayRange: NSRange,
            in textView: NativeUITextView,
            displayText: NSString
        ) -> CGRect? {
            var rect = contentRect(forCharacterRange: displayRange, in: textView)
            if rect.map(isUsableSourceBlockRect) != true {
                rect = nil
            }
            if rect == nil {
                rect = estimatedSourceBlockLineRect(
                    for: displayRange,
                    in: textView,
                    displayText: displayText
                )
            }
            guard var rect, isUsableSourceBlockRect(rect) else {
                return nil
            }
            let contentMinX = textView.textContainerInset.left
            let contentWidth = max(
                0,
                textView.bounds.width - textView.textContainerInset.left - textView.textContainerInset.right
            )
            rect.origin.x = contentMinX
            rect.size.width = contentWidth
            return rect.insetBy(dx: -2, dy: -8)
        }

        private func estimatedSourceBlockLineRect(
            for displayRange: NSRange,
            in textView: NativeUITextView,
            displayText: NSString
        ) -> CGRect? {
            let fullRange = NSRange(location: 0, length: displayText.length)
            guard let paragraphRange = clampedParagraphRange(containing: displayRange, in: displayText) else {
                return nil
            }
            if let paragraphRect = contentRect(forCharacterRange: paragraphRange, in: textView),
               isUsableSourceBlockRect(paragraphRect) {
                return paragraphRect
            }

            let lineHeight = max(textView.font?.lineHeight ?? 0, (textView.font?.pointSize ?? 17) + 4)
            let previousRect = nearestUsableParagraphRect(
                before: paragraphRange.location,
                displayText: displayText,
                fullRange: fullRange,
                textView: textView
            )
            let nextRect = nearestUsableParagraphRect(
                after: NSMaxRange(paragraphRange),
                displayText: displayText,
                fullRange: fullRange,
                textView: textView
            )

            let y: CGFloat
            switch (previousRect, nextRect) {
            case let (previous?, next?) where next.minY > previous.maxY:
                y = previous.maxY + ((next.minY - previous.maxY - lineHeight) / 2)
            case let (previous?, _):
                y = previous.maxY + lineHeight * 0.6
            case let (_, next?):
                y = max(0, next.minY - lineHeight * 1.6)
            default:
                let lineIndex = displayText.substring(with: NSRange(location: 0, length: paragraphRange.location))
                    .filter { $0 == "\n" }
                    .count
                y = textView.textContainerInset.top + CGFloat(lineIndex) * lineHeight
            }

            return CGRect(
                x: textView.textContainerInset.left,
                y: max(0, y),
                width: max(textView.bounds.width - textView.textContainerInset.left - textView.textContainerInset.right, 1),
                height: lineHeight
            )
        }

        private func nearestUsableParagraphRect(
            before location: Int,
            displayText: NSString,
            fullRange: NSRange,
            textView: NativeUITextView
        ) -> CGRect? {
            var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
            while cursor > fullRange.location {
                let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor - 1, length: 0))
                cursor = paragraphRange.location
                guard paragraphRange.length > 0,
                      paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                    continue
                }
                if let rect = contentRect(forCharacterRange: paragraphRange, in: textView),
                   isUsableSourceBlockRect(rect) {
                    return rect
                }
            }
            return nil
        }

        private func nearestUsableParagraphRect(
            after location: Int,
            displayText: NSString,
            fullRange: NSRange,
            textView: NativeUITextView
        ) -> CGRect? {
            var cursor = min(max(location, fullRange.location), NSMaxRange(fullRange))
            while cursor < NSMaxRange(fullRange) {
                let paragraphRange = displayText.paragraphRange(for: NSRange(location: cursor, length: 0))
                cursor = max(NSMaxRange(paragraphRange), cursor + 1)
                guard paragraphRange.length > 0,
                      paragraphHasVisibleContent(paragraphRange, in: displayText) else {
                    continue
                }
                if let rect = contentRect(forCharacterRange: paragraphRange, in: textView),
                   isUsableSourceBlockRect(rect) {
                    return rect
                }
            }
            return nil
        }

        private func clampedParagraphRange(containing range: NSRange, in text: NSString) -> NSRange? {
            guard text.length > 0 else { return nil }
            let location = min(max(0, range.location), text.length - 1)
            let length = min(max(0, range.length), max(0, text.length - location))
            return text.paragraphRange(for: NSRange(location: location, length: length))
        }

        private func paragraphHasVisibleContent(_ range: NSRange, in text: NSString) -> Bool {
            let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
            guard safeRange.length > 0 else { return false }
            return !text.substring(with: safeRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        private func isUsableSourceBlockRect(_ rect: CGRect) -> Bool {
            !rect.isNull
                && !rect.isInfinite
                && rect.origin.x.isFinite
                && rect.origin.y.isFinite
                && rect.width.isFinite
                && rect.height.isFinite
                && rect.width > 0
                && rect.height > 0
        }

        @discardableResult
        private func activateWYSIWYGTableSourceForEditing(in textView: NativeUITextView) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg else {
                return false
            }

            let sourceText = currentState.storage
            let parsedDocument = parsedDocument(for: sourceText)
            let mappedSourceSelection = currentState.storageRange(forDisplayRange: textView.selectedRange)
            let tableContext = MarkdownTableEditingRules.context(
                in: parsedDocument,
                selectedRange: mappedSourceSelection
            ) ?? lastPublishedTableSelection?.context
            guard let tableContext,
                  let tableNode = tableNode(matching: tableContext.tableRange, in: parsedDocument.markup),
                  let tokenIndex = tableNode.tokenIndex else {
                return false
            }

            var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: mappedSourceSelection,
                markup: parsedDocument.markup,
                in: sourceText as NSString
            )
            nextActiveTokens.insert(tokenIndex)
            removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsedDocument.markup)

            let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                from: nextActiveTokens,
                markup: parsedDocument.markup
            )
            let explicitSourceRevealTokens: Set<Int> = [tokenIndex]
            let nextState = MarkdownDisplayService.makeDisplayState(
                from: sourceText,
                mode: .wysiwyg,
                activeTokenIndices: sourceVisibleTokens,
                sourceRevealTokenIndices: explicitSourceRevealTokens,
                configuration: textView.markdownConfiguration.core,
                emojiResolver: textView.markdownConfiguration.services.emoji
            )
            let sourceSelection = tableSourceSelection(
                mappedSourceSelection,
                tableRange: tableContext.tableRange
            )
            let displaySelection = nextState.displayRange(forStorageRange: sourceSelection)
            let displayLength = (nextState.display as NSString).length
            let selectionLocation = min(displaySelection.location, displayLength)
            let safeSelection = NSRange(
                location: selectionLocation,
                length: min(displaySelection.length, max(0, displayLength - selectionLocation))
            )

            displayState = nextState
            wikiLinkMetadata = nextState.wikiLinkMetadata
            lastSyncedText = nextState.storage
            isApplyingText = true
            defer { isApplyingText = false }
            text = nextState.storage
            UIKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
            textView.selectedRange = safeSelection

            textView.becomeFirstResponder()
            restyle(textView)
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            updateTableSelection(in: textView)
            syncEditorSession(
                storageText: nextState.storage,
                displayState: nextState,
                displaySelection: safeSelection
            )
            textView.publishEditorDebug(reason: "tableSourceActivation")
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "tableSourceActivation")
            return true
        }

        private func tableNode(matching range: NSRange, in markup: MarkdownMarkupNode) -> MarkdownMarkupNode? {
            markup.descendants(includingSelf: true).first { node in
                guard case .table = node.kind else { return false }
                return node.range == range
            }
        }

        private func tableSourceSelection(_ sourceSelection: NSRange, tableRange: NSRange) -> NSRange {
            if sourceSelection.length > 0,
               NSIntersectionRange(sourceSelection, tableRange).length > 0 {
                return sourceSelection
            }
            if sourceSelection.location >= tableRange.location,
               sourceSelection.location <= NSMaxRange(tableRange) {
                return sourceSelection
            }
            return NSRange(location: tableRange.location, length: 0)
        }

        @discardableResult
        private func activateWYSIWYGCodeBlockForEditing(
            displayRange: NSRange,
            inactiveDisplayRange: NSRange,
            in textView: NativeUITextView
        ) -> Bool {
            activateWYSIWYGSourceBlockForEditing(
                displayRange: displayRange,
                inactiveDisplayRange: inactiveDisplayRange,
                in: textView
            )
        }

        @discardableResult
        private func activateWYSIWYGSourceBlockForEditing(
            displayRange: NSRange,
            inactiveDisplayRange: NSRange,
            in textView: NativeUITextView
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg else {
                return false
            }

            let sourceText = currentState.storage
            let parsedDocument = parsedDocument(for: sourceText)
            let markup = parsedDocument.markup
            let mappedSourceSelection = currentState.storageRange(forDisplayRange: displayRange)
            let sourceSelection = sourceBlockSelection(
                mappedSourceSelection,
                inactiveDisplayRange: inactiveDisplayRange,
                displayState: currentState,
                markup: markup
            )
            var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: sourceSelection,
                markup: markup,
                in: sourceText as NSString
            )
            removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: markup)

            let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                from: nextActiveTokens,
                markup: markup
            )
            markdownEditorUIKitCoordinatorLogger.debug(
                "Activate WYSIWYG source block requested. displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), inactiveDisplayRange=(\(inactiveDisplayRange.location, privacy: .public), \(inactiveDisplayRange.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), visibleTokens=\(sourceVisibleTokens.count, privacy: .public), currentVisibleTokens=\(currentState.activeTokenIndices.count, privacy: .public)"
            )
            guard !sourceVisibleTokens.isEmpty,
                  currentState.activeTokenIndices != sourceVisibleTokens else {
                markdownEditorUIKitCoordinatorLogger.debug("Activate WYSIWYG source block rejected before refresh")
                return false
            }

            guard refreshWYSIWYGDisplayStateForActiveSourceBlocks(
                in: textView,
                sourceText: sourceText,
                sourceSelection: sourceSelection,
                markup: markup,
                activeTokenIndices: nextActiveTokens
            ) else {
                return false
            }

            textView.becomeFirstResponder()
            restyle(textView)
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            textView.publishEditorDebug(reason: "codeBlockActivation")
            textView.scheduleJumpRevealSelectionInVisibleRect(reason: "codeBlockActivation")
            let finalDisplayState = displayState
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                let activeState = self.displayState ?? finalDisplayState
                if let activeState, activeState.mode == .wysiwyg {
                    let displaySelection = activeState.displayRange(forStorageRange: sourceSelection)
                    let displayLength = (activeState.display as NSString).length
                    let location = min(displaySelection.location, displayLength)
                    textView.selectedRange = NSRange(
                        location: location,
                        length: min(displaySelection.length, max(0, displayLength - location))
                    )
                }
                textView.becomeFirstResponder()
                textView.publishEditorDebug(reason: "codeBlockActivation-finalFocus")
                textView.scheduleJumpRevealSelectionInVisibleRect(reason: "codeBlockActivation")
            }
            return true
        }

        private func sourceBlockSelection(
            _ mappedSelection: NSRange,
            inactiveDisplayRange: NSRange,
            displayState: MarkdownDisplayState,
            markup: MarkdownMarkupNode
        ) -> NSRange {
            guard let node = markup.descendants(includingSelf: true).first(where: { node in
                guard node.isSourceRevealBlockWhenActive,
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                    return false
                }
                return displayRange == inactiveDisplayRange
            }),
                  let contentRange = node.contentRange,
                  sourceRevealSelectionUsesContentRange(node.kind) else {
                return mappedSelection
            }

            let lower = contentRange.location
            let upper = NSMaxRange(contentRange)
            let location = min(max(mappedSelection.location, lower), upper)
            return NSRange(location: location, length: 0)
        }

        private func sourceRevealSelectionUsesContentRange(_ kind: MarkdownMarkupKind) -> Bool {
            switch kind {
            case .codeBlock, .mermaidBlock:
                return true
            default:
                return false
            }
        }

        private func refreshWYSIWYGDisplayStateForActiveSourceBlocks(
            in textView: NativeUITextView,
            sourceText: String,
            sourceSelection: NSRange,
            markup: MarkdownMarkupNode,
            activeTokenIndices: Set<Int>
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  displayState?.mode == .wysiwyg else {
                return false
            }
            let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                from: activeTokenIndices,
                markup: markup
            )
            let explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
                from: activeTokenIndices,
                markup: markup
            )
            guard displayState?.activeTokenIndices != sourceVisibleTokens
                    || displayState?.sourceRevealTokenIndices != explicitSourceRevealTokens else {
                return false
            }

            let nextState = MarkdownDisplayService.makeDisplayState(
                from: sourceText,
                mode: .wysiwyg,
                activeTokenIndices: sourceVisibleTokens,
                sourceRevealTokenIndices: explicitSourceRevealTokens,
                configuration: textView.markdownConfiguration.core,
                emojiResolver: textView.markdownConfiguration.services.emoji
            )
            let adjustedSourceSelection = normalizedWYSIWYGSourceRevealSelection(
                sourceSelection,
                markup: markup,
                activeTokenIndices: sourceVisibleTokens
            )
            let displaySelection = nextState.displayRange(forStorageRange: adjustedSourceSelection)
            let displayLength = (nextState.display as NSString).length
            let safeLocation = min(displaySelection.location, displayLength)
            let safeSelection = NSRange(
                location: safeLocation,
                length: min(displaySelection.length, max(0, displayLength - safeLocation))
            )

            displayState = nextState
            wikiLinkMetadata = nextState.wikiLinkMetadata
            lastSyncedText = nextState.storage
            isApplyingText = true
            defer { isApplyingText = false }
            text = nextState.storage
            UIKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
            textView.selectedRange = safeSelection
            return true
        }

        private func normalizedWYSIWYGSourceRevealSelection(
            _ sourceSelection: NSRange,
            markup: MarkdownMarkupNode,
            activeTokenIndices: Set<Int>
        ) -> NSRange {
            guard displayState?.mode == .wysiwyg else { return sourceSelection }
            if sourceSelection.length > 0 {
                return expandedWYSIWYGSourceRevealRangeSelection(
                    sourceSelection,
                    markup: markup,
                    activeTokenIndices: activeTokenIndices
                )
            }

            let matchingNodes = markup.descendants(includingSelf: true).filter { node in
                guard let tokenIndex = node.tokenIndex,
                      activeTokenIndices.contains(tokenIndex),
                      node.isSourceRevealWhenActive else {
                    return false
                }

                return sourceSelection.location >= node.range.location
                    && sourceSelection.location <= NSMaxRange(node.range)
            }

            guard let node = matchingNodes.min(by: { $0.range.length < $1.range.length }) else {
                return sourceSelection
            }

            let isBoundarySelection = sourceSelection.location <= node.range.location
                || sourceSelection.location >= NSMaxRange(node.range)
            guard isBoundarySelection else {
                return sourceSelection
            }

            guard node.isSourceRevealInlineWhenActive || sourceRevealSelectionUsesContentRange(node.kind) else {
                return sourceSelection
            }

            return NSRange(
                location: preferredSourceRevealCaretLocation(in: node, fallback: sourceSelection.location),
                length: 0
            )
        }

        private func expandedWYSIWYGSourceRevealRangeSelection(
            _ sourceSelection: NSRange,
            markup: MarkdownMarkupNode,
            activeTokenIndices: Set<Int>
        ) -> NSRange {
            guard sourceSelection.location != NSNotFound else { return sourceSelection }

            var lower = sourceSelection.location
            var upper = NSMaxRange(sourceSelection)
            for node in markup.descendants(includingSelf: true) {
                guard let tokenIndex = node.tokenIndex,
                      activeTokenIndices.contains(tokenIndex),
                      node.isSourceRevealWhenActive,
                      case .heading = node.kind,
                      let contentRange = node.contentRange,
                      NSIntersectionRange(sourceSelection, contentRange).length > 0 else {
                    continue
                }

                if sourceSelection.location <= contentRange.location {
                    lower = min(lower, node.range.location)
                }
                if NSMaxRange(sourceSelection) >= NSMaxRange(contentRange) {
                    upper = max(upper, NSMaxRange(node.range))
                }
            }

            guard lower != sourceSelection.location || upper != NSMaxRange(sourceSelection) else {
                return sourceSelection
            }
            return NSRange(location: lower, length: max(0, upper - lower))
        }

        private func preferredSourceRevealCaretLocation(in node: MarkdownMarkupNode, fallback: Int) -> Int {
            if let contentRange = node.contentRange, contentRange.length > 0 {
                return contentRange.location
            }

            let lower = node.range.location
            let upper = max(lower, NSMaxRange(node.range) - 1)
            return min(max(max(lower, fallback), lower + 1), upper)
        }

        private func apply(_ edit: MarkdownTextEdit, to textView: NativeUITextView) {
            let result = dispatchEditorTextEdit(
                edit,
                source: .programmatic,
                storageText: displayState?.storage ?? textView.text ?? "",
                displayState: displayState,
                displaySelection: textView.selectedRange
            )
            applyEditorSessionResult(result, to: textView, reason: "formattingEdit")
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "formattingEdit")
        }

        private func safeRange(_ range: NSRange, inLength length: Int) -> NSRange {
            let location = min(max(0, range.location), length)
            let remainingLength = max(0, length - location)
            return NSRange(location: location, length: min(max(0, range.length), remainingLength))
        }

        private func postInsertTextCompletion(applied: Bool, insertedText: String, textView: NativeUITextView) {
            guard let name = configuration.services.bus.insertTextDidComplete else { return }
            let selection = textView.selectedRange
            let storageText = displayState?.storage ?? textView.text ?? ""
            NotificationCenter.default.post(
                name: name,
                object: textView,
                userInfo: [
                    "applied": applied,
                    "selectionLocation": selection.location,
                    "selectionLength": selection.length,
                    "textLength": (storageText as NSString).length,
                    "containsInsertedText": storageText.contains(insertedText)
                ]
            )
        }

        private func postSetSelectionCompletion(applied: Bool, textView: NativeUITextView) {
            guard let name = configuration.services.bus.setSelectionDidComplete else { return }
            let selection = textView.selectedRange
            NotificationCenter.default.post(
                name: name,
                object: textView,
                userInfo: [
                    "applied": applied,
                    "selectionLocation": selection.location,
                    "selectionLength": selection.length,
                    "textLength": ((textView.text ?? "") as NSString).length
                ]
            )
        }

        private func postSimulatedVerticalArrowHoldCompletion(
            applied: Bool,
            key: String,
            repeatCount: Int,
            textView: NativeUITextView
        ) {
            guard let name = configuration.services.bus.simulateVerticalArrowHoldDidComplete else { return }
            let selection = textView.selectedRange
            NotificationCenter.default.post(
                name: name,
                object: textView,
                userInfo: [
                    "applied": applied,
                    "key": key,
                    "repeatCount": repeatCount,
                    "selectionLocation": selection.location,
                    "selectionLength": selection.length,
                    "textLength": ((textView.text ?? "") as NSString).length
                ]
            )
        }

        private func horizontalRuleFillColumnCount(for textView: NativeUITextView) -> Int? {
            let availableWidth = textView.bounds.width
                - textView.textContainerInset.left
                - textView.textContainerInset.right
            guard availableWidth > 0 else { return nil }
            let hyphenWidth = ("-" as NSString).size(withAttributes: [.font: textView.baseMarkdownFont]).width
            guard hyphenWidth > 0 else { return nil }
            return Int(availableWidth / hyphenWidth)
        }

        private func updateAutocorrectionSettings(
            _ textView: NativeUITextView,
            caretLocation: Int,
            markup: MarkdownMarkupNode
        ) {
            let sourceLength = NSMaxRange(markup.range)
            let caretLocation = min(max(caretLocation, 0), sourceLength)
            let inSuppressedInlineNode = markup.descendants(includingSelf: true).contains { node in
                guard node.kind.isSpellingSuppressedInlineMarkup else {
                    return false
                }
                return NSLocationInRange(caretLocation, node.range)
            }
            let shouldDisableSpelling = MarkdownDetection.isInsideCodeBlock(
                location: caretLocation,
                markup: markup
            ) || MarkdownDetection.isInsideLatex(
                location: caretLocation,
                markup: markup
            ) || inSuppressedInlineNode

            guard cachedSpellingDisabled != shouldDisableSpelling else { return }
            cachedSpellingDisabled = shouldDisableSpelling

            textView.autocorrectionType = shouldDisableSpelling ? .no : .yes
            textView.spellCheckingType = shouldDisableSpelling ? .no : .yes
            textView.smartQuotesType = shouldDisableSpelling ? .no : .yes
            textView.smartDashesType = .no
        }

        private func inlineSelectionState(
            in textView: NativeUITextView,
            parsedDocument precomputedDocument: MarkdownParsedDocument? = nil
        ) -> InlineSelectionState? {
            let input = formattingInput(for: textView)
            let displayText = textView.text ?? ""
            let parsedDocument = parsedDocument(for: input.text, document: precomputedDocument)
            return Self.makeInlineSelectionState(
                sourceText: input.text,
                displayText: displayText,
                displayState: displayState,
                storageSelection: input.selection,
                parsedDocument: parsedDocument
            )
        }

        private static func makeInlineSelectionState(
            sourceText: String,
            displayText: String,
            displayState: MarkdownDisplayState?,
            storageSelection: NSRange,
            parsedDocument: MarkdownParsedDocument
        ) -> InlineSelectionState? {
            let nsSourceText = sourceText as NSString
            let nsDisplayText = displayText as NSString
            let markup = parsedDocument.markup
            let selectionLocation = min(storageSelection.location, nsSourceText.length)
            let activeDisplayState = displayStateForMappedDisplayRanges(displayState)
            let wikiLinkMetadata = displayState?.wikiLinkMetadata ?? [:]

            for node in markup.descendants(includingSelf: true) where node.kind == .imageEmbed {
                guard Self.nodeContainsSelectionOrStandaloneParagraph(
                        node,
                        selectionLocation: selectionLocation,
                        in: nsSourceText
                      ),
                      !MarkdownDetection.isInsideCodeBlock(range: node.range, markup: markup),
                      let displayRange = Self.selectionDisplayRange(
                        for: node,
                        openingMarkerLength: 3,
                        displayState: activeDisplayState
                      ),
                      NSMaxRange(displayRange) <= nsDisplayText.length else {
                    continue
                }
                return InlineSelectionState(
                    kind: .imageEmbed,
                    selection: WikiLinkSelection(
                        displayRange: displayRange,
                        storageRange: nil,
                        placeholder: nsDisplayText.substring(with: displayRange)
                    )
                )
            }

            for node in markup.descendants(includingSelf: true) where node.kind == .wikiLink {
                let start = node.contentRange?.location ?? node.range.location + 2
                let end = node.contentRange.map(NSMaxRange) ?? NSMaxRange(node.range) - 2
                guard selectionLocation >= start,
                      selectionLocation <= end,
                      !MarkdownDetection.isInsideCodeBlock(range: node.range, markup: markup),
                      let displayRange = Self.selectionDisplayRange(
                        for: node,
                        openingMarkerLength: 2,
                        displayState: activeDisplayState
                      ),
                      NSMaxRange(displayRange) <= nsDisplayText.length else {
                    continue
                }
                return InlineSelectionState(
                    kind: .wikiLink,
                    selection: WikiLinkSelection(
                        displayRange: displayRange,
                        storageRange: wikiLinkMetadata[WikiLinkService.RangeKey(displayRange)]?.storageRange,
                        placeholder: nsDisplayText.substring(with: displayRange)
                    )
                )
            }

            return nil
        }

        private static func makeCodeBlockSelectionCandidates(
            sourceText: String,
            displayState: MarkdownDisplayState?,
            storageSelection: NSRange,
            parsedDocument: MarkdownParsedDocument
        ) -> [CodeBlockSelectionCandidate] {
            let nsSourceText = sourceText as NSString
            let nsDisplayText = (displayState?.display ?? sourceText) as NSString
            let markup = parsedDocument.markup
            let activeDisplayState = displayStateForMappedDisplayRanges(displayState)
            let activeTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: storageSelection,
                markup: markup,
                in: nsSourceText
            )

            return markup.descendants(includingSelf: true).compactMap { node -> CodeBlockSelectionCandidate? in
                guard case .codeBlock(let language) = node.kind,
                      let tokenIndex = node.tokenIndex,
                      let contentRange = node.contentRange else {
                    return nil
                }
                let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: node.range)
                    ?? node.range
                guard !activeTokens.contains(tokenIndex),
                      NSMaxRange(displayRange) <= nsDisplayText.length,
                      NSMaxRange(contentRange) <= nsSourceText.length else {
                    return nil
                }
                return CodeBlockSelectionCandidate(
                    id: tokenIndex,
                    displayRange: displayRange,
                    language: language,
                    code: nsSourceText.substring(with: contentRange)
                )
            }
        }

        private static func makeTableSelectionCandidate(
            sourceText: String,
            displayState: MarkdownDisplayState?,
            storageSelection: NSRange,
            parsedDocument: MarkdownParsedDocument? = nil,
            configuration: MarkdownCoreConfiguration = .default
        ) -> TableSelectionCandidate? {
            guard configuration.editingMode == .wysiwyg else {
                return nil
            }
            let document = MarkdownDocumentQuery.document(
                text: sourceText,
                document: parsedDocument,
                configuration: configuration
            )
            guard let context = MarkdownTableEditingRules.context(
                in: document,
                selectedRange: storageSelection
            ) else {
                return nil
            }
            if tableSourcePreviewIsVisible(for: context.tableRange, displayState: displayState) {
                return nil
            }
            let activeDisplayState = displayStateForMappedDisplayRanges(displayState)
            let displayRange = activeDisplayState?.mergedDisplayRange(intersectingStorageRange: context.tableRange)
                ?? context.tableRange
            let nsDisplayText = (displayState?.display ?? sourceText) as NSString
            guard displayRange.location >= 0,
                  displayRange.length >= 0,
                  NSMaxRange(displayRange) <= nsDisplayText.length else {
                return nil
            }
            return TableSelectionCandidate(
                id: context.tableRange.location,
                displayRange: displayRange,
                context: context
            )
        }

        private static func tableSourcePreviewIsVisible(
            for tableRange: NSRange,
            displayState: MarkdownDisplayState?
        ) -> Bool {
            guard let request = displayState?.sourcePreviewRequest(forSourceRange: tableRange),
                  case .table = request.kind else {
                return false
            }
            return true
        }

        private static func selectionDisplayRange(
            for node: MarkdownMarkupNode,
            openingMarkerLength: Int,
            displayState: MarkdownDisplayState?
        ) -> NSRange? {
            if let displayState {
                return displayState.mergedDisplayRange(intersectingStorageRange: node.range)
                    ?? displayState.displayRange(forStorageRange: node.contentRange ?? node.range)
            }

            let leftRange = node.markerRanges.first
                ?? NSRange(location: node.range.location, length: min(openingMarkerLength, node.range.length))
            let rightRange = node.markerRanges.last
                ?? NSRange(
                    location: max(node.range.location, NSMaxRange(node.range) - min(2, node.range.length)),
                    length: min(2, node.range.length)
                )
            return NSRange(location: leftRange.location, length: rightRange.location + rightRange.length - leftRange.location)
        }

        private static func nodeContainsSelectionOrStandaloneParagraph(
            _ node: MarkdownMarkupNode,
            selectionLocation: Int,
            in text: NSString
        ) -> Bool {
            if selectionLocation >= node.range.location && selectionLocation <= NSMaxRange(node.range) {
                return true
            }
            let paragraphRange = text.paragraphRange(for: node.range)
            let paragraphText = text.substring(with: paragraphRange) as NSString
            let localRange = NSRange(
                location: node.range.location - paragraphRange.location,
                length: node.range.length
            )
            guard localRange.location >= 0,
                  NSMaxRange(localRange) <= paragraphText.length else {
                return false
            }
            let mutableParagraph = paragraphText.mutableCopy() as! NSMutableString
            mutableParagraph.replaceCharacters(in: localRange, with: "")
            return mutableParagraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && selectionLocation >= paragraphRange.location
                && selectionLocation <= NSMaxRange(paragraphRange)
        }

        private func rect(forCharacterRange range: NSRange, in textView: NativeUITextView) -> CGRect? {
            guard var rect = contentRect(forCharacterRange: range, in: textView) else {
                return nil
            }
            rect.origin.x -= textView.contentOffset.x
            rect.origin.y -= textView.contentOffset.y
            return rect
        }

        private func contentRect(forCharacterRange range: NSRange, in textView: NativeUITextView) -> CGRect? {
            let fullLength = (textView.textStorage.string as NSString).length
            guard range.location >= 0,
                  range.location <= fullLength,
                  range.location + range.length <= fullLength else {
                return nil
            }
            return textView.markdownLayoutBridge.contentRect(for: range)
        }

        private func handleFindScrollToRange(_ notification: Notification, in textView: NativeUITextView) {
            guard let info = notification.userInfo,
                  let range = info["range"] as? NSRange,
                  let currentIndex = info["currentIndex"] as? Int,
                  let allRanges = info["allRanges"] as? [NSRange] else { return }

            findHighlightRanges = allRanges
            currentFindHighlightIndex = currentIndex
            restyle(textView)

            let fullLength = ((textView.text ?? "") as NSString).length
            if range.location >= 0,
               range.location + range.length <= fullLength {
                textView.revealCharacterRangeInVisibleRect(
                    range,
                    policy: .center,
                    reason: "findScrollToRange"
                )
            }
        }

        private func handleFindClearHighlights(in textView: NativeUITextView) {
            findHighlightRanges = []
            currentFindHighlightIndex = nil
            restyle(textView)
        }

        private func handleHighlightRanges(_ notification: Notification, in textView: NativeUITextView) {
            guard let ranges = notification.userInfo?["ranges"] as? [NSRange] else { return }
            rangeHighlightRanges = ranges
            currentRangeHighlightIndex = notification.userInfo?["currentIndex"] as? Int
            restyle(textView)
        }

        private func handleClearRangeHighlights(in textView: NativeUITextView) {
            rangeHighlightRanges = []
            currentRangeHighlightIndex = nil
            restyle(textView)
        }

        private func applyFindHighlights(to textView: NativeUITextView) {
            guard !findHighlightRanges.isEmpty || !rangeHighlightRanges.isEmpty else { return }
            let fullLength = ((textView.text ?? "") as NSString).length
            let fullRange = NSRange(location: 0, length: fullLength)
            let theme = textView.markdownConfiguration.theme
            let matchColor = theme.findMatchHighlight.withAlphaComponent(
                textView.markdownConfiguration.core.markers.findMatchHighlightAlpha
            )
            let currentColor = theme.findCurrentMatchHighlight

            if !findHighlightRanges.isEmpty {
                UIKitRenderAdapter.applyFindHighlights(
                    ranges: findHighlightRanges,
                    currentIndex: currentFindHighlightIndex,
                    matchColor: matchColor,
                    currentColor: currentColor,
                    to: textView.textStorage,
                    fullRange: fullRange
                )
            }
            if !rangeHighlightRanges.isEmpty {
                UIKitRenderAdapter.applyFindHighlights(
                    ranges: rangeHighlightRanges,
                    currentIndex: currentRangeHighlightIndex,
                    matchColor: matchColor,
                    currentColor: currentColor,
                    to: textView.textStorage,
                    fullRange: fullRange
                )
            }
        }

        private func unsubscribeFromBusNotifications() {
            let center = NotificationCenter.default
            busObserverTokens.forEach(center.removeObserver(_:))
            busObserverTokens.removeAll()
        }

        private func unsubscribeFromHighlighterAppearanceNotification() {
            if let highlighterAppearanceObserverToken {
                NotificationCenter.default.removeObserver(highlighterAppearanceObserverToken)
            }
            highlighterAppearanceObserverToken = nil
        }

        private func unsubscribeFromImageProviderNotification() {
            if let imageProviderObserverToken {
                NotificationCenter.default.removeObserver(imageProviderObserverToken)
            }
            imageProviderObserverToken = nil
        }

        private func unsubscribeFromDiagramRendererNotification() {
            if let diagramRendererObserverToken {
                NotificationCenter.default.removeObserver(diagramRendererObserverToken)
            }
            diagramRendererObserverToken = nil
        }

        private func handleHighlighterAppearanceChange(_ notification: Notification, in textView: NativeUITextView) {
            if let sender = notification.object as? UITextView, sender !== textView {
                return
            }
            handleColorAppearanceChange(in: textView)
        }

        private func handleImageProviderChange(_ notification: Notification, in textView: NativeUITextView) {
            restyle(textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
        }

        private func handleDiagramRendererChange(_ notification: Notification, in textView: NativeUITextView) {
            restyle(textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
        }

        private func updateSyntaxHighlighterAppearance(for textView: NativeUITextView) {
            guard let highlighter = textView.markdownConfiguration.services.syntaxHighlighter
                as? any UIKitUserInterfaceStyleAwareSyntaxHighlighter else {
                return
            }
            highlighter.updateUserInterfaceStyle(textView.traitCollection.userInterfaceStyle)
        }

        @discardableResult
        private func applyFormattingEdit(_ edit: MarkdownTextEdit?, to textView: NativeUITextView) -> Bool {
            guard let edit else { return false }
            if let currentState = displayState, currentState.mode == .wysiwyg {
                let transaction = dispatchEditorTextEdit(
                    edit,
                    source: .programmatic,
                    storageText: currentState.storage,
                    displayState: currentState,
                    displaySelection: textView.selectedRange
                )
                let nextStorage = transaction.state.sourceText
                let parsedDocument = parsedDocument(for: nextStorage, document: transaction.state.parsedDocument)
                let nextStorageLength = (nextStorage as NSString).length
                let safeSourceSelection = NSRange(
                    location: min(edit.selectedRange.location, nextStorageLength),
                    length: min(edit.selectedRange.length, max(0, nextStorageLength - min(edit.selectedRange.location, nextStorageLength)))
                )
                var nextActiveTokens = MarkdownDetection.computeActiveTokenIndices(
                    selectionRange: safeSourceSelection,
                    markup: parsedDocument.markup,
                    in: nextStorage as NSString
                )
                let sourceRevealActiveTokens = activeWYSIWYGSourceVisibleTokenIndices(
                    from: nextActiveTokens,
                    markup: parsedDocument.markup
                )
                removeWYSIWYGAtomActiveTokens(from: &nextActiveTokens, markup: parsedDocument.markup)
                nextActiveTokens.formUnion(sourceRevealActiveTokens)
                let sourceVisibleTokens = activeWYSIWYGSourceVisibleTokenIndices(
                    from: nextActiveTokens,
                    markup: parsedDocument.markup
                )
                let explicitSourceRevealTokens = activeExplicitSourceRevealTokenIndices(
                    from: nextActiveTokens,
                    markup: parsedDocument.markup
                )
                let nextState = MarkdownDisplayService.makeDisplayState(
                    from: nextStorage,
                    mode: .wysiwyg,
                    activeTokenIndices: sourceVisibleTokens,
                    sourceRevealTokenIndices: explicitSourceRevealTokens,
                    configuration: textView.markdownConfiguration.core,
                    emojiResolver: textView.markdownConfiguration.services.emoji
                )
                let displaySelection = nextState.displayRange(forStorageRange: safeSourceSelection)
                let displayLength = (nextState.display as NSString).length
                let selectionLocation = min(displaySelection.location, displayLength)
                let safeSelection = NSRange(
                    location: selectionLocation,
                    length: min(displaySelection.length, max(0, displayLength - selectionLocation))
                )

                displayState = nextState
                wikiLinkMetadata = nextState.wikiLinkMetadata
                lastSyncedText = nextState.storage
                isApplyingText = true
                defer { isApplyingText = false }
                text = nextState.storage
                UIKitRenderAdapter.applyDisplayText(nextState.display, to: textView)
                textView.selectedRange = safeSelection

                restyle(textView)
                postSelectionStates(from: textView)
                updateInlineSelectionState(in: textView)
                updateCodeBlockSelections(in: textView)
                syncEditorSession(
                    storageText: nextState.storage,
                    displayState: nextState,
                    displaySelection: safeSelection
                )
                textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygFormattingEdit")
                return true
            }
            apply(edit, to: textView)
            return true
        }

        @discardableResult
        private func applyFormattingRule(
            _ makeEdit: (String, NSRange) -> MarkdownTextEdit?,
            to textView: NativeUITextView
        ) -> Bool {
            let input = formattingInput(for: textView)
            return applyFormattingEdit(makeEdit(input.text, input.selection), to: textView)
        }

        func applyTableEdit(_ command: MarkdownTableEditCommand, to textView: NativeUITextView) -> Bool {
            if command == .showSource {
                return activateWYSIWYGTableSourceForEditing(in: textView)
            }
            return applyFormattingRule({ text, selection in
                let document = self.parsedDocument(for: text)
                if let edit = MarkdownTableEditingRules.edit(in: document, selectedRange: selection, command: command) {
                    return edit
                }
                guard let tableSelection = self.lastPublishedTableSelection else { return nil }
                return MarkdownTableEditingRules.edit(
                    in: document,
                    selectedRange: NSRange(location: tableSelection.context.tableRange.location, length: 0),
                    command: command
                )
            }, to: textView)
        }

        private func applyTaskCheckboxToggle(displayRange: NSRange, to textView: NativeUITextView) {
            let input: (text: String, selection: NSRange)
            if let displayState, displayState.mode == .wysiwyg {
                input = (
                    displayState.storage,
                    displayState.storageRange(forDisplayRange: displayRange)
                )
            } else {
                input = (textView.text ?? "", displayRange)
            }
            let document = parsedDocument(for: input.text)
            applyFormattingEdit(
                MarkdownTaskEditingRules.toggleCheckboxEdit(
                    in: document,
                    selectedRange: input.selection
                ),
                to: textView
            )
        }

        private func formattingInput(for textView: NativeUITextView) -> (text: String, selection: NSRange) {
            if let displayState = currentDisplayState(for: textView) {
                return (
                    displayState.storage,
                    displayState.storageRange(forDisplayRange: textView.selectedRange)
                )
            }
            return (textView.text ?? "", textView.selectedRange)
        }

        private func typingInput(
            for textView: NativeUITextView,
            affectedRange: NSRange
        ) -> (text: String, range: NSRange) {
            if let displayState = currentDisplayState(for: textView) {
                return (
                    displayState.storage,
                    displayState.storageRange(forDisplayRange: affectedRange)
                )
            }
            return (textView.text ?? "", affectedRange)
        }

        private func markdownEditMenuActions(for textView: NativeUITextView) -> [UIMenuElement] {
            let selectionContext = syncSelectionContext(for: textView)

            let bold = UIAction(
                title: "Bold",
                image: UIImage(systemName: "bold"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: selectionContext.bold.isBold ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule(MarkdownFormattingRules.toggleBold, to: textView)
            }

            let italic = UIAction(
                title: "Italic",
                image: UIImage(systemName: "italic"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: selectionContext.italic.isItalic ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule(MarkdownFormattingRules.toggleItalic, to: textView)
            }

            let inlineCode = UIAction(
                title: "Inline Code",
                image: UIImage(systemName: "chevron.left.forwardslash.chevron.right"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: selectionContext.inlineCode.isInlineCode ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule(MarkdownFormattingRules.toggleInlineCode, to: textView)
            }

            let codeBlock = UIAction(
                title: "Code Block",
                image: UIImage(systemName: "curlybraces"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: selectionContext.codeBlock.isCodeBlock ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.toggleCodeBlock(text: text, selectedRange: selection)
                }, to: textView)
            }

            let linkState = selectionContext.link
            let link = UIAction(
                title: "Link",
                image: UIImage(systemName: "link"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: linkState.isLink ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyLink(
                        command: MarkdownLinkEditCommand(url: "https://"),
                        text: text,
                        selectedRange: selection
                    )
                }, to: textView)
            }
            let removeLink = UIAction(
                title: "Remove Link",
                image: UIImage(systemName: "link.badge.minus"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: linkState.isLink ? [] : [.disabled],
                state: .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyLink(command: .remove, text: text, selectedRange: selection)
                }, to: textView)
            }

            let wikiLinkState = selectionContext.wikiLink
            let wikiLink = UIAction(
                title: "Wiki Link",
                image: UIImage(systemName: "text.badge.checkmark"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: wikiLinkState.isWikiLink ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyWikiLink(text: text, selectedRange: selection)
                }, to: textView)
            }
            let removeWikiLink = UIAction(
                title: "Remove Wiki Link",
                image: UIImage(systemName: "text.badge.xmark"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: wikiLinkState.isWikiLink ? [] : [.disabled],
                state: .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyWikiLink(command: .remove, text: text, selectedRange: selection)
                }, to: textView)
            }

            let formatMenu = UIMenu(
                title: "Format",
                children: [bold, italic, inlineCode, codeBlock, link, removeLink, wikiLink, removeWikiLink]
            )
            let body = UIAction(
                title: "Body",
                identifier: UIAction.Identifier("markdown.heading.body"),
                state: selectionContext.heading.isHeading ? .off : .on
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyHeading(command: .body, text: text, selectedRange: selection)
                }, to: textView)
            }
            let headingMenu = UIMenu(
                title: "Heading",
                children: [body] + (1...3).map { level in
                    UIAction(
                        title: "H\(level)",
                        identifier: UIAction.Identifier("markdown.heading.\(level)"),
                        state: selectionContext.heading.level == level ? .on : .off
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.applyFormattingRule({ text, selection in
                            MarkdownFormattingRules.applyHeading(level: level, text: text, selectedRange: selection)
                        }, to: textView)
                    }
                }
            )

            let bullet = UIAction(
                title: "Bullet",
                image: UIImage(systemName: "list.bullet")
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule(MarkdownFormattingRules.applyUnorderedList, to: textView)
            }
            let numbered = UIAction(
                title: "Numbered",
                image: UIImage(systemName: "list.number")
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule(MarkdownFormattingRules.applyOrderedList, to: textView)
            }
            let taskList = UIAction(
                title: "Task List",
                image: UIImage(systemName: "checklist")
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.applyList(command: .task, text: text, selectedRange: selection)
                }, to: textView)
            }
            let toggleTask = UIAction(
                title: "Toggle Task",
                image: UIImage(systemName: "checklist"),
                attributes: selectionContext.taskCheckbox.canToggle ? [] : [.disabled]
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyTaskCheckboxToggle(displayRange: textView.selectedRange, to: textView)
            }
            let listMenu = UIMenu(
                title: "Lists",
                children: [bullet, numbered, taskList, toggleTask]
            )

            let tableAvailability = selectionContext.tableEdit

            func tableAction(
                title: String,
                command: MarkdownTableEditCommand,
                destructive: Bool = false,
                state: UIMenuElement.State = .off
            ) -> UIAction {
                var attributes: UIMenuElement.Attributes = []
                if destructive {
                    attributes.insert(.destructive)
                }
                if command != .insertTable, !tableAvailability.canApply(command) {
                    attributes.insert(.disabled)
                }

                return UIAction(
                    title: title,
                    image: nil,
                    identifier: nil,
                    discoverabilityTitle: nil,
                    attributes: attributes,
                    state: state
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyFormattingRule({ text, selection in
                        let document = self.parsedDocument(for: text)
                        return MarkdownTableEditingRules.edit(in: document, selectedRange: selection, command: command)
                    }, to: textView)
                }
            }

            func alignmentState(_ alignment: MarkdownTableAlignment) -> UIMenuElement.State {
                tableAvailability.currentColumnAlignment == alignment ? .on : .off
            }

            let tableAlignmentMenu = UIMenu(
                title: "Alignment",
                children: [
                    tableAction(title: "Default", command: .alignColumnNone, state: alignmentState(.none)),
                    tableAction(title: "Left", command: .alignColumnLeft, state: alignmentState(.left)),
                    tableAction(title: "Center", command: .alignColumnCenter, state: alignmentState(.center)),
                    tableAction(title: "Right", command: .alignColumnRight, state: alignmentState(.right))
                ]
            )

            let tableMenu = UIMenu(
                title: "Table",
                children: [
                    tableAction(title: "Insert Table", command: .insertTable),
                    tableAction(title: "Insert Row Above", command: .insertRowAbove),
                    tableAction(title: "Insert Row Below", command: .insertRowBelow),
                    tableAction(title: "Move Row Up", command: .moveRowUp),
                    tableAction(title: "Move Row Down", command: .moveRowDown),
                    tableAction(title: "Delete Row", command: .deleteRow, destructive: true),
                    tableAction(title: "Insert Column Before", command: .insertColumnBefore),
                    tableAction(title: "Insert Column After", command: .insertColumnAfter),
                    tableAction(title: "Move Column Left", command: .moveColumnLeft),
                    tableAction(title: "Move Column Right", command: .moveColumnRight),
                    tableAction(title: "Delete Column", command: .deleteColumn, destructive: true),
                    tableAlignmentMenu
                ]
            )

            return [formatMenu, headingMenu, listMenu, tableMenu]
        }

        private func postSelectionStates(from textView: NativeUITextView) {
            postSelectionStates(syncSelectionContext(for: textView), from: textView)
        }

        private func postSelectionStates(
            _ selectionContext: EditorSelectionContext,
            from textView: NativeUITextView
        ) {
            let bus = textView.markdownConfiguration.services.bus
            let center = NotificationCenter.default

            if let name = bus.selectionBoldDidChange {
                let state = selectionContext.bold
                center.post(
                    name: name,
                    object: nil,
                    userInfo: [
                        MarkdownBoldSelectionState.notificationUserInfoKey: state,
                        MarkdownBoldSelectionState.isBoldUserInfoKey: state.isBold
                    ]
                )
            }
            if let name = bus.selectionItalicDidChange {
                let state = selectionContext.italic
                center.post(
                    name: name,
                    object: nil,
                    userInfo: [
                        MarkdownItalicSelectionState.notificationUserInfoKey: state,
                        MarkdownItalicSelectionState.isItalicUserInfoKey: state.isItalic
                    ]
                )
            }
            if let name = bus.selectionInlineCodeDidChange {
                let state = selectionContext.inlineCode
                center.post(
                    name: name,
                    object: nil,
                    userInfo: [
                        MarkdownInlineCodeSelectionState.notificationUserInfoKey: state,
                        MarkdownInlineCodeSelectionState.isInlineCodeUserInfoKey: state.isInlineCode
                    ]
                )
            }
            if let name = bus.selectionCodeBlockDidChange {
                let state = selectionContext.codeBlock
                var userInfo: [AnyHashable: Any] = [
                    MarkdownCodeBlockSelectionState.notificationUserInfoKey: state,
                    MarkdownCodeBlockSelectionState.isCodeBlockUserInfoKey: state.isCodeBlock
                ]
                if let language = state.language {
                    userInfo[MarkdownCodeBlockSelectionState.languageUserInfoKey] = language
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionLinkDidChange {
                let state = selectionContext.link
                var userInfo: [AnyHashable: Any] = [
                    MarkdownLinkSelectionState.notificationUserInfoKey: state,
                    MarkdownLinkSelectionState.isLinkUserInfoKey: state.isLink
                ]
                if let url = state.url {
                    userInfo[MarkdownLinkSelectionState.urlUserInfoKey] = url
                }
                if let text = state.text {
                    userInfo[MarkdownLinkSelectionState.textUserInfoKey] = text
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionWikiLinkDidChange {
                let state = selectionContext.wikiLink
                var userInfo: [AnyHashable: Any] = [
                    MarkdownWikiLinkSelectionState.notificationUserInfoKey: state,
                    MarkdownWikiLinkSelectionState.isWikiLinkUserInfoKey: state.isWikiLink
                ]
                if let displayName = state.displayName {
                    userInfo[MarkdownWikiLinkSelectionState.displayNameUserInfoKey] = displayName
                }
                if let id = state.id {
                    userInfo[MarkdownWikiLinkSelectionState.idUserInfoKey] = id
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionHeadingDidChange {
                let state = selectionContext.heading
                var userInfo: [AnyHashable: Any] = [
                    MarkdownHeadingSelectionState.notificationUserInfoKey: state,
                    MarkdownHeadingSelectionState.isHeadingUserInfoKey: state.isHeading
                ]
                if let level = state.level {
                    userInfo[MarkdownHeadingSelectionState.levelUserInfoKey] = level
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionListDidChange {
                let state = selectionContext.list
                var userInfo: [AnyHashable: Any] = [
                    MarkdownListSelectionState.notificationUserInfoKey: state,
                    MarkdownListSelectionState.isListUserInfoKey: state.isList
                ]
                if let kind = state.kindRawValue {
                    userInfo[MarkdownListSelectionState.kindUserInfoKey] = kind
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionTaskCheckboxAvailabilityDidChange {
                let availability = selectionContext.taskCheckbox
                var userInfo: [AnyHashable: Any] = [
                    MarkdownTaskCheckboxAvailability.notificationUserInfoKey: availability,
                    MarkdownTaskCheckboxAvailability.canToggleUserInfoKey: availability.canToggle
                ]
                if let isChecked = availability.isChecked {
                    userInfo[MarkdownTaskCheckboxAvailability.isCheckedUserInfoKey] = isChecked
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
            if let name = bus.selectionTableEditAvailabilityDidChange {
                let availability = selectionContext.tableEdit
                var userInfo: [AnyHashable: Any] = [
                    MarkdownTableEditAvailability.notificationUserInfoKey: availability,
                    MarkdownTableEditAvailability.availableCommandsUserInfoKey: availability.availableCommandRawValues,
                    MarkdownTableEditAvailability.isInTableUserInfoKey: availability.isInTable
                ]
                if let currentAlignment = availability.currentColumnAlignmentRawValue {
                    userInfo[MarkdownTableEditAvailability.currentColumnAlignmentUserInfoKey] = currentAlignment
                }
                center.post(
                    name: name,
                    object: nil,
                    userInfo: userInfo
                )
            }
        }
    }
}

private func applyTextInsetsAndLayoutPolicy(
    to textView: NativeUITextView,
    configuration: MarkdownEditorConfiguration
) {
    let gutterWidth = configuration.core.textLayout.showsLineNumbers
        ? max(28, configuration.core.textLayout.lineNumberGutterWidth)
        : 0
    textView.textContainerInset = UIEdgeInsets(
        top: configuration.core.textInsets.vertical,
        left: configuration.core.textInsets.horizontal + gutterWidth,
        bottom: configuration.core.textInsets.vertical,
        right: configuration.core.textInsets.horizontal
    )
    textView.applyMarkdownTextLayoutPolicy()
}

private extension MarkdownMarkupKind {
    var isWYSIWYGAtomMarkup: Bool {
        switch self {
        case .image, .imageEmbed, .latexBlock, .latexInline:
            return true
        default:
            return false
        }
    }

    var isSpellingSuppressedInlineMarkup: Bool {
        switch self {
        case .wikiLink, .link, .image, .imageEmbed:
            return true
        default:
            return false
        }
    }
}
#endif
