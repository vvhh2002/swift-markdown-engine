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
    public var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
    public var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?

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
        onInlineSelectionChange: ((InlineSelectionState?) -> Void)? = nil,
        onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)? = nil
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
        self.onInlineSelectionChange = onInlineSelectionChange
        self.onCodeBlockSelectionChange = onCodeBlockSelectionChange
    }

    public func makeUIView(context: Context) -> NativeUITextView {
        let textView = NativeUITextView()
        textView.accessibilityIdentifier = "markdown-native-text-view"
        textView.delegate = context.coordinator
        textView.performMarkdownBacktab = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return }
            coordinator.handleBacktab(in: textView)
        }
        textView.onColorAppearanceChange = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return }
            coordinator.handleColorAppearanceChange(in: textView)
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
        textView.textContainerInset = UIEdgeInsets(
            top: configuration.core.textInsets.vertical,
            left: configuration.core.textInsets.horizontal,
            bottom: configuration.core.textInsets.vertical,
            right: configuration.core.textInsets.horizontal
        )
        textView.markdownConfiguration = configuration
        textView.baseMarkdownFont = font
        context.coordinator.configure(configuration: configuration, textView: textView)
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: configuration.core.editingMode
        )
        context.coordinator.displayState = displayState
        context.coordinator.wikiLinkMetadata = displayState.wikiLinkMetadata
        context.coordinator.lastSyncedText = text
        context.coordinator.documentId = documentId
        context.coordinator.onCaretRectChange = onCaretRectChange
        context.coordinator.onInlineSelectionChange = onInlineSelectionChange
        context.coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        textView.text = displayState.display
        context.coordinator.restyle(textView)
        context.coordinator.updateCodeBlockSelections(in: textView)
        return textView
    }

    public func updateUIView(_ uiView: NativeUITextView, context: Context) {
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
        context.coordinator.onInlineSelectionChange = onInlineSelectionChange
        context.coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        context.coordinator.configure(configuration: configuration, textView: uiView)
        if isDocumentSwitch {
            context.coordinator.documentId = documentId
            context.coordinator.resetDocumentState()
            uiView.undoManager?.removeAllActions()
        }
        uiView.textContainerInset = UIEdgeInsets(
            top: configuration.core.textInsets.vertical,
            left: configuration.core.textInsets.horizontal,
            bottom: configuration.core.textInsets.vertical,
            right: configuration.core.textInsets.horizontal
        )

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
            return
        }

        let editingModeChanged = context.coordinator.displayState?.mode != configuration.core.editingMode
        if !context.coordinator.isApplyingText,
           isDocumentSwitch || context.coordinator.lastSyncedText != text || editingModeChanged {
            let displayState = MarkdownDisplayService.makeDisplayState(
                from: text,
                mode: configuration.core.editingMode
            )
            context.coordinator.displayState = displayState
            context.coordinator.wikiLinkMetadata = displayState.wikiLinkMetadata
            context.coordinator.lastSyncedText = text
            uiView.text = displayState.display
            if shouldCenterExternalAppend {
                let displayLength = (displayState.display as NSString).length
                uiView.becomeFirstResponder()
                uiView.selectedRange = NSRange(location: displayLength, length: 0)
                uiView.scheduleJumpRevealSelectionInVisibleRect(reason: "externalAppend")
            }
        }
        context.coordinator.restyle(uiView)
        context.coordinator.updateInlineSelectionState(in: uiView)
        context.coordinator.updateCodeBlockSelections(in: uiView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            onLinkClick: onLinkClick,
            onInlineSelectionChange: onInlineSelectionChange
        )
    }

    public final class Coordinator: NSObject, UITextViewDelegate {
        @Binding private var text: String
        @Binding private var isWikiLinkActive: Bool
        var displayState: MarkdownDisplayState?
        var wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:]
        var lastSyncedText: String = ""
        var isApplyingText = false
        var onLinkClick: ((String) -> Void)?
        var onCaretRectChange: ((CGRect) -> Void)?
        var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
        var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
        var documentId: String = "default"
        var lastAppliedInlineReplacementID: UUID?
        private var busObserverTokens: [NSObjectProtocol] = []
        private var highlighterAppearanceObserverToken: NSObjectProtocol?
        private var findHighlightRanges: [NSRange] = []
        private var currentFindHighlightIndex: Int?
        private var cachedSpellingDisabled: Bool?

        init(
            text: Binding<String>,
            isWikiLinkActive: Binding<Bool>,
            onLinkClick: ((String) -> Void)?,
            onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
        ) {
            self._text = text
            self._isWikiLinkActive = isWikiLinkActive
            self.onLinkClick = onLinkClick
            self.onInlineSelectionChange = onInlineSelectionChange
        }

        deinit {
            unsubscribeFromBusNotifications()
            unsubscribeFromHighlighterAppearanceNotification()
        }

        func configure(configuration: MarkdownEditorConfiguration, textView: NativeUITextView) {
            unsubscribeFromBusNotifications()
            unsubscribeFromHighlighterAppearanceNotification()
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
                    self.applyFormattingRule({ text, selection in
                        MarkdownTableEditingRules.edit(for: text, selectedRange: selection, command: command)
                    }, to: textView)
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
        }

        func wikiLinkID(for range: NSRange) -> String? {
            wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
        }

        func resetDocumentState() {
            lastAppliedInlineReplacementID = nil
            displayState = nil
            wikiLinkMetadata.removeAll()
            findHighlightRanges = []
            currentFindHighlightIndex = nil
            cachedSpellingDisabled = nil
            publishInlineSelectionState(nil, caretRect: nil)
            publishCodeBlockSelections([])
        }

        func handleColorAppearanceChange(in textView: NativeUITextView) {
            updateSyntaxHighlighterAppearance(for: textView)
            restyle(textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
        }

        public func textViewDidChange(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !isApplyingText else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            nativeTextView.publishEditorDebug(reason: "textDidChange-beforeSync")
            syncStorageState(from: nativeTextView)
            restyle(nativeTextView)
            postSelectionStates(from: nativeTextView)
            updateInlineSelectionState(in: nativeTextView)
            updateCodeBlockSelections(in: nativeTextView)
            nativeTextView.publishEditorDebug(reason: "textDidChange-afterRestyle")
            nativeTextView.scheduleMinimalRevealSelectionInVisibleRect(reason: "textDidChange")
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !isApplyingText else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            restyle(nativeTextView)
            postSelectionStates(from: nativeTextView)
            updateInlineSelectionState(in: nativeTextView)
            updateCodeBlockSelections(in: nativeTextView)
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
            return true
        }

        public func textView(
            _ textView: UITextView,
            shouldInteractWith URL: URL,
            in characterRange: NSRange,
            interaction: UITextItemInteraction
        ) -> Bool {
            if let target = UIKitMarkdownLink.wikiLinkID(from: URL) {
                focusAndRevealWikiLink(in: textView, characterRange: characterRange)
                isWikiLinkActive = false
                onInlineSelectionChange?(nil)
                onLinkClick?(target)
                return false
            }
            return true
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
            var point = viewPoint
            point.x -= textView.textContainerInset.left
            point.y -= textView.textContainerInset.top

            let glyphIndex = textView.layoutManager.glyphIndex(
                for: point,
                in: textView.textContainer
            )
            guard glyphIndex < textView.layoutManager.numberOfGlyphs else { return }
            let characterIndex = textView.layoutManager.characterIndexForGlyph(at: glyphIndex)
            guard characterIndex < textView.textStorage.length else { return }

            if activateInactiveWYSIWYGCodeBlockIfHit(
                characterIndex: characterIndex,
                point: viewPoint,
                in: textView
            ) {
                return
            }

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

        func restyle(_ nativeTextView: NativeUITextView) {
            let displayText = nativeTextView.text ?? ""
            let sourceText = displayState?.mode == .wysiwyg ? displayState?.storage ?? displayText : displayText
            let nsSourceText = sourceText as NSString
            let parsedDocument = MarkdownParsedDocument.parse(sourceText)
            let markup = parsedDocument.markup
            let selectionRange = storageSelectionRange(forDisplaySelection: nativeTextView.selectedRange)
            var activeTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: selectionRange,
                markup: markup,
                in: nsSourceText
            )
            removeWYSIWYGAtomActiveTokens(from: &activeTokens, markup: markup)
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
                    document: parsedDocument
                )
            )
            applyFindHighlights(to: nativeTextView)
        }

        private func scopedRestylingRanges(
            for textView: NativeUITextView,
            sourceText: String,
            document: MarkdownParsedDocument
        ) -> [NSRange]? {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  displayState?.mode == .wysiwyg else {
                return nil
            }
            guard MarkdownStylingPerformanceRules.prefersScopedRestyling(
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

        private func visibleCharacterRange(in textView: NativeUITextView) -> NSRange? {
            guard textView.bounds.width > 0, textView.bounds.height > 0 else { return nil }
            textView.layoutIfNeeded()
            let visibleRect = CGRect(
                x: textView.contentOffset.x - textView.textContainerInset.left,
                y: textView.contentOffset.y - textView.textContainerInset.top,
                width: textView.bounds.width,
                height: textView.bounds.height
            )
            let glyphRange = textView.layoutManager.glyphRange(
                forBoundingRect: visibleRect,
                in: textView.textContainer
            )
            guard glyphRange.length > 0 else { return nil }
            return textView.layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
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

            let replacementDisplay: String
            let linkID: String?
            if request.isImageEmbedMode {
                replacementDisplay = request.storageFragment
                linkID = nil
            } else {
                let replacementInfo = WikiLinkService.displayFragmentAndID(from: request.storageFragment)
                replacementDisplay = replacementInfo.display
                linkID = replacementInfo.id
            }

            textView.textStorage.replaceCharacters(in: range, with: replacementDisplay)

            if let linkID, !linkID.isEmpty {
                let contentLength = max(0, (replacementDisplay as NSString).length - 4)
                if contentLength > 0 {
                    let contentRange = NSRange(location: range.location + 2, length: contentLength)
                    textView.textStorage.addAttribute(.wikiLinkID, value: linkID, range: contentRange)
                }
            }

            let caretRange = WikiLinkService.caretRangeAfterReplacing(
                displayRange: range,
                with: request.storageFragment
            )
            let documentLength = (textView.textStorage.string as NSString).length
            textView.selectedRange = NSRange(
                location: min(max(caretRange.location, 0), documentLength),
                length: 0
            )

            syncStorageState(from: textView)
            restyle(textView)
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
            let nextStorage = (currentState.storage as NSString).replacingCharacters(
                in: storageRange,
                with: request.storageFragment
            )
            let nextState = MarkdownDisplayService.makeDisplayState(
                from: nextStorage,
                mode: .wysiwyg
            )
            let insertedStorageRange = NSRange(
                location: storageRange.location,
                length: (request.storageFragment as NSString).length
            )
            let replacementDisplay = MarkdownDisplayService.makeDisplayState(
                from: request.storageFragment,
                mode: .wysiwyg
            ).display
            let insertedDisplayRange = nextState.mergedDisplayRange(intersectingStorageRange: insertedStorageRange)
                ?? NSRange(location: displayRange.location, length: (replacementDisplay as NSString).length)
            let caretLocation = min(NSMaxRange(insertedDisplayRange), (nextState.display as NSString).length)

            displayState = nextState
            wikiLinkMetadata = nextState.wikiLinkMetadata
            lastSyncedText = nextState.storage
            isApplyingText = true
            defer { isApplyingText = false }
            text = nextState.storage
            textView.text = nextState.display
            textView.selectedRange = NSRange(location: caretLocation, length: 0)

            restyle(textView)
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygInlineReplacement")
            return true
        }

        func updateInlineSelectionState(in textView: NativeUITextView) {
            let state = inlineSelectionState(in: textView)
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
            let sourceText = displayState?.mode == .wysiwyg ? displayState?.storage ?? displayText : displayText
            let nsSourceText = sourceText as NSString
            let parsedDocument = precomputedDocument ?? MarkdownParsedDocument.parse(sourceText)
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
                let activeDisplayState = displayState?.mode == .wysiwyg ? displayState : nil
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

        private func publishInlineSelectionState(_ state: InlineSelectionState?, caretRect: CGRect?) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isWikiLinkActive = state?.kind == .wikiLink
                self.onInlineSelectionChange?(state)
                if let caretRect {
                    self.onCaretRectChange?(caretRect)
                }
            }
        }

        private func publishCodeBlockSelections(_ selections: [CodeBlockSelection]) {
            DispatchQueue.main.async { [weak self] in
                self?.onCodeBlockSelectionChange?(selections)
            }
        }

        private func syncStorageState(from textView: NativeUITextView) {
            let storageState: MarkdownDisplayState
            if textView.markdownConfiguration.core.editingMode == .wysiwyg {
                if let displayState, displayState.mode == .wysiwyg {
                    storageState = MarkdownDisplayService.makeStorageState(
                        from: textView.text ?? "",
                        previousState: displayState
                    )
                } else {
                    storageState = MarkdownDisplayService.makeDisplayState(
                        from: textView.text ?? "",
                        mode: .wysiwyg
                    )
                }
            } else {
                let wikiState = WikiLinkService.makeStorageState(
                    from: textView.text ?? "",
                    existingMetadata: wikiLinkMetadata,
                    storedIdentifierProvider: { [weak textView] contentRange in
                        guard let textStorage = textView?.textStorage,
                              contentRange.length > 0 else { return nil }
                        return textStorage.attribute(.wikiLinkID, at: contentRange.location, effectiveRange: nil) as? String
                    }
                )
                storageState = MarkdownDisplayService.makeDisplayState(
                    from: wikiState.storage,
                    mode: .source
                )
            }
            displayState = storageState
            wikiLinkMetadata = storageState.wikiLinkMetadata
            lastSyncedText = storageState.storage
            isApplyingText = true
            defer { isApplyingText = false }
            text = storageState.storage
            if textView.markdownConfiguration.core.editingMode == .wysiwyg,
               textView.text != storageState.display {
                let selection = textView.selectedRange
                let displayLength = (storageState.display as NSString).length
                textView.text = storageState.display
                textView.selectedRange = NSRange(
                    location: min(selection.location, displayLength),
                    length: 0
                )
            }
        }

        private func activeDisplayStateForStyling() -> MarkdownDisplayState? {
            guard displayState?.mode == .wysiwyg else { return nil }
            return displayState
        }

        private func storageSelectionRange(forDisplaySelection selection: NSRange) -> NSRange {
            guard let displayState, displayState.mode == .wysiwyg else { return selection }
            return displayState.storageRange(forDisplayRange: selection)
        }

        private func activeWYSIWYGSourceVisibleTokenIndices(
            from activeTokens: Set<Int>,
            markup: MarkdownMarkupNode
        ) -> Set<Int> {
            var visible: Set<Int> = []
            for node in markup.descendants(includingSelf: true) {
                guard case .codeBlock = node.kind,
                      let tokenIndex = node.tokenIndex,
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

        @discardableResult
        private func activateInactiveWYSIWYGCodeBlockIfHit(
            characterIndex: Int,
            point: CGPoint,
            in textView: NativeUITextView
        ) -> Bool {
            guard textView.markdownConfiguration.core.editingMode == .wysiwyg,
                  let currentState = displayState,
                  currentState.mode == .wysiwyg else {
                return false
            }

            let inactiveRanges = inactiveCodeBlockDisplayRanges(displayState: currentState)
            guard !inactiveRanges.isEmpty else { return false }

            let displayRange = inactiveRanges.first(where: { contains(characterIndex, in: $0) })
                ?? inactiveRanges.first(where: { range in
                    guard let rect = codeBlockHitRect(for: range, in: textView) else { return false }
                    return rect.contains(point)
                })
            guard let displayRange else {
                markdownEditorUIKitCoordinatorLogger.debug(
                    "Code block tap missed inactive ranges. characterIndex=\(characterIndex, privacy: .public), point=(\(point.x, privacy: .public), \(point.y, privacy: .public)), inactiveRanges=\(inactiveRanges.count, privacy: .public)"
                )
                return false
            }

            let lower = displayRange.location
            let upper = max(lower, NSMaxRange(displayRange) - 1)
            let displayLocation = min(max(characterIndex, lower), upper)
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.activateWYSIWYGCodeBlockForEditing(
                    displayRange: NSRange(location: displayLocation, length: 0),
                    inactiveDisplayRange: displayRange,
                    in: textView
                )
            }
            return true
        }

        private func inactiveCodeBlockDisplayRanges(displayState: MarkdownDisplayState) -> [NSRange] {
            let parsedDocument = MarkdownParsedDocument.parse(displayState.storage)
            return parsedDocument.markup.descendants(includingSelf: true).compactMap { node -> NSRange? in
                guard case .codeBlock = node.kind,
                      let tokenIndex = node.tokenIndex,
                      !displayState.activeTokenIndices.contains(tokenIndex),
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range),
                      displayRange.length > 0 else {
                    return nil
                }
                return displayRange
            }
        }

        private func contains(_ location: Int, in range: NSRange) -> Bool {
            location >= range.location && location < NSMaxRange(range)
        }

        private func codeBlockHitRect(
            for displayRange: NSRange,
            in textView: NativeUITextView
        ) -> CGRect? {
            guard var rect = rect(forCharacterRange: displayRange, in: textView) else {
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

        @discardableResult
        private func activateWYSIWYGCodeBlockForEditing(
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
            let parsedDocument = MarkdownParsedDocument.parse(sourceText)
            let markup = parsedDocument.markup
            let mappedSourceSelection = currentState.storageRange(forDisplayRange: displayRange)
            let sourceSelection = codeBlockContentSelection(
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
                "Activate WYSIWYG code block requested. displayRange=(\(displayRange.location, privacy: .public), \(displayRange.length, privacy: .public)), inactiveDisplayRange=(\(inactiveDisplayRange.location, privacy: .public), \(inactiveDisplayRange.length, privacy: .public)), sourceSelection=(\(sourceSelection.location, privacy: .public), \(sourceSelection.length, privacy: .public)), visibleTokens=\(sourceVisibleTokens.count, privacy: .public), currentVisibleTokens=\(currentState.activeTokenIndices.count, privacy: .public)"
            )
            guard !sourceVisibleTokens.isEmpty,
                  currentState.activeTokenIndices != sourceVisibleTokens else {
                markdownEditorUIKitCoordinatorLogger.debug("Activate WYSIWYG code block rejected before refresh")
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

        private func codeBlockContentSelection(
            _ mappedSelection: NSRange,
            inactiveDisplayRange: NSRange,
            displayState: MarkdownDisplayState,
            markup: MarkdownMarkupNode
        ) -> NSRange {
            guard let node = markup.descendants(includingSelf: true).first(where: { node in
                guard case .codeBlock = node.kind,
                      let displayRange = displayState.mergedDisplayRange(intersectingStorageRange: node.range) else {
                    return false
                }
                return displayRange == inactiveDisplayRange
            }),
                  let contentRange = node.contentRange else {
                return mappedSelection
            }

            let lower = contentRange.location
            let upper = NSMaxRange(contentRange)
            let location = min(max(mappedSelection.location, lower), upper)
            return NSRange(location: location, length: 0)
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
            guard displayState?.activeTokenIndices != sourceVisibleTokens else { return false }

            let nextState = MarkdownDisplayService.makeDisplayState(
                from: sourceText,
                mode: .wysiwyg,
                activeTokenIndices: sourceVisibleTokens
            )
            let displaySelection = nextState.displayRange(forStorageRange: sourceSelection)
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
            if textView.text != nextState.display {
                textView.text = nextState.display
            }
            textView.selectedRange = safeSelection
            return true
        }

        private func apply(_ edit: MarkdownTextEdit, to textView: NativeUITextView) {
            textView.textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
            textView.selectedRange = edit.selectedRange
            syncStorageState(from: textView)
            restyle(textView)
            postSelectionStates(from: textView)
            updateInlineSelectionState(in: textView)
            updateCodeBlockSelections(in: textView)
            textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "formattingEdit")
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

        private func inlineSelectionState(in textView: NativeUITextView) -> InlineSelectionState? {
            let input = formattingInput(for: textView)
            let nsSourceText = input.text as NSString
            let displayText = textView.text ?? ""
            let nsDisplayText = displayText as NSString
            let markup = MarkdownMarkupParser.parse(input.text)
            let selectionLocation = min(input.selection.location, nsSourceText.length)
            let activeDisplayState = displayState?.mode == .wysiwyg ? displayState : nil

            for node in markup.descendants(includingSelf: true) where node.kind == .imageEmbed {
                guard nodeContainsSelectionOrStandaloneParagraph(node, selectionLocation: selectionLocation, in: nsSourceText),
                      !MarkdownDetection.isInsideCodeBlock(range: node.range, markup: markup),
                      let displayRange = selectionDisplayRange(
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
                      let displayRange = selectionDisplayRange(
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

        private func selectionDisplayRange(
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

        private func nodeContainsSelectionOrStandaloneParagraph(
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
            let fullLength = (textView.textStorage.string as NSString).length
            guard range.location >= 0,
                  range.location <= fullLength,
                  range.location + range.length <= fullLength else {
                return nil
            }

            textView.layoutManager.ensureLayout(for: textView.textContainer)
            if range.length > 0 {
                let glyphRange = textView.layoutManager.glyphRange(
                    forCharacterRange: range,
                    actualCharacterRange: nil
                )
                if glyphRange.length > 0 {
                    var rect = textView.layoutManager.boundingRect(
                        forGlyphRange: glyphRange,
                        in: textView.textContainer
                    )
                    rect.origin.x += textView.textContainerInset.left
                    rect.origin.y += textView.textContainerInset.top
                    return rect
                }
            }

            guard let position = textView.position(from: textView.beginningOfDocument, offset: range.location) else {
                return nil
            }
            return textView.caretRect(for: position)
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

        private func applyFindHighlights(to textView: NativeUITextView) {
            guard !findHighlightRanges.isEmpty else { return }
            let fullLength = ((textView.text ?? "") as NSString).length
            let fullRange = NSRange(location: 0, length: fullLength)
            let theme = textView.markdownConfiguration.theme
            let matchColor = theme.findMatchHighlight.withAlphaComponent(
                textView.markdownConfiguration.core.markers.findMatchHighlightAlpha
            )
            let currentColor = theme.findCurrentMatchHighlight

            for (index, range) in findHighlightRanges.enumerated() {
                let clipped = NSIntersectionRange(range, fullRange)
                guard clipped.length > 0 else { continue }
                let color = index == currentFindHighlightIndex ? currentColor : matchColor
                textView.textStorage.addAttribute(.backgroundColor, value: color, range: clipped)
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

        private func handleHighlighterAppearanceChange(_ notification: Notification, in textView: NativeUITextView) {
            if let sender = notification.object as? UITextView, sender !== textView {
                return
            }
            handleColorAppearanceChange(in: textView)
        }

        private func updateSyntaxHighlighterAppearance(for textView: NativeUITextView) {
            guard let highlighter = textView.markdownConfiguration.services.syntaxHighlighter
                as? any UIKitUserInterfaceStyleAwareSyntaxHighlighter else {
                return
            }
            highlighter.updateUserInterfaceStyle(textView.traitCollection.userInterfaceStyle)
        }

        private func applyFormattingEdit(_ edit: MarkdownTextEdit?, to textView: NativeUITextView) {
            guard let edit else { return }
            if let currentState = displayState, currentState.mode == .wysiwyg {
                let nextStorage = (currentState.storage as NSString).replacingCharacters(
                    in: edit.range,
                    with: edit.replacement
                )
                let nextState = MarkdownDisplayService.makeDisplayState(
                    from: nextStorage,
                    mode: .wysiwyg
                )
                let displaySelection = nextState.displayRange(forStorageRange: edit.selectedRange)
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
                textView.text = nextState.display
                textView.selectedRange = safeSelection

                restyle(textView)
                postSelectionStates(from: textView)
                updateInlineSelectionState(in: textView)
                updateCodeBlockSelections(in: textView)
                textView.scheduleMinimalRevealSelectionInVisibleRect(reason: "wysiwygFormattingEdit")
                return
            }
            apply(edit, to: textView)
        }

        private func applyFormattingRule(
            _ makeEdit: (String, NSRange) -> MarkdownTextEdit?,
            to textView: NativeUITextView
        ) {
            let input = formattingInput(for: textView)
            applyFormattingEdit(makeEdit(input.text, input.selection), to: textView)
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
            applyFormattingEdit(
                MarkdownTaskEditingRules.toggleCheckboxEdit(
                    for: input.text,
                    selectedRange: input.selection
                ),
                to: textView
            )
        }

        private func formattingInput(for textView: NativeUITextView) -> (text: String, selection: NSRange) {
            if let displayState, displayState.mode == .wysiwyg {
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
            if let displayState, displayState.mode == .wysiwyg {
                return (
                    displayState.storage,
                    displayState.storageRange(forDisplayRange: affectedRange)
                )
            }
            return (textView.text ?? "", affectedRange)
        }

        private func markdownEditMenuActions(for textView: NativeUITextView) -> [UIMenuElement] {
            let formatting = formattingInput(for: textView)

            let bold = UIAction(
                title: "Bold",
                image: UIImage(systemName: "bold"),
                identifier: nil,
                discoverabilityTitle: nil,
                attributes: [],
                state: MarkdownFormattingRules.isSelectionBold(
                    text: formatting.text,
                    selectedRange: formatting.selection
                ) ? .on : .off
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
                state: MarkdownFormattingRules.isSelectionItalic(
                    text: formatting.text,
                    selectedRange: formatting.selection
                ) ? .on : .off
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
                state: MarkdownFormattingRules.isSelectionInlineCode(
                    text: formatting.text,
                    selectedRange: formatting.selection
                ) ? .on : .off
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
                state: MarkdownFormattingRules.codeBlockSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                ).isCodeBlock ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyFormattingRule({ text, selection in
                    MarkdownFormattingRules.toggleCodeBlock(text: text, selectedRange: selection)
                }, to: textView)
            }

            let linkState = MarkdownFormattingRules.linkSelectionState(
                text: formatting.text,
                selectedRange: formatting.selection
            )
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

            let wikiLinkState = MarkdownFormattingRules.wikiLinkSelectionState(
                text: formatting.text,
                selectedRange: formatting.selection
            )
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
                state: MarkdownFormattingRules.headingSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                ).isHeading ? .off : .on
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
                        state: MarkdownFormattingRules.isSelectionHeading(
                            level: level,
                            text: formatting.text,
                            selectedRange: formatting.selection
                        ) ? .on : .off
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
                attributes: MarkdownTaskEditingRules.canToggleCheckbox(
                    for: formatting.text,
                    selectedRange: formatting.selection
                ) ? [] : [.disabled]
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.applyTaskCheckboxToggle(displayRange: textView.selectedRange, to: textView)
            }
            let listMenu = UIMenu(
                title: "Lists",
                children: [bullet, numbered, taskList, toggleTask]
            )

            let tableAvailability = MarkdownTableEditingRules.availability(
                for: formatting.text,
                selectedRange: formatting.selection
            )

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
                        MarkdownTableEditingRules.edit(for: text, selectedRange: selection, command: command)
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
                    tableAction(title: "Delete Row", command: .deleteRow, destructive: true),
                    tableAction(title: "Insert Column After", command: .insertColumnAfter),
                    tableAction(title: "Delete Column", command: .deleteColumn, destructive: true),
                    tableAlignmentMenu
                ]
            )

            return [formatMenu, headingMenu, listMenu, tableMenu]
        }

        private func postSelectionStates(from textView: NativeUITextView) {
            let bus = textView.markdownConfiguration.services.bus
            let center = NotificationCenter.default
            let formatting = formattingInput(for: textView)

            if let name = bus.selectionBoldDidChange {
                let state = MarkdownFormattingRules.boldSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.italicSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.inlineCodeSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.codeBlockSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.linkSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.wikiLinkSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.headingSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let state = MarkdownFormattingRules.listSelectionState(
                    text: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let availability = MarkdownTaskEditingRules.availability(
                    for: formatting.text,
                    selectedRange: formatting.selection
                )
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
                let availability = MarkdownTableEditingRules.availability(
                    for: formatting.text,
                    selectedRange: formatting.selection
                )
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

private extension MarkdownMarkupKind {
    var isWYSIWYGAtomMarkup: Bool {
        switch self {
        case .image, .imageEmbed, .mermaidBlock, .latexBlock, .latexInline, .thematicBreak:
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
